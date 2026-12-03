<#
.SYNOPSIS
  Prepara una PC para correr la plataforma. Idempotente: se puede ejecutar las veces que sea.

.DESCRIPTION
  1. Verifica Docker Desktop y docker compose.
  2. Advierte si el repo está dentro de OneDrive.
  3. Crea carpetas (respaldos, lib de Node-RED).
  4. Crea .env desde .env.example si no existe. Toma EPS_HOSTNAME del nombre del equipo.
     Descifra secrets\site.env.enc (pide la frase) y llena los secretos del sitio, iguales en todas las PCs
     (con -Refresh reemplaza los que difieran). Sin site.env.enc genera secretos solo para esta PC.
  5. Genera el hash bcrypt de la contraseña del editor (-SetAdminPassword; obligatorio la primera vez).
  6. Valida variables, formatos y que los puertos de host estén libres.
  7. Valida compose.yaml.
  No construye ni levanta contenedores.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\bootstrap.ps1
#>
[CmdletBinding()]
param(
    # Genera (o regenera) NR_ADMIN_PASSWORD_HASH: contraseña del login del editor
    [switch]$SetAdminPassword,
    [SecureString]$AdminPassword,
    # Frase para descifrar secrets\site.env.enc (si no se da, se pide)
    [SecureString]$SitePassphrase,
    # Reemplaza en .env los valores que difieren de los secretos del sitio (rotación de contraseñas)
    [switch]$Refresh
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'lib\Common.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'lib\SiteSecrets.psm1') -Force

$root = Get-RepoRoot
$envFile = Get-EnvFilePath
$nrImage = 'nodered/node-red:5.0.10-debian'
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
    Write-Warn "El repo está dentro de OneDrive ($root). Se sincronizarían .env, credenciales de Node-RED, node_modules y respaldos."
    Write-Warn 'Recomendado: clonar en una carpeta local no sincronizada, p. ej. C:\emerson-production-system.'
} else {
    Write-Ok "Repo en $root (fuera de OneDrive)"
}

# ─── 3. .env ─────────────────────────────────────────────────────────────────
Write-Step '.env'
$envCreated = $false
if (-not (Test-Path $envFile)) {
    Copy-Item (Join-Path $root '.env.example') $envFile
    $envCreated = $true
    Write-Ok '.env creado desde .env.example'
} else {
    Write-Ok '.env ya existe (no se sobrescribe)'
}
# Secretos del sitio (iguales en todas las PCs): se descifran en memoria desde secrets\site.env.enc.
# Sin -Refresh solo llenan variables vacías; con -Refresh sobrescriben (rotación de contraseñas).
$siteEncFile = Join-Path $root 'secrets\site.env.enc'
if (Test-Path $siteEncFile) {
    Write-Step 'Secretos del sitio (secrets\site.env.enc)'
    if (-not $SitePassphrase) { $SitePassphrase = Read-Host -AsSecureString 'Frase de los secretos del sitio' }
    try {
        $siteText = Unprotect-SiteEnv -EncryptedJson ([IO.File]::ReadAllText($siteEncFile)) -Passphrase $SitePassphrase
        $siteValues = ConvertFrom-SiteEnvText $siteText
    } catch { Stop-WithError $_.Exception.Message }
    $siteText = $null
    $vars = Read-DotEnv -FileOnly
    $applied = @(); $kept = @()
    foreach ($key in ($siteValues.Keys | Sort-Object)) {
        if (-not $siteValues[$key]) { continue }
        $current = if ($vars.ContainsKey($key)) { $vars[$key] } else { '' }
        if ($current -ceq $siteValues[$key]) { continue }
        # En un .env recién creado los valores de la plantilla (p. ej. MSSQL_PORT=1433) ceden ante los del sitio
        if ($current -and -not $Refresh -and -not $envCreated) { $kept += $key; continue }
        Set-DotEnvValue -Key $key -Value (Format-DotEnvValue $siteValues[$key])
        $applied += $key
    }
    $siteValues = $null
    if ($applied.Count -gt 0) { Write-Ok "Aplicadas del sitio: $($applied -join ', ')" } else { Write-Ok '.env ya coincide con los secretos del sitio' }
    if ($kept.Count -gt 0) { Write-Warn "Distintas al sitio, se conservan las de .env (use -Refresh para reemplazarlas): $($kept -join ', ')" }
    if ($Refresh -and $applied -contains 'POSTGRES_PASSWORD') {
        Write-Warn 'POSTGRES_PASSWORD cambió: si la base ya existe, su contraseña NO cambia sola (solo se fija al crear el volumen).'
        Write-Warn 'Cámbiela en la base con ALTER ROLE antes de reiniciar, o Node-RED y dbmate no podrán conectarse.'
    }
} else {
    Write-Warn 'No existe secrets\site.env.enc: los secretos vacíos se generan solo para esta PC (no compartidos).'
}

