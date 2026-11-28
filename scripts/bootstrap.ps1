<#
.SYNOPSIS
  Prepara una PC para correr la plataforma. Idempotente: se puede ejecutar las veces que sea.

.DESCRIPTION
  1. Verifica Docker Desktop y docker compose.
  2. Advierte si el repo está dentro de OneDrive.
  3. Crea carpetas (respaldos, lib de Node-RED).
  4. Crea .env desde .env.example si no existe y genera los secretos vacíos (nunca sobrescribe uno existente).
  5. Opcional: genera el hash bcrypt del usuario del editor (-SetAdminPassword).
  6. Valida variables, formatos y que los puertos de host estén libres.
  7. Valida compose.yaml e instala los nodos de Node-RED si falta node_modules.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\bootstrap.ps1 -SetAdminPassword
#>
[CmdletBinding()]
param(
    # Genera (o regenera) NR_ADMIN_PASSWORD_HASH. Si no se pasa -AdminPassword, lo pide.
    [switch]$SetAdminPassword,
    [SecureString]$AdminPassword,
    # No instala node_modules aunque falte
    [switch]$SkipNodeInstall
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'lib\Common.psm1') -Force

$root = Get-RepoRoot
$envFile = Get-EnvFilePath
$nrImage = 'nodered/node-red:4.1.18-debian'
$problems = New-Object System.Collections.Generic.List[string]

# ─── 1. Docker ───────────────────────────────────────────────────────────────
Write-Step 'Docker'
Assert-DockerReady
$composeVersion = (Invoke-Native -Exe 'docker' -Arguments @('compose', 'version', '--short') -Quiet) -join ''
Write-Ok "Docker engine activo; compose $composeVersion"

# ─── 2. Ubicación ────────────────────────────────────────────────────────────
Write-Step 'Ubicación del repo'
$oneDriveRoots = @($env:OneDrive, $env:OneDriveCommercial, $env:OneDriveConsumer) | Where-Object { $_ }
$inOneDrive = $false
foreach ($od in $oneDriveRoots) { if ($root.StartsWith($od, [StringComparison]::OrdinalIgnoreCase)) { $inOneDrive = $true } }
if ($inOneDrive -or $root -match 'OneDrive') {
    Write-Warn "El repo está dentro de OneDrive ($root). Se sincronizarían .env, flows_cred.json, node_modules y respaldos."
    Write-Warn 'Recomendado: clonar en una carpeta local no sincronizada, p. ej. C:\pokayoke.'
} else {
    Write-Ok "Repo en $root (fuera de OneDrive)"
}

# ─── 3. .env ─────────────────────────────────────────────────────────────────
Write-Step '.env'
if (-not (Test-Path $envFile)) {
    Copy-Item (Join-Path $root '.env.example') $envFile
    Write-Ok '.env creado desde .env.example'
} else {
    Write-Ok '.env ya existe (no se sobrescribe)'
}
$vars = Read-DotEnv -FileOnly
$generated = @()
$secrets = @{
    'NR_CREDENTIAL_SECRET'    = { New-RandomSecret 48 }
    'POSTGRES_PASSWORD'       = { New-RandomSecret 32 }
    'PG_APP_PASSWORD'         = { New-RandomSecret 32 }
    'DOCKHAND_ENCRYPTION_KEY' = { New-Base64Key 32 }
}
foreach ($key in $secrets.Keys) {
    if (-not $vars.ContainsKey($key) -or -not $vars[$key]) {
        Set-DotEnvValue -Key $key -Value (& $secrets[$key])
        $generated += $key
    }
}
if ($generated.Count -gt 0) { Write-Ok "Secretos generados: $($generated -join ', ')" } else { Write-Ok 'Secretos ya presentes (sin cambios)' }

