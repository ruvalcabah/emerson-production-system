<#
.SYNOPSIS
  Restaura un respaldo creado por backup.ps1.

.DESCRIPTION
  restore.ps1 <nombre> [-Target NodeRed|Db|All] [-Restart] [-Force]

  NodeRed (default): verifica sha256, hace un respaldo de seguridad del estado actual y copia
    flows-<operación>.json, su *_cred.json, package.json y package-lock.json a services/node-red/data.
    - Si package*.json cambiaron: reconstruye la imagen.
    - Si no: recarga los flujos SIN reiniciar el contenedor con la Admin API
      (POST /flows, header Node-RED-Deployment-Type: reload), que relee flows y credenciales del disco.
      Si el editor tiene login, pide la contraseña. Con -Restart reinicia el contenedor en su lugar.
  Db: detiene node-red, recrea la BD, restaura el dump con timescaledb_pre_restore()/post_restore(),
    aplica migraciones pendientes y arranca node-red.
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
$flowFiles = Get-FlowFileNames $vars
if ($doNodeRed -and -not (Test-Path (Join-Path $source "node-red\$($flowFiles[0])"))) {
    Stop-WithError "El respaldo no contiene $($flowFiles[0]) (operación de esta PC: $($vars['EPS_OPERATION']))"
}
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
    Invoke-Compose -Arguments @('stop', 'node-red')
    $tmp = '/tmp/restore.dump'
    Invoke-Compose -Quiet -Arguments @('cp', (Join-Path $source 'timescaledb.dump'), "timescaledb:$tmp") | Out-Null
    $psqlPg = @('exec', '-T', 'timescaledb', 'psql', '-X', '-v', 'ON_ERROR_STOP=1', '-U', $su, '-d', 'postgres', '-c')
    Invoke-Compose -Arguments ($psqlPg + "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '$db' AND pid <> pg_backend_pid()")
    # dropdb/createdb en lugar de SQL con comillas dobles (PowerShell 5.1 las borra al pasarlas a docker)
    Invoke-Compose -Arguments @('exec', '-T', 'timescaledb', 'dropdb', '-U', $su, '--if-exists', $db)
    Invoke-Compose -Arguments @('exec', '-T', 'timescaledb', 'createdb', '-U', $su, $db)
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
    Write-Step 'Migraciones pendientes'
    Invoke-Compose -Arguments @('run', '--rm', 'timescaledb-dbmate')
}

# ─── Node-RED ────────────────────────────────────────────────────────────────
if ($doNodeRed) {
    Write-Step 'Restaurando archivos de Node-RED'
    $pkgChanged = $false
    foreach ($file in 'package.json', 'package-lock.json') {
        $src = Join-Path $source "node-red\$file"; $dst = Join-Path $dataDir $file
        if ((Test-Path $src) -and (-not (Test-Path $dst) -or (Get-FileSha256 $src) -ne (Get-FileSha256 $dst))) { $pkgChanged = $true }
    }
    foreach ($file in ($flowFiles + @('package.json', 'package-lock.json'))) {
        $src = Join-Path $source "node-red\$file"
        if (Test-Path $src) { Copy-Item -LiteralPath $src -Destination $dataDir -Force; Write-Ok $file }
        else { Write-Warn "$file no está en el respaldo (se conserva el actual)" }
    }
    # Contexto persistente (totalizadores de ciclos): se restaura con node-red detenido para que no lo sobrescriba
    $contextSrc = Join-Path $source 'node-red\context'
    if (Test-Path $contextSrc) {
        Invoke-Compose -Arguments @('stop', 'node-red')
        $contextDst = Join-Path $dataDir 'context'
        if (Test-Path $contextDst) { Remove-Item -LiteralPath $contextDst -Recurse -Force }
        Copy-Item -LiteralPath $contextSrc -Destination $dataDir -Recurse
        Write-Ok 'context/'
        $Restart = $true
    }

    if ($pkgChanged) {
        # Los nodos se instalan al construir la imagen desde package.json
        Write-Step 'package*.json cambiaron: reconstruyendo node-red'
        Invoke-Compose -Arguments @('up', '-d', '--build', 'node-red')
        Wait-ServiceHealthy 'node-red'
    } elseif ($Restart -or $doDb -or (Get-ServiceHealth 'node-red') -ne 'healthy') {
        Write-Step 'Arrancando/reiniciando node-red'
        Invoke-Compose -Arguments @('up', '-d', 'node-red')
        Invoke-Compose -Arguments @('restart', 'node-red')
        Wait-ServiceHealthy 'node-red'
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
            # Con Deployment-Type reload, Node-RED relee del disco los flujos y sus credenciales
            $body = [Text.Encoding]::UTF8.GetBytes([IO.File]::ReadAllText((Join-Path $dataDir $flowFiles[0])))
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
    Invoke-Compose -Arguments @('up', '-d', 'node-red')
    Wait-ServiceHealthy 'node-red'
}

Write-Step 'Restauración completa'
Write-Info 'Ejecute scripts\check.ps1 para verificar conectividad.'
