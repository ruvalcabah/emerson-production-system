<#
.SYNOPSIS
  Cifra o descifra los archivos del sitio (iguales en todas las PCs): secretos y catálogo de planta.

.DESCRIPTION
  secrets/site.env      Texto en claro. NO va en git (.gitignore). Solo en la PC de quien mantiene los secretos.
  secrets/site.env.enc  Cifrado (AES-256 + HMAC-SHA256, llave por PBKDF2-SHA256). Sí va en git.

  -Target site.env (por defecto) o catalog.sql (catálogo de planta; lo carga scripts\load-catalog.ps1).
  -Encrypt   <target> -> <target>.enc (pide la frase dos veces, mín. 24 caracteres).
  -Decrypt   <target>.enc -> <target>, para editarlo (no sobrescribe sin -Force).
  Usar la misma frase para ambos archivos.

  bootstrap.ps1 descifra site.env.enc en memoria al desplegar; no necesita site.env.
  Si la frase se filtra, hay que cambiar las contraseñas reales: git conserva las versiones cifradas anteriores.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\site-secrets.ps1 -Decrypt
  (editar secrets\site.env)
  powershell -ExecutionPolicy Bypass -File scripts\site-secrets.ps1 -Encrypt
  powershell -ExecutionPolicy Bypass -File scripts\site-secrets.ps1 -Encrypt -Target catalog.sql
#>
[CmdletBinding(DefaultParameterSetName = 'Encrypt')]
param(
    [Parameter(ParameterSetName = 'Encrypt', Mandatory)][switch]$Encrypt,
    [Parameter(ParameterSetName = 'Decrypt', Mandatory)][switch]$Decrypt,
    [Parameter(ParameterSetName = 'Decrypt')][switch]$Force,
    [ValidateSet('site.env', 'catalog.sql')][string]$Target = 'site.env',
    [SecureString]$Passphrase
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'lib\Common.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'lib\SiteSecrets.psm1') -Force

$secretsDir = Join-Path (Get-RepoRoot) 'secrets'
$plainFile = Join-Path $secretsDir $Target
$encFile = Join-Path $secretsDir "$Target.enc"

function Get-SecureLength([SecureString]$Value) { return $Value.Length }

if ($Encrypt) {
    Write-Step "Cifrar secrets\$Target"
    if (-not (Test-Path $plainFile)) { Stop-WithError "No existe $plainFile. Use -Decrypt o créelo (site.env: desde secrets\site.env.example)." }
    $text = [IO.File]::ReadAllText($plainFile)
    $summary = "$($text.Length) caracteres"
    if ($Target -eq 'site.env') {
        # Valida antes de cifrar: variables permitidas y sin repetir
        try { $values = ConvertFrom-SiteEnvText $text } catch { Stop-WithError $_.Exception.Message }
        $empty = @(Get-SiteSecretsAllowedKeys | Where-Object { $_ -notmatch '_PROXY$' -and -not $values[$_] })
        if ($empty.Count -gt 0) { Write-Warn "Variables vacías o ausentes (bootstrap las reportará): $($empty -join ', ')" }
        $summary = "$($values.Count) variables"
    }

    $min = Get-SiteSecretsMinPassphraseLength
    if (-not $Passphrase) {
        $Passphrase = Read-Host -AsSecureString "Frase de cifrado (mín. $min caracteres)"
        $confirm = Read-Host -AsSecureString 'Repita la frase'
        $a = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Passphrase)
        $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($confirm)
        try {
            $same = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($a) -ceq [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b)
        } finally {
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($a); [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b)
        }
        if (-not $same) { Stop-WithError 'Las frases no coinciden.' }
    }
    if ((Get-SecureLength $Passphrase) -lt $min) { Stop-WithError "La frase debe tener al menos $min caracteres." }

    $json = Protect-SiteEnv -PlainText $text -Passphrase $Passphrase
    # Verificación: se descifra lo recién cifrado antes de escribirlo
    if ((Unprotect-SiteEnv -EncryptedJson $json -Passphrase $Passphrase) -cne $text) { Stop-WithError 'La verificación del cifrado falló.' }
    Write-Utf8NoBom $encFile ($json + "`n")
    Write-Ok "Escrito $encFile ($summary). Haga commit de este archivo, nunca de $Target."
}

if ($Decrypt) {
    Write-Step "Descifrar secrets\$Target.enc"
    if (-not (Test-Path $encFile)) { Stop-WithError "No existe $encFile." }
    if ((Test-Path $plainFile) -and -not $Force) { Stop-WithError "$plainFile ya existe. Use -Force para sobrescribirlo." }
    if (-not $Passphrase) { $Passphrase = Read-Host -AsSecureString 'Frase de cifrado' }
    try { $text = Unprotect-SiteEnv -EncryptedJson ([IO.File]::ReadAllText($encFile)) -Passphrase $Passphrase } catch { Stop-WithError $_.Exception.Message }
    Write-Utf8NoBom $plainFile $text
    Write-Ok "Escrito $plainFile (en claro, fuera de git). Edítelo y vuelva a cifrar con -Encrypt."
}