# ─── 4. Hash del editor ──────────────────────────────────────────────────────
$vars = Read-DotEnv -FileOnly
# Solo se pide la contraseña con -SetAdminPassword explícito (nunca un prompt inesperado);
# si el hash está vacío, la validación de abajo lo reporta.
if ($SetAdminPassword) {
    Write-Step "Contraseña del editor para el usuario '$($vars['NR_ADMIN_USER'])'"
    if (-not $AdminPassword) { $AdminPassword = Read-Host -AsSecureString 'Contraseña (mín. 10 caracteres)' }
    $plain = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($AdminPassword))
    if ($plain.Length -lt 10) { Stop-WithError 'La contraseña debe tener al menos 10 caracteres.' }
    # La contraseña viaja por variable de entorno al contenedor, no por línea de comandos
    $env:NR_PW_TMP = $plain
    try {
        $hashOut = Invoke-Native -Exe 'docker' -Quiet -Arguments @('run', '--rm', '-e', 'NR_PW_TMP', '--entrypoint', 'node', $nrImage,
            '-e', 'process.stdout.write(require("/usr/src/node-red/node_modules/bcryptjs").hashSync(process.env.NR_PW_TMP, 10))')
    } finally {
        Remove-Item Env:\NR_PW_TMP -ErrorAction SilentlyContinue
        $plain = $null
    }
    $hash = ($hashOut | Where-Object { $_ -match '^\$2[aby]\$' } | Select-Object -First 1)
    if (-not $hash) { Stop-WithError 'No se pudo generar el hash bcrypt.' }
    # Comillas simples: compose no interpola el $ del hash
    Set-DotEnvValue -Key 'NR_ADMIN_PASSWORD_HASH' -Value "'$hash'"
    Write-Ok 'NR_ADMIN_PASSWORD_HASH actualizado en .env'
}

# ─── 5. Validaciones ─────────────────────────────────────────────────────────
Write-Step 'Validación de .env'
$vars = Read-DotEnv -FileOnly
$rawEnv = [IO.File]::ReadAllText($envFile)

$required = 'COMPOSE_PROJECT_NAME', 'TZ', 'NR_HTTP_HOST_PORT', 'NR_CREDENTIAL_SECRET',
    'SCANNER_TCP_PORT', 'SCANNER_TCP_HOST_PORT', 'MSSQL_HOST', 'MSSQL_PORT', 'MSSQL_DATABASE', 'MSSQL_USER', 'MSSQL_PASSWORD',
    'POSTGRES_USER', 'POSTGRES_PASSWORD', 'PG_DATABASE', 'PG_HOST_PORT', 'PG_APP_USER', 'PG_APP_PASSWORD',
    'DOCKHAND_HOST_PORT', 'DOCKHAND_ENCRYPTION_KEY'
foreach ($key in $required) {
    if (-not $vars.ContainsKey($key) -or -not $vars[$key]) { $problems.Add("$key está vacío") }
}
# Login del editor opcional: solo se valida el formato si hay hash
if (-not $vars['NR_ADMIN_PASSWORD_HASH']) {
    Write-Info 'Editor sin login (NR_ADMIN_PASSWORD_HASH vacío)'
} elseif ($rawEnv -notmatch "(?m)^NR_ADMIN_PASSWORD_HASH='\`$2[aby]\`$\d{2}\`$.{53}'\s*$") {
    $problems.Add("NR_ADMIN_PASSWORD_HASH debe ser un hash bcrypt entre comillas simples (use -SetAdminPassword)")
}
if ($vars['NR_CREDENTIAL_SECRET'] -and $vars['NR_CREDENTIAL_SECRET'].Length -lt 32) { $problems.Add('NR_CREDENTIAL_SECRET debe tener al menos 32 caracteres') }
foreach ($key in 'POSTGRES_PASSWORD', 'PG_APP_PASSWORD', 'POSTGRES_USER', 'PG_DATABASE') {
    if ($vars[$key] -and $vars[$key] -notmatch '^[A-Za-z0-9_-]+$') { $problems.Add("$key solo admite [A-Za-z0-9_-] (va dentro de una URL de conexión)") }
}
if ($vars['PG_APP_USER'] -and $vars['PG_APP_USER'] -ne 'nodered_app') { $problems.Add('PG_APP_USER debe ser nodered_app (es el rol que crea la migración)') }
if ($vars['MSSQL_PASSWORD'] -and $vars['MSSQL_PASSWORD'] -match '["\\]') { $problems.Add('MSSQL_PASSWORD no puede contener comillas dobles ni backslash (limitación de mssql-plus)') }
foreach ($key in 'NR_HTTP_HOST_PORT', 'SCANNER_TCP_PORT', 'SCANNER_TCP_HOST_PORT', 'MSSQL_PORT', 'PG_HOST_PORT', 'DOCKHAND_HOST_PORT') {
    if ($vars[$key] -and ($vars[$key] -notmatch '^\d+$' -or [int]$vars[$key] -lt 1 -or [int]$vars[$key] -gt 65535)) { $problems.Add("$key no es un puerto válido") }
}
if ($vars['NR_LOG_LEVEL'] -and $vars['NR_LOG_LEVEL'] -notin @('fatal', 'error', 'warn', 'info', 'debug', 'trace')) { $problems.Add('NR_LOG_LEVEL inválido') }

