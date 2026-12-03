<#
.SYNOPSIS
  Carga el catálogo de planta (master.*) en la TimescaleDB de esta PC.

.DESCRIPTION
  Descifra secrets\catalog.sql.enc en memoria (pide la frase) y lo ejecuta con psql dentro del contenedor
  timescaledb, en una sola transacción. Idempotente: inserta lo nuevo y actualiza lo que cambió; no borra.
  Con -PlainFile usa secrets\catalog.sql en claro (solo en la PC de quien mantiene el catálogo).
  Requiere el stack levantado y las migraciones aplicadas (docker compose up -d).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\load-catalog.ps1
#>
[CmdletBinding()]
param(
    [SecureString]$Passphrase,
    # Usa secrets\catalog.sql en claro en vez del cifrado
    [switch]$PlainFile
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'lib\Common.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'lib\SiteSecrets.psm1') -Force

$secretsDir = Join-Path (Get-RepoRoot) 'secrets'
Write-Step 'Catálogo de planta'
if ($PlainFile) {
    $file = Join-Path $secretsDir 'catalog.sql'
    if (-not (Test-Path $file)) { Stop-WithError "No existe $file." }
    $sql = [IO.File]::ReadAllText($file)
    Write-Info "Usando $file (en claro)"
} else {
    $file = Join-Path $secretsDir 'catalog.sql.enc'
    if (-not (Test-Path $file)) { Stop-WithError "No existe $file. Cífrelo con scripts\site-secrets.ps1 -Encrypt -Target catalog.sql" }
    if (-not $Passphrase) { $Passphrase = Read-Host -AsSecureString 'Frase de los archivos del sitio' }
    try { $sql = Unprotect-SiteEnv -EncryptedJson ([IO.File]::ReadAllText($file)) -Passphrase $Passphrase } catch { Stop-WithError $_.Exception.Message }
    Write-Ok 'catalog.sql.enc descifrado en memoria'
}

Assert-DockerReady
if ((Get-ServiceHealth 'timescaledb') -ne 'healthy') { Stop-WithError "timescaledb no está healthy. Levante el stack: docker compose up -d" }

# psql dentro del contenedor, con usuario y base de su propio entorno (no pasan por la línea de comandos).
# El SQL va por stdin: PS 5.1 borra las comillas dobles internas de los argumentos a programas externos.
function Invoke-Psql([string]$Sql, [string]$Flags = '-q') {
    $psqlScript = 'psql -X -v ON_ERROR_STOP=1 ' + $Flags + ' -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
    $dockerArgs = (Get-ComposeArgs) + @('exec', '-T', 'timescaledb', 'sh', '-c', $psqlScript)
    # PS 5.1 manda el stdin con $OutputEncoding (ASCII por defecto): se fuerza UTF-8 sin BOM
    $prevEncoding = $OutputEncoding
    $OutputEncoding = New-Object Text.UTF8Encoding($false)
    $prevPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        $out = $Sql | & docker @dockerArgs 2>&1
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevPref
        $OutputEncoding = $prevEncoding
    }
    return @{ Code = $code; Output = @($out | ForEach-Object { "$_" }) }
}

# ON_ERROR_STOP + BEGIN/COMMIT del archivo: cualquier error revierte toda la carga
$result = Invoke-Psql $sql
$sql = $null
if ($result.Code -ne 0) {
    $result.Output | ForEach-Object { Write-Host "         $_" }
    Stop-WithError "La carga del catálogo falló (código $($result.Code)); no se aplicó ningún cambio."
}

$countSql = "SELECT concat_ws(' ', (SELECT count(*) FROM master.area), (SELECT count(*) FROM master.line), (SELECT count(*) FROM master.cell), (SELECT count(*) FROM master.operation), (SELECT count(*) FROM master.line_operation), (SELECT count(*) FROM master.station), (SELECT count(*) FROM master.mold), (SELECT count(*) FROM master.shift_template), (SELECT count(*) FROM master.planner_code), (SELECT count(*) FROM master.planner_code WHERE line_id IS NOT NULL));"
$count = Invoke-Psql $countSql '-At'
if ($count.Code -ne 0) { Stop-WithError "No se pudo contar el catálogo: $($count.Output -join ' ')" }
$c = ($count.Output -join '').Trim() -split ' '
Write-Ok "Catálogo cargado: áreas $($c[0]), líneas $($c[1]), celdas $($c[2]), operaciones $($c[3]), línea-operación $($c[4]), estaciones $($c[5]), moldes $($c[6]), turnos $($c[7]), planner codes $($c[8]) ($($c[9]) con línea)"