$vars = Read-DotEnv -FileOnly
$generated = @()
$secrets = @{
    'NR_CREDENTIAL_SECRET'    = { New-RandomSecret 48 }
    'POSTGRES_PASSWORD'       = { New-RandomSecret 32 }
    'DOCKHAND_ENCRYPTION_KEY' = { New-Base64Key 32 }
}
foreach ($key in $secrets.Keys) {
    if (-not $vars.ContainsKey($key) -or -not $vars[$key]) {
        Set-DotEnvValue -Key $key -Value (& $secrets[$key])
        $generated += $key
    }
}
if ($generated.Count -gt 0) { Write-Ok "Secretos generados: $($generated -join ', ')" } else { Write-Ok 'Secretos ya presentes (sin cambios)' }

# Nombre de la PC en la intranet
$vars = Read-DotEnv -FileOnly
if (-not $vars['EPS_HOSTNAME']) {
    Set-DotEnvValue -Key 'EPS_HOSTNAME' -Value $env:COMPUTERNAME.ToLowerInvariant()
    Write-Ok "EPS_HOSTNAME = $($env:COMPUTERNAME.ToLowerInvariant()) (nombre del equipo)"
}

# ─── 4. Hash del editor ──────────────────────────────────────────────────────
$vars = Read-DotEnv -FileOnly
# Solo se pide la contraseña con -SetAdminPassword explícito (nunca un prompt inesperado);
# si el hash está vacío, la validación de abajo lo reporta.
if ($SetAdminPassword) {
    Write-Step "Contraseña del editor para el usuario '$($vars['NR_ADMIN_USER'])'"
    if (-not $AdminPassword) { $AdminPassword = Read-Host -AsSecureString 'Contraseña (mín. 10 caracteres)' }
    $plain = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($AdminPassword))
    if ($plain.Length -lt 10) { Stop-WithError 'La contraseña debe tener al menos 10 caracteres.' }
    # La contraseña viaja por variable de entorno al contenedor, no por línea de comandos.
    # El script de node va sin comillas dobles ni espacios: PowerShell 5.1 borra las comillas dobles internas
    # al pasar argumentos a programas externos (la ruta del módulo llega por la variable BCRYPT_MODULE).
    $env:NR_PW_TMP = $plain
    try {
        $hashOut = Invoke-Native -Exe 'docker' -Quiet -Arguments @('run', '--rm', '-e', 'NR_PW_TMP',
            '-e', 'BCRYPT_MODULE=/usr/src/node-red/node_modules/bcryptjs', '--entrypoint', 'node', $nrImage,
            '-e', 'process.stdout.write(require(process.env.BCRYPT_MODULE).hashSync(process.env.NR_PW_TMP,10))')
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

$required = 'COMPOSE_PROJECT_NAME', 'TZ', 'NR_HTTP_HOST_PORT', 'NR_CREDENTIAL_SECRET', 'NR_ADMIN_USER', 'NUXT_HOST_PORT',
    'EPS_PRODUCTION_LINE', 'EPS_OPERATION', 'MSSQL_HOST', 'MSSQL_PORT', 'MSSQL_DATABASE', 'MSSQL_USER', 'MSSQL_PASSWORD',
    'POSTGRES_USER', 'POSTGRES_PASSWORD', 'PG_DATABASE', 'PG_HOST_PORT',
    'DOCKHAND_HOST_PORT', 'DOCKHAND_ENCRYPTION_KEY'
foreach ($key in $required) {
    if (-not $vars.ContainsKey($key) -or -not $vars[$key]) { $problems.Add("$key está vacío") }
}
# Login del editor obligatorio: el hash debe existir y venir entre comillas simples
if (-not $vars['NR_ADMIN_PASSWORD_HASH']) {
    $problems.Add('NR_ADMIN_PASSWORD_HASH está vacío: ejecute bootstrap.ps1 -SetAdminPassword')
} elseif ($rawEnv -notmatch "(?m)^NR_ADMIN_PASSWORD_HASH='\`$2[aby]\`$\d{2}\`$.{53}'\s*$") {
    $problems.Add("NR_ADMIN_PASSWORD_HASH debe ser un hash bcrypt entre comillas simples (use -SetAdminPassword)")
}
if ($vars['NR_CREDENTIAL_SECRET'] -and $vars['NR_CREDENTIAL_SECRET'].Length -lt 32) { $problems.Add('NR_CREDENTIAL_SECRET debe tener al menos 32 caracteres') }
foreach ($key in 'POSTGRES_PASSWORD', 'POSTGRES_USER', 'PG_DATABASE') {
    if ($vars[$key] -and $vars[$key] -notmatch '^[A-Za-z0-9_-]+$') { $problems.Add("$key solo admite [A-Za-z0-9_-] (va dentro de una URL de conexión)") }
}
if ($vars['MSSQL_PASSWORD'] -and $vars['MSSQL_PASSWORD'] -match '["\\]') { $problems.Add('MSSQL_PASSWORD no puede contener comillas dobles ni backslash (limitación de mssql-plus)') }
foreach ($key in 'NR_HTTP_HOST_PORT', 'NUXT_HOST_PORT', 'MSSQL_PORT', 'PG_HOST_PORT', 'DOCKHAND_HOST_PORT') {
    if ($vars[$key] -and ($vars[$key] -notmatch '^\d+$' -or [int]$vars[$key] -lt 1 -or [int]$vars[$key] -gt 65535)) { $problems.Add("$key no es un puerto válido") }
}
# Estación: la operación define el archivo de flujos (flows-<operación>.json)
if (-not $vars['EPS_STATION']) {
    $problems.Add('EPS_STATION está vacío: clave de la estación en el catálogo, p. ej. COILS-M6-MOLDING-PRESS-1')
} elseif ($vars['EPS_STATION'] -cnotmatch '^[A-Z0-9]+(-[A-Z0-9]+)*$') {
    $problems.Add('EPS_STATION debe ir en mayúsculas con guiones, como en el catálogo (p. ej. COILS-M6-MOLDING-PRESS-1)')
}
if ($vars['EPS_OPERATION'] -and $vars['EPS_OPERATION'] -notmatch '^[a-z0-9]+(-[a-z0-9]+)*$') {
    $problems.Add('EPS_OPERATION debe ir en minúsculas con guiones, p. ej. molding-press')
}
if ($vars['EPS_MODULES'] -and $vars['EPS_MODULES'] -notmatch '^[a-z0-9-]+(,[a-z0-9-]+)*$') {
    $problems.Add('EPS_MODULES: lista separada por comas, sin espacios, p. ej. pokayoke,andon')
}
# Production Dispatch: la estación baja el plan de la PC de Operations y le sube los estatus
if ($vars['EPS_OPERATIONS_HOST'] -and $vars['EPS_OPERATIONS_HOST'] -notmatch '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*$') {
    $problems.Add('EPS_OPERATIONS_HOST: solo el nombre de la PC o FQDN, sin http:// ni puerto (p. ej. mex-eng-039)')
} elseif (-not $vars['EPS_OPERATIONS_HOST'] -and ",$($vars['EPS_MODULES'])," -like '*,dispatch,*') {
    $problems.Add('EPS_OPERATIONS_HOST está vacío y EPS_MODULES incluye dispatch: nombre de la PC de Coils/Operations (agregue la línea si su .env es anterior; ver .env.example)')
}
# Dispositivos: cada <NOMBRE>_PORT definido debe ser un puerto válido
foreach ($key in @($vars.Keys | Where-Object { $_ -match '_PORT$' -and $vars[$_] })) {
    if ($vars[$key] -notmatch '^\d+$' -or [int]$vars[$key] -lt 1 -or [int]$vars[$key] -gt 65535) { $problems.Add("$key no es un puerto válido") }
}
if ($vars['NR_LOG_LEVEL'] -and $vars['NR_LOG_LEVEL'] -notin @('fatal', 'error', 'warn', 'info', 'debug', 'trace')) { $problems.Add('NR_LOG_LEVEL inválido') }

# ─── 6. Puertos de host ──────────────────────────────────────────────────────
Write-Step 'Puertos de host'
# Procesos de Docker Desktop que publican puertos (si es nuestro stack, el puerto está "ocupado" por ellos)
$dockerProcs = @('com.docker.backend', 'wslrelay', 'vpnkit', 'com.docker.proxy', 'docker-proxy')
foreach ($key in 'NR_HTTP_HOST_PORT', 'NUXT_HOST_PORT', 'PG_HOST_PORT', 'DOCKHAND_HOST_PORT') {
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

# ─── 8. compose ──────────────────────────────────────────────────────────────
Write-Step 'compose.yaml'
Invoke-Compose -Arguments @('config', '--quiet')
Write-Ok 'compose.yaml válido con este .env'

Write-Step 'Bootstrap completo'
$hostName = (Read-DotEnv -FileOnly)['EPS_HOSTNAME']
Write-Info "Frontend: http://$($hostName):$($vars['NUXT_HOST_PORT'])   Editor de Node-RED: http://$($hostName):$($vars['NR_HTTP_HOST_PORT'])"
Write-Info 'Siguiente paso: docker compose up -d --build   y luego   scripts\check.ps1 (espera a que todo arranque)'
