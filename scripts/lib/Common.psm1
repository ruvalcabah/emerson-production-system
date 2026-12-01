# Funciones comunes para los scripts de operación. Compatible con Windows PowerShell 5.1.
Set-StrictMode -Version 2.0

# Los contenedores escriben UTF-8; sin esto PS 5.1 muestra los acentos como '?'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

$script:RepoRoot =(Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:NodeRedDataDir = Join-Path $script:RepoRoot 'services\node-red\data'

function Get-RepoRoot { return $script:RepoRoot }
function Get-NodeRedDataDir { return $script:NodeRedDataDir }

# ─── Salida ──────────────────────────────────────────────────────────────────
function Write-Step([string]$Message) { Write-Host "==> $Message" -ForegroundColor Cyan }
function Write-Ok([string]$Message)   { Write-Host "  [OK]   $Message" -ForegroundColor Green }
function Write-Info([string]$Message) { Write-Host "  [..]   $Message" }
function Write-Warn([string]$Message) { Write-Host "  [WARN] $Message" -ForegroundColor Yellow }
function Write-Fail([string]$Message) { Write-Host "  [FAIL] $Message" -ForegroundColor Red }

# Termina el script con un error explícito
function Stop-WithError([string]$Message) {
    Write-Fail $Message
    throw $Message
}

# ─── .env ────────────────────────────────────────────────────────────────────
function Get-EnvFilePath { return (Join-Path $script:RepoRoot '.env') }

# Lee .env como hashtable. Quita comillas simples/dobles externas. No interpreta $.
# Igual que docker compose, una variable definida en el entorno del proceso tiene prioridad
# sobre .env (salvo con -FileOnly, que usa bootstrap para validar/editar el archivo).
function Read-DotEnv {
    param([string]$Path = (Get-EnvFilePath), [switch]$FileOnly)
    if (-not (Test-Path $Path)) { Stop-WithError "No existe $Path. Ejecute scripts\bootstrap.ps1" }
    $result = @{}
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        if ($line -match '^\s*#' -or $line -notmatch '=') { continue }
        $idx = $line.IndexOf('=')
        $key = $line.Substring(0, $idx).Trim()
        $value = $line.Substring($idx + 1).Trim()
        if ($value.Length -ge 2 -and (($value.StartsWith("'") -and $value.EndsWith("'")) -or ($value.StartsWith('"') -and $value.EndsWith('"')))) {
            $value = $value.Substring(1, $value.Length - 2)
        }
        $result[$key] = $value
    }
    if (-not $FileOnly) {
        foreach ($key in @($result.Keys)) {
            $override = [Environment]::GetEnvironmentVariable($key)
            if ($override) { $result[$key] = $override }
        }
    }
    return $result
}

# Escribe texto UTF-8 sin BOM (compose no acepta BOM en .env)
function Write-Utf8NoBom([string]$Path, [string]$Content) {
    [IO.File]::WriteAllText($Path, $Content, (New-Object System.Text.UTF8Encoding($false)))
}

# Reemplaza (o agrega) KEY=VALUE en .env conservando el resto del archivo
function Set-DotEnvValue {
    param([string]$Key, [string]$Value, [string]$Path = (Get-EnvFilePath))
    $lines = [Collections.Generic.List[string]]::new()
    $lines.AddRange([IO.File]::ReadAllLines($Path))
    $found = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match "^\s*$([regex]::Escape($Key))\s*=") { $lines[$i] = "$Key=$Value"; $found = $true }
    }
    if (-not $found) { $lines.Add("$Key=$Value") }
    Write-Utf8NoBom $Path (($lines -join "`n") + "`n")
}

# ─── Docker / compose ────────────────────────────────────────────────────────
# Ejecuta un comando nativo sin que el stderr de docker se convierta en excepción (PS 5.1)
# y falla explícitamente si el código de salida no es 0.
function Invoke-Native {
    param([string]$Exe, [string[]]$Arguments, [switch]$AllowFailure, [switch]$Quiet)
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        if ($Quiet) { $out = & $Exe @Arguments 2>&1 } else { & $Exe @Arguments 2>&1 | ForEach-Object { Write-Host "         $_" } }
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $prev }
    if ($code -ne 0 -and -not $AllowFailure) {
        if ($Quiet -and $out) { $out | ForEach-Object { Write-Host "         $_" } }
        Stop-WithError "Falló: $Exe $($Arguments -join ' ') (código $code)"
    }
    if ($Quiet) { return ,@($out | ForEach-Object { "$_" }) }
}

