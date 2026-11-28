<#
.SYNOPSIS
  Restaura un respaldo creado por backup.ps1.

.DESCRIPTION
  restore.ps1 <nombre> [-Target NodeRed|Db|All] [-Restart] [-Force]

  NodeRed (default): verifica sha256, hace un respaldo de seguridad del estado actual y copia
    flows.json, flows_cred.json, package.json y package-lock.json a services/nodered/data.
    - Si package*.json cambiaron: detiene nodered, npm ci dentro del contenedor y lo arranca.
    - Si no: recarga los flujos SIN reiniciar el contenedor con la Admin API
      (POST /flows, header Node-RED-Deployment-Type: reload), que relee flows y credenciales del disco.
      Requiere la contraseña del editor. Con -Restart reinicia el contenedor en su lugar.
  Db: detiene nodered, recrea la BD, restaura el dump con timescaledb_pre_restore()/post_restore(),
    aplica migraciones pendientes y la contraseña del rol, y arranca nodered.
    Exige la misma versión de la extensión TimescaleDB que registró el respaldo.

  settings.js no se restaura (está en git).

.EXAMPLE
  scripts\restore.ps1 20261127-153000
.EXAMPLE
  scripts\restore.ps1 20261127-153000 -Target All
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Name,
    [ValidateSet('NodeRed', 'Db', 'All')]
    [string]$Target = 'NodeRed',
    [switch]$Restart,
    [SecureString]$AdminPassword,
    # Omite la confirmación interactiva
    [switch]$Force
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'lib\Common.psm1') -Force
Assert-DockerReady

$vars = Read-DotEnv
$dataDir = Get-NodeRedDataDir
$source = Join-Path (Resolve-BackupDir $vars) $Name
$manifestPath = Join-Path $source 'manifest.json'
if (-not (Test-Path $manifestPath)) { Stop-WithError "No existe el respaldo $source (falta manifest.json)" }
$manifest = Get-Content -Raw $manifestPath | ConvertFrom-Json
$doNodeRed = $Target -in @('NodeRed', 'All')
$doDb = $Target -in @('Db', 'All')