# ─── 6. Puertos de host ──────────────────────────────────────────────────────
Write-Step 'Puertos de host'
# Procesos de Docker Desktop que publican puertos (si es nuestro stack, el puerto está "ocupado" por ellos)
$dockerProcs = @('com.docker.backend', 'wslrelay', 'vpnkit', 'com.docker.proxy', 'docker-proxy')
foreach ($key in 'NR_HTTP_HOST_PORT', 'SCANNER_TCP_HOST_PORT', 'PG_HOST_PORT', 'DOCKHAND_HOST_PORT') {
    if (-not $vars[$key] -or $vars[$key] -notmatch '^\d+$') { continue }
    $port = [int]$vars[$key]
    $listeners = @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)
    if ($listeners.Count -eq 0) { Write-Ok "$key=$port libre"; continue }
    $procNames = @($listeners | ForEach-Object { (Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue).ProcessName } | Select-Object -Unique)
    $foreign = @($procNames | Where-Object { $_ -and $_ -notin $dockerProcs })
    if ($foreign.Count -eq 0) {
        Write-Ok "$key=$port publicado por Docker (stack ya levantado)"
    } else {
        $pids = ($listeners | Select-Object -ExpandProperty OwningProcess -Unique) -join ', '
        $problems.Add("$key=$port ocupado por: $($foreign -join ', ') (PID $pids). Deténgalo o cambie el puerto en .env")
    }
}

# ─── 7. Carpetas ─────────────────────────────────────────────────────────────
Write-Step 'Carpetas'
$backupDir = Resolve-BackupDir $vars
foreach ($dir in @($backupDir, (Join-Path (Get-NodeRedDataDir) 'lib'))) {
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null; Write-Ok "Creada $dir" } else { Write-Ok "Existe $dir" }
}
if ($backupDir -match 'OneDrive') { Write-Warn "BACKUP_DIR está dentro de OneDrive: $backupDir" }
# Permisos UID 1000: en Docker Desktop (Windows) los bind mounts NTFS no aplican UID; no hay nada que preparar.
Write-Info 'Permisos: Docker Desktop no aplica UID/GID sobre NTFS; el contenedor (UID 1000) puede escribir en /data.'

if ($problems.Count -gt 0) {
    Write-Step 'Problemas encontrados'
    $problems | ForEach-Object { Write-Fail $_ }
    Stop-WithError "$($problems.Count) problema(s) en la configuración. Corrija .env y vuelva a ejecutar."
}
Write-Ok '.env válido'

# ─── 8. compose y nodos ──────────────────────────────────────────────────────
Write-Step 'compose.yaml'
Invoke-Compose -Arguments @('config', '--quiet')
Write-Ok 'compose.yaml válido con este .env'

if (-not $SkipNodeInstall -and -not (Test-Path (Join-Path (Get-NodeRedDataDir) 'node_modules'))) {
    Write-Step 'Nodos de Node-RED (node_modules no existe)'
    & (Join-Path $PSScriptRoot 'nr-install.ps1') -Sync -NoStart
} else {
    Write-Ok 'node_modules presente (use nr-install.ps1 -Sync para reinstalar desde el lock)'
}

Write-Step 'Bootstrap completo'
Write-Info 'Siguiente paso: docker compose up -d   y luego   scripts\check.ps1'
