<#
.SYNOPSIS
  Diagnóstico de la plataforma: servicios, login del editor, puertos y conectividad desde Node-RED.

.DESCRIPTION
  - Estado/health de cada servicio y código de salida de timescaledb-dbmate.
  - Editor: responde y exige login (la Admin API responde 401 sin token).
  - Desde DENTRO de node-red: DNS, TCP y login a SQL Server; login a TimescaleDB y extensión instalada.
  - Conexión TCP desde node-red a cada dispositivo de .env (<NOMBRE>_HOST y <NOMBRE>_PORT).
  Sale con código 1 si alguna prueba falla.

.EXAMPLE
  scripts\check.ps1
.EXAMPLE
  scripts\check.ps1 -SkipMssqlLogin   # solo DNS/TCP hacia SQL Server
#>
[CmdletBinding()]
param([switch]$SkipMssqlLogin)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'lib\Common.psm1') -Force
Assert-DockerReady

$vars = Read-DotEnv
$failures = 0
function Add-Result([bool]$ok, [string]$msg) {
    if ($ok) { Write-Ok $msg } else { Write-Fail $msg; $script:failures++ }
}

# ─── Servicios ───────────────────────────────────────────────────────────────
Write-Step 'Servicios'
# Recién levantados, los servicios pasan por 'starting': esperar hasta 3 minutos a que terminen de arrancar
$services = 'dockhand', 'node-red', 'nuxt-app', 'timescaledb'
$deadline = (Get-Date).AddMinutes(3)
while ((Get-Date) -lt $deadline -and @($services | Where-Object { (Get-ServiceHealth $_) -eq 'starting' }).Count -gt 0) {
    Write-Info 'Esperando a que terminen de arrancar...'
    Start-Sleep -Seconds 5
}
foreach ($svc in $services) {
    $h = Get-ServiceHealth $svc
    Add-Result ($h -eq 'healthy') "$svc : $h"
}
foreach ($svc in @('timescaledb-dbmate')) {
    $id = Get-ServiceContainerId $svc
    if (-not $id) { Add-Result $false "$svc : no se ha ejecutado"; continue }
    $code = ((Invoke-Native -Exe 'docker' -Arguments @('inspect', '--format', '{{.State.ExitCode}}', $id) -Quiet) -join '').Trim()
    Add-Result ($code -eq '0') "$svc : terminó con código $code"
}

# ─── Editor ──────────────────────────────────────────────────────────────────
Write-Step 'Editor de Node-RED'
$base = "http://127.0.0.1:$($vars['NR_HTTP_HOST_PORT'])"
try {
    $login = Invoke-RestMethod -Uri "$base/auth/login" -TimeoutSec 5
    Add-Result ($login.type -eq 'credentials') "Login del editor activo (tipo: $($login.type))"
} catch { Add-Result $false "No responde $base/auth/login : $($_.Exception.Message)" }
try {
    $null = Invoke-WebRequest -Uri "$base/flows" -UseBasicParsing -TimeoutSec 5
    Add-Result $false 'GET /flows respondió sin autenticación (el login no protege la Admin API)'
} catch {
    $status = $null
    if ($_.Exception.Response) { $status = [int]$_.Exception.Response.StatusCode }
    Add-Result ($status -eq 401) "GET /flows sin token -> $status (se espera 401)"
}

# ─── Acceso por nombre de la PC ──────────────────────────────────────────────
if ($vars['EPS_HOSTNAME']) {
    Write-Step "Acceso por nombre ($($vars['EPS_HOSTNAME']))"
    foreach ($url in "http://$($vars['EPS_HOSTNAME']):$($vars['NUXT_HOST_PORT'])/api/health", "http://$($vars['EPS_HOSTNAME']):$($vars['NR_HTTP_HOST_PORT'])/auth/login", "http://$($vars['EPS_HOSTNAME']):$($vars['DOCKHAND_HOST_PORT'])/") {
        try {
            $null = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 5
            Add-Result $true "$url responde"
        } catch { Add-Result $false "$url : $($_.Exception.Message)" }
    }
    # TimescaleDB no habla HTTP: basta con que acepte la conexión TCP
    $pgTarget = "$($vars['EPS_HOSTNAME']):$($vars['PG_HOST_PORT'])"
    $tcp = New-Object System.Net.Sockets.TcpClient
    try {
        if ($tcp.ConnectAsync($vars['EPS_HOSTNAME'], [int]$vars['PG_HOST_PORT']).Wait(5000) -and $tcp.Connected) { Add-Result $true "TimescaleDB $pgTarget acepta conexiones" }
        else { Add-Result $false "TimescaleDB $pgTarget no responde en 5 s" }
    } catch { Add-Result $false "TimescaleDB $pgTarget : $($_.Exception.InnerException.Message)" } finally { $tcp.Dispose() }
    Write-Info 'Desde otras PCs además se necesita la regla de entrada en el firewall de Windows (ver README).'
}

# ─── Dispositivos ────────────────────────────────────────────────────────────
Write-Info 'Dispositivos: se prueban desde node-red en la sección de conectividad (pares <NOMBRE>_HOST/_PORT de .env).'

# ─── Conectividad desde el contenedor ────────────────────────────────────────
Write-Step 'Conectividad desde node-red'
if ((Get-ServiceHealth 'node-red') -ne 'healthy') {
    Add-Result $false 'node-red no está healthy: se omiten pruebas de conectividad'
} else {
    $js = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'lib\connectivity.js'))
    $execArgs = (Get-ComposeArgs) + @('exec', '-T')
    if ($SkipMssqlLogin) { $execArgs += @('-e', 'CHECK_SKIP_MSSQL_LOGIN=1') }
    $execArgs += @('node-red', 'node', '-')
    $prev = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    # El script se envía por stdin: forzar UTF-8 (PS 5.1 usa ASCII por defecto)
    $OutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $lines = $js | & docker @execArgs 2>&1
    $ErrorActionPreference = $prev
    foreach ($line in $lines) {
        $text = "$line"
        if ($text -match '^OK (.*)') { Write-Ok $Matches[1] }
        elseif ($text -match '^SKIP (.*)') { Write-Info "omitido: $($Matches[1])" }
        elseif ($text -match '^FAIL (.*)') { Write-Fail $Matches[1]; $failures++ }
        elseif ($text.Trim()) { Write-Info $text }
    }
}

Write-Step 'Resultado'
if ($failures -gt 0) {
    Write-Fail "$failures prueba(s) fallaron. Diagnóstico: services/node-red/README.md (sección Conectividad)."
    exit 1
}
Write-Ok 'Todas las pruebas pasaron'