# ─── Integridad ──────────────────────────────────────────────────────────────
Write-Step "Verificando respaldo $Name"
foreach ($entry in $manifest.files.PSObject.Properties) {
    $path = Join-Path $source ($entry.Name -replace '/', '\')
    if (-not (Test-Path $path)) { Stop-WithError "Falta $($entry.Name) en el respaldo" }
    if ((Get-FileSha256 $path) -ne $entry.Value) { Stop-WithError "sha256 no coincide: $($entry.Name) (respaldo dañado)" }
    Write-Ok $entry.Name
}
if ($doNodeRed -and -not (Test-Path (Join-Path $source 'nodered\flows.json'))) { Stop-WithError 'El respaldo no contiene flows.json' }
if ($doDb -and -not (Test-Path (Join-Path $source 'timescaledb.dump'))) { Stop-WithError 'El respaldo no contiene timescaledb.dump' }

if ($doDb) {
    if ((Get-ServiceHealth 'timescaledb') -ne 'healthy') { Stop-WithError 'timescaledb no está healthy' }
    $cur = Invoke-Compose -Quiet -Arguments @('exec', '-T', 'timescaledb', 'psql', '-X', '-tA', '-U', $vars['POSTGRES_USER'], '-d', 'postgres',
        '-c', "SELECT default_version FROM pg_available_extensions WHERE name = 'timescaledb'")
    $curVersion = (($cur | Where-Object { $_ -match '^\d' }) | Select-Object -First 1)
    if ($manifest.timescaledb_extension -ne $curVersion) {
        Stop-WithError "Versión de TimescaleDB distinta: respaldo $($manifest.timescaledb_extension), imagen actual $curVersion. Use la imagen de la versión del respaldo."
    }
    Write-Ok "Extensión TimescaleDB $curVersion coincide"
}

if (-not $Force) {
    Write-Warn "Se sobrescribirá: $(if ($doNodeRed) { 'flujos y credenciales de Node-RED ' })$(if ($doDb) { "la base de datos $($vars['PG_DATABASE'])" })"
    Confirm-Action 'Antes se hará un respaldo de seguridad del estado actual.' 'RESTAURAR'
}

# Respaldo de seguridad: permite deshacer la restauración
Write-Step 'Respaldo de seguridad del estado actual'
$safetyArgs = @{ Label = 'pre-restore' }
if (-not $doDb -or (Get-ServiceHealth 'timescaledb') -ne 'healthy') { $safetyArgs['SkipDb'] = $true }
& (Join-Path $PSScriptRoot 'backup.ps1') @safetyArgs

# ─── Base de datos ───────────────────────────────────────────────────────────
if ($doDb) {
    Write-Step 'Restaurando TimescaleDB'
    $db = $vars['PG_DATABASE']; $su = $vars['POSTGRES_USER']
    Invoke-Compose -Arguments @('stop', 'nodered')
    $tmp = '/tmp/restore.dump'
    Invoke-Compose -Quiet -Arguments @('cp', (Join-Path $source 'timescaledb.dump'), "timescaledb:$tmp") | Out-Null
    $psqlPg = @('exec', '-T', 'timescaledb', 'psql', '-X', '-v', 'ON_ERROR_STOP=1', '-U', $su, '-d', 'postgres', '-c')
    Invoke-Compose -Arguments ($psqlPg + "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '$db' AND pid <> pg_backend_pid()")
    Invoke-Compose -Arguments ($psqlPg + "DROP DATABASE IF EXISTS `"$db`"")
    Invoke-Compose -Arguments ($psqlPg + "CREATE DATABASE `"$db`"")
    # Los roles son globales (no van en pg_dump): asegurar que existan antes de restaurar los GRANT/OWNER
    Invoke-Compose -Arguments ($psqlPg + "DO `$`$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='app_owner') THEN CREATE ROLE app_owner NOLOGIN; END IF; IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='nodered_app') THEN CREATE ROLE nodered_app NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION; END IF; END `$`$")
    $psqlDb = @('exec', '-T', 'timescaledb', 'psql', '-X', '-v', 'ON_ERROR_STOP=1', '-U', $su, '-d', $db, '-c')
    Invoke-Compose -Arguments ($psqlDb + "CREATE EXTENSION IF NOT EXISTS timescaledb VERSION '$($manifest.timescaledb_extension)'")
    Invoke-Compose -Arguments ($psqlDb + 'SELECT timescaledb_pre_restore()')
    try {
        Invoke-Compose -Arguments @('exec', '-T', 'timescaledb', 'pg_restore', '-U', $su, '-d', $db, '--exit-on-error', $tmp)
    } finally {
        Invoke-Compose -Arguments ($psqlDb + 'SELECT timescaledb_post_restore()') -AllowFailure
        Invoke-Compose -Quiet -AllowFailure -Arguments @('exec', '-T', 'timescaledb', 'rm', '-f', $tmp) | Out-Null
    }
    Write-Ok 'Dump restaurado'
    Write-Step 'Migraciones pendientes y contraseña del rol'
    Invoke-Compose -Arguments @('run', '--rm', 'db-migrate')
    Invoke-Compose -Arguments @('run', '--rm', '--no-deps', 'db-roles')
}

# ─── Node-RED ────────────────────────────────────────────────────────────────
if ($doNodeRed) {
    Write-Step 'Restaurando archivos de Node-RED'
    $pkgChanged = $false
    foreach ($file in 'package.json', 'package-lock.json') {
        $src = Join-Path $source "nodered\$file"; $dst = Join-Path $dataDir $file
        if ((Test-Path $src) -and (-not (Test-Path $dst) -or (Get-FileSha256 $src) -ne (Get-FileSha256 $dst))) { $pkgChanged = $true }
    }
    foreach ($file in 'flows.json', 'flows_cred.json', 'package.json', 'package-lock.json') {
        $src = Join-Path $source "nodered\$file"
        if (Test-Path $src) { Copy-Item -LiteralPath $src -Destination $dataDir -Force; Write-Ok $file }
        else { Write-Warn "$file no está en el respaldo (se conserva el actual)" }
    }

    if ($pkgChanged) {
        Write-Info 'package*.json cambiaron: reinstalando nodos'
        & (Join-Path $PSScriptRoot 'nr-install.ps1') -Sync
    } elseif ($Restart -or $doDb -or (Get-ServiceHealth 'nodered') -ne 'healthy') {
        Write-Step 'Arrancando/reiniciando nodered'
        Invoke-Compose -Arguments @('up', '-d', 'nodered')
        Invoke-Compose -Arguments @('restart', 'nodered')
        Wait-ServiceHealthy 'nodered'
    } else {
        Write-Step 'Recargando flujos con la Admin API (sin reiniciar el contenedor)'
        $base = "http://127.0.0.1:$($vars['NR_HTTP_HOST_PORT'])"
        $headers = @{ 'Node-RED-API-Version' = 'v1'; 'Node-RED-Deployment-Type' = 'reload' }
        $tokenResp = $null
        # Token solo si el editor tiene login activo
        if ($vars['NR_ADMIN_PASSWORD_HASH']) {
            if (-not $AdminPassword) { $AdminPassword = Read-Host -AsSecureString "Contraseña del editor ($($vars['NR_ADMIN_USER']))" }
            $plain = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($AdminPassword))
            $tokenResp = Invoke-RestMethod -Method Post -Uri "$base/auth/token" -Body @{
                client_id = 'node-red-admin'; grant_type = 'password'; scope = '*'; username = $vars['NR_ADMIN_USER']; password = $plain
            }
            $plain = $null
            $headers['Authorization'] = "Bearer $($tokenResp.access_token)"
        }
        try {
            # Con Deployment-Type reload, Node-RED relee flows.json y flows_cred.json del disco
            $body = [Text.Encoding]::UTF8.GetBytes([IO.File]::ReadAllText((Join-Path $dataDir 'flows.json')))
            Invoke-RestMethod -Method Post -Uri "$base/flows" -Headers $headers -ContentType 'application/json; charset=utf-8' -Body $body | Out-Null
            Write-Ok 'Flujos recargados'
        } finally {
            if ($tokenResp) {
                try { Invoke-RestMethod -Method Post -Uri "$base/auth/revoke" -Headers @{ Authorization = "Bearer $($tokenResp.access_token)" } -Body @{ token = $tokenResp.access_token } | Out-Null } catch { }
            }
        }
    }
}

if ($doDb -and -not $doNodeRed) {
    Invoke-Compose -Arguments @('up', '-d', 'nodered')
    Wait-ServiceHealthy 'nodered'
}

Write-Step 'Restauración completa'
Write-Info 'Ejecute scripts\check.ps1 para verificar conectividad.'
