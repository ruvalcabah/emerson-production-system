<#
.SYNOPSIS
  Instala nodos de Node-RED DENTRO del contenedor y actualiza package.json / package-lock.json.

.DESCRIPTION
  node_modules vive en el bind mount (services/nodered/data) pero se instala siempre dentro del
  contenedor: los módulos nativos se compilan para Linux. Nunca ejecute npm desde Windows en esa carpeta.

  nr-install.ps1 <paquete@x.y.z>  Instala una versión exacta, guarda con --save-exact y reinicia nodered.
  nr-install.ps1 -Sync             Reinstala desde package-lock.json (npm ci). Úselo tras clonar o restaurar.

.EXAMPLE
  scripts\nr-install.ps1 node-red-contrib-postgresql@0.16.2
.EXAMPLE
  scripts\nr-install.ps1 -Sync
#>
[CmdletBinding(DefaultParameterSetName = 'Install')]
param(
    [Parameter(ParameterSetName = 'Install', Mandatory = $true, Position = 0)]
    [string]$Package,
    [Parameter(ParameterSetName = 'Sync', Mandatory = $true)]
    [switch]$Sync,
    # No arrancar/reiniciar nodered al terminar
    [switch]$NoStart
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'lib\Common.psm1') -Force
Assert-DockerReady

$dataDir = Get-NodeRedDataDir
$lockFile = Join-Path $dataDir 'package-lock.json'
$npmFlags = @('--prefix', '/data', '--no-audit', '--no-fund', '--omit=dev')

$state = Get-ServiceHealth 'nodered'
$wasRunning = $state -in @('healthy', 'starting', 'unhealthy', 'running')

if ($Sync) {
    Write-Step 'Sincronizando node_modules desde el lock'
    # npm ci borra node_modules: con Node-RED corriendo dejaría módulos a medias
    if ($wasRunning) { Write-Info 'Deteniendo nodered'; Invoke-Compose -Arguments @('stop', 'nodered') }
    if (Test-Path $lockFile) {
        $npmCmd = @('ci') + $npmFlags
        Write-Info 'package-lock.json presente: npm ci'
    } else {
        $npmCmd = @('install') + $npmFlags
        Write-Warn 'No hay package-lock.json: npm install lo generará (agréguelo a git).'
    }
    Invoke-Compose -Arguments (@('run', '--rm', '--no-deps', '--entrypoint', 'npm', 'nodered') + $npmCmd)
    Write-Ok 'node_modules sincronizado'
} else {
    # Versión exacta obligatoria: nombre (opcionalmente @scope/) + @x.y.z[-pre]
    if ($Package -notmatch '^(@[a-z0-9][a-z0-9._-]*/)?[a-z0-9][a-z0-9._-]*@\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$') {
        Stop-WithError "Formato inválido: '$Package'. Use paquete@x.y.z con versión exacta (sin ^, ~ ni latest)."
    }
    $before = if (Test-Path (Join-Path $dataDir 'package.json')) { [IO.File]::ReadAllText((Join-Path $dataDir 'package.json')) } else { '' }
    Write-Step "Instalando $Package dentro del contenedor"
    $npmCmd = @('install', '--save-exact') + $npmFlags + @($Package)
    if ($wasRunning) {
        Invoke-Compose -Arguments (@('exec', '-T', 'nodered', 'npm') + $npmCmd)
    } else {
        Invoke-Compose -Arguments (@('run', '--rm', '--no-deps', '--entrypoint', 'npm', 'nodered') + $npmCmd)
    }
    $after = [IO.File]::ReadAllText((Join-Path $dataDir 'package.json'))
    if ($before -eq $after) { Write-Info 'package.json sin cambios (la versión ya estaba instalada)' }
    else {
        Write-Ok 'package.json actualizado'
        if (Get-Command git -ErrorAction SilentlyContinue) {
            Invoke-Native -Exe 'git' -Arguments @('-C', (Get-RepoRoot), '--no-pager', 'diff', '--', 'services/nodered/data/package.json') -AllowFailure
        }
    }
}

if ($NoStart) { Write-Info 'nodered no se arranca (-NoStart)'; return }

# Node-RED carga los módulos al arrancar: reiniciar para que tome los cambios
Write-Step 'Arrancando nodered'
if ($wasRunning -and -not $Sync) { Invoke-Compose -Arguments @('restart', 'nodered') }
else { Invoke-Compose -Arguments @('up', '-d', 'nodered') }
Wait-ServiceHealthy 'nodered'
Write-Info 'Recuerde versionar package.json y package-lock.json.'