# Archivos de compose: los de COMPOSE_FILE (entorno o .env, separados por ';') o compose.yaml.
# Así los scripts usan compose.dev.yaml cuando la PC de desarrollo lo tiene activado.
function Get-ComposeArgs {
    $composeFile = [Environment]::GetEnvironmentVariable('COMPOSE_FILE')
    if (-not $composeFile) {
        $envPath = Get-EnvFilePath
        if (Test-Path $envPath) {
            $line = [IO.File]::ReadAllLines($envPath) | Where-Object { $_ -match '^\s*COMPOSE_FILE\s*=' } | Select-Object -Last 1
            if ($line) { $composeFile = ($line -split '=', 2)[1].Trim().Trim("'").Trim('"') }
        }
    }
    if (-not $composeFile) { $composeFile = 'compose.yaml' }
    $result = @('compose', '--project-directory', $script:RepoRoot)
    foreach ($file in ($composeFile -split ';' | Where-Object { $_.Trim() })) {
        $path = $file.Trim()
        if (-not [IO.Path]::IsPathRooted($path)) { $path = Join-Path $script:RepoRoot $path }
        $result += @('-f', $path)
    }
    return $result
}

# docker compose <args> con salida visible; falla si el código no es 0
function Invoke-Compose {
    param([string[]]$Arguments, [switch]$AllowFailure, [switch]$Quiet)
    $all = (Get-ComposeArgs) + $Arguments
    if ($Quiet) { return Invoke-Native -Exe 'docker' -Arguments $all -AllowFailure:$AllowFailure -Quiet }
    Invoke-Native -Exe 'docker' -Arguments $all -AllowFailure:$AllowFailure
}

function Assert-DockerReady {
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
        Stop-WithError 'No se encontró docker en el PATH. Instale/inicie Docker Desktop.'
    }
    $prev = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $null = & docker info --format '{{.ServerVersion}}' 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -ne 0) { Stop-WithError 'El engine de Docker no responde. Inicie Docker Desktop y espere a que diga "Engine running".' }
}

# Id del contenedor de un servicio (vacío si no existe)
function Get-ServiceContainerId([string]$Service) {
    $out = Invoke-Compose -Arguments @('ps', '-a', '-q', $Service) -Quiet -AllowFailure
    return (($out | Where-Object { $_ -match '^[0-9a-f]{12,}$' }) | Select-Object -First 1)
}

# Estado de salud: healthy / unhealthy / starting / running / exited / missing
function Get-ServiceHealth([string]$Service) {
    $id = Get-ServiceContainerId $Service
    if (-not $id) { return 'missing' }
    $fmt = '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}'
    $out = Invoke-Native -Exe 'docker' -Arguments @('inspect', '--format', $fmt, $id) -Quiet -AllowFailure
    return ("$out").Trim()
}

function Wait-ServiceHealthy {
    param([string]$Service, [int]$TimeoutSeconds = 180)
    Write-Info "Esperando a que '$Service' quede healthy (máx. $TimeoutSeconds s)..."
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        $state = Get-ServiceHealth $Service
        if ($state -eq 'healthy') { Write-Ok "'$Service' healthy"; return }
        if ($state -in @('unhealthy', 'exited', 'dead')) { break }
        Start-Sleep -Seconds 3
    }
    Invoke-Compose -Arguments @('logs', '--tail', '40', $Service) -AllowFailure
    Stop-WithError "'$Service' no quedó healthy (estado: $(Get-ServiceHealth $Service)). Revise los logs de arriba."
}

# ─── Utilidades ──────────────────────────────────────────────────────────────
function New-RandomSecret([int]$Length = 40) {
    # Alfanumérico: seguro dentro de URLs (DATABASE_URL), psql y JSON
    $chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'.ToCharArray()
    $bytes = New-Object byte[] $Length
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    return -join ($bytes | ForEach-Object { $chars[$_ % $chars.Length] })
}

function New-Base64Key([int]$Bytes = 32) {
    $buf = New-Object byte[] $Bytes
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($buf)
    return [Convert]::ToBase64String($buf)
}

function Get-FileSha256([string]$Path) {
    return (Get-FileHash -Algorithm SHA256 -Path $Path).Hash.ToLowerInvariant()
}

# Archivos de flujos de la estación: flows-<EPS_OPERATION>.json y su *_cred.json
function Get-FlowFileNames {
    param([hashtable]$EnvVars)
    $operation = $EnvVars['EPS_OPERATION']
    if (-not $operation) { Stop-WithError 'EPS_OPERATION está vacío en .env' }
    return @("flows-$operation.json", "flows-${operation}_cred.json")
}

function Resolve-BackupDir {
    param([hashtable]$EnvVars)
    $dir = 'backups'
    if ($EnvVars.ContainsKey('BACKUP_DIR') -and $EnvVars['BACKUP_DIR']) { $dir = $EnvVars['BACKUP_DIR'] }
    if (-not [IO.Path]::IsPathRooted($dir)) { $dir = Join-Path $script:RepoRoot $dir }
    return $dir
}

# Pide confirmación escribiendo una palabra exacta (no hay -Confirm accidental)
function Confirm-Action([string]$Prompt, [string]$Word) {
    $answer = Read-Host "$Prompt Escriba $Word para continuar"
    if ($answer -cne $Word) { Stop-WithError 'Cancelado por el usuario.' }
}

Export-ModuleMember -Function *
