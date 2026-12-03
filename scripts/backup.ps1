<#
.SYNOPSIS
  Respaldo con fecha de Node-RED (flows, credenciales cifradas, package*.json, settings.js) y pg_dump de TimescaleDB.

.DESCRIPTION
  Crea <BACKUP_DIR>\<yyyyMMdd-HHmmss>[-label]\ con:
    node-red\flows-<operación>.json, flows-<operación>_cred.json, package.json, package-lock.json, settings.js
    timescaledb.dump   (pg_dump -Fc)
    manifest.json      (versiones de imágenes y extensión, sha256 de cada archivo)
  Solo LEE los archivos de Node-RED. Conserva los BACKUP_KEEP respaldos más recientes.

  IMPORTANTE: .env no se respalda. El archivo *_cred.json solo se puede descifrar con el mismo NR_CREDENTIAL_SECRET.

.EXAMPLE
  scripts\backup.ps1
.EXAMPLE
  scripts\backup.ps1 -Label pre-upgrade
#>
[CmdletBinding()]
param(
    [ValidatePattern('^[a-z0-9-]{0,30}$')]
    [string]$Label = '',
    # Respaldo solo de Node-RED (sin BD)
    [switch]$SkipDb
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'lib\Common.psm1') -Force
Assert-DockerReady

$vars = Read-DotEnv
$dataDir = Get-NodeRedDataDir
$backupRoot = Resolve-BackupDir $vars
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$name = if ($Label) { "$stamp-$Label" } else { $stamp }
$target = Join-Path $backupRoot $name
$nrTarget = Join-Path $target 'node-red'

Write-Step "Respaldo $name -> $target"
New-Item -ItemType Directory -Force $nrTarget | Out-Null

$manifest = [ordered]@{
    name       = $name
    created_at = (Get-Date).ToString('o')
    host       = $env:COMPUTERNAME
    images     = @(Invoke-Compose -Arguments @('config', '--images') -Quiet | Where-Object { $_ -match ':' } | Sort-Object -Unique)
    timescaledb_extension = $null
    files      = [ordered]@{}
    missing    = @()
}

# ─── Node-RED ────────────────────────────────────────────────────────────────
Write-Step 'Node-RED'
$flowFiles = Get-FlowFileNames $vars
$manifest['station_operation'] = $vars['EPS_OPERATION']
foreach ($file in ($flowFiles + @('package.json', 'package-lock.json', 'settings.js'))) {
    $src = Join-Path $dataDir $file
    if (Test-Path $src) {
        Copy-Item -LiteralPath $src -Destination $nrTarget
        $manifest.files["node-red/$file"] = Get-FileSha256 (Join-Path $nrTarget $file)
        Write-Ok $file
    } else {
        $manifest.missing += "node-red/$file"
        Write-Warn "$file no existe (no se respalda)"
    }
}
# Contexto persistente (totalizadores de ciclos de las prensas, docs/05)
$contextDir = Join-Path $dataDir 'context'
if (Test-Path $contextDir) {
    Copy-Item -LiteralPath $contextDir -Destination $nrTarget -Recurse
    $manifest.files['node-red/context'] = 'directory'
    Write-Ok 'context/'
}

# ─── TimescaleDB ─────────────────────────────────────────────────────────────
if ($SkipDb) {
    Write-Warn 'BD omitida (-SkipDb)'
} else {
    Write-Step 'TimescaleDB (pg_dump -Fc)'
    if ((Get-ServiceHealth 'timescaledb') -ne 'healthy') { Stop-WithError 'timescaledb no está healthy; no se puede respaldar la BD (use -SkipDb para solo Node-RED).' }
    $ext = Invoke-Compose -Quiet -Arguments @('exec', '-T', 'timescaledb', 'psql', '-X', '-tA', '-U', $vars['POSTGRES_USER'], '-d', $vars['PG_DATABASE'],
        '-c', "SELECT extversion FROM pg_extension WHERE extname = 'timescaledb'")
    $manifest.timescaledb_extension = (($ext | Where-Object { $_ -match '^\d' }) | Select-Object -First 1)
    # El dump se escribe dentro del contenedor y se copia con "compose cp": el pipe de PowerShell corrompe binarios
    $tmp = "/tmp/backup-$stamp.dump"
    Invoke-Compose -Arguments @('exec', '-T', 'timescaledb', 'pg_dump', '-U', $vars['POSTGRES_USER'], '-d', $vars['PG_DATABASE'], '-Fc', '-f', $tmp)
    try {
        Invoke-Compose -Quiet -Arguments @('cp', "timescaledb:$tmp", (Join-Path $target 'timescaledb.dump')) | Out-Null
    } finally {
        Invoke-Compose -Quiet -AllowFailure -Arguments @('exec', '-T', 'timescaledb', 'rm', '-f', $tmp) | Out-Null
    }
    $manifest.files['timescaledb.dump'] = Get-FileSha256 (Join-Path $target 'timescaledb.dump')
    Write-Ok "timescaledb.dump (extensión $($manifest.timescaledb_extension))"
}

Write-Utf8NoBom (Join-Path $target 'manifest.json') ($manifest | ConvertTo-Json -Depth 5)
Write-Ok 'manifest.json'

# ─── Retención ───────────────────────────────────────────────────────────────
$keep = 14
if ($vars['BACKUP_KEEP'] -match '^\d+$') { $keep = [int]$vars['BACKUP_KEEP'] }
$all = @(Get-ChildItem -Directory $backupRoot | Where-Object { $_.Name -match '^\d{8}-\d{6}' -and (Test-Path (Join-Path $_.FullName 'manifest.json')) } | Sort-Object Name -Descending)
if ($keep -gt 0 -and $all.Count -gt $keep) {
    foreach ($old in $all[$keep..($all.Count - 1)]) {
        Remove-Item -Recurse -Force -LiteralPath $old.FullName
        Write-Info "Eliminado respaldo antiguo $($old.Name) (BACKUP_KEEP=$keep)"
    }
}

Write-Step 'Respaldo completo'
Write-Ok $target
Write-Warn ".env NO está en el respaldo: guárdelo aparte. Sin NR_CREDENTIAL_SECRET, $($flowFiles[1]) no se puede descifrar."
