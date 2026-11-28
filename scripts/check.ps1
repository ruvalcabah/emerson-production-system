<#
.SYNOPSIS
  Diagnóstico de la plataforma: servicios, login del editor, puertos y conectividad desde Node-RED.

.DESCRIPTION
  - Estado/health de cada servicio y código de salida de los one-shot (db-migrate, db-roles).
  - Editor: responde; si hay NR_ADMIN_PASSWORD_HASH, verifica que el login esté activo.
  - Desde DENTRO de nodered: DNS, TCP y login a SQL Server; login a TimescaleDB con el rol de app
    y verificación de privilegios mínimos.
  - Puerto del escáner publicado en el host.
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
foreach ($svc in 'timescaledb', 'nodered', 'dockhand') {
    $h = Get-ServiceHealth $svc
    Add-Result ($h -eq 'healthy') "$svc : $h"
}
foreach ($svc in 'db-migrate', 'db-roles') {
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
    Add-Result $true "Editor responde en $base"
    if ($vars['NR_ADMIN_PASSWORD_HASH']) {
        Add-Result ($login.type -eq 'credentials') "Login del editor activo (tipo: $($login.type))"
    } else {
        Write-Info 'Editor sin login (NR_ADMIN_PASSWORD_HASH vacío)'
    }
} catch { Add-Result $false "No responde $base/auth/login : $($_.Exception.Message)" }

# ─── Escáner ─────────────────────────────────────────────────────────────────
Write-Step 'Puerto del escáner'
$scanPort = [int]$vars['SCANNER_TCP_HOST_PORT']
$listening = @(Get-NetTCPConnection -State Listen -LocalPort $scanPort -ErrorAction SilentlyContinue).Count -gt 0
Add-Result $listening "Puerto $scanPort publicado en el host"
Write-Info 'El listener real existe solo cuando el flujo Scan (tcp in) está desplegado con ${SCANNER_TCP_PORT}.'

# ─── Conectividad desde el contenedor ────────────────────────────────────────
Write-Step 'Conectividad desde nodered'
if ((Get-ServiceHealth 'nodered') -ne 'healthy') {
    Add-Result $false 'nodered no está healthy: se omiten pruebas de conectividad'
} else {
    $js = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'lib\connectivity.js'))
    $execArgs = (Get-ComposeArgs) + @('exec', '-T')
    if ($SkipMssqlLogin) { $execArgs += @('-e', 'CHECK_SKIP_MSSQL_LOGIN=1') }
    $execArgs += @('nodered', 'node', '-')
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
    Write-Fail "$failures prueba(s) fallaron. Diagnóstico: services/nodered/README.md (sección Conectividad)."
    exit 1
}
Write-Ok 'Todas las pruebas pasaron'
