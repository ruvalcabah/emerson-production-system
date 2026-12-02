<#
.SYNOPSIS
  Cifra o descifra los secretos del sitio (iguales en todas las PCs).

.DESCRIPTION
  secrets/site.env      Texto en claro. NO va en git (.gitignore). Solo en la PC de quien mantiene los secretos.
  secrets/site.env.enc  Cifrado (AES-256 + HMAC-SHA256, llave por PBKDF2-SHA256). Sí va en git.

  -Encrypt   site.env -> site.env.enc (pide la frase dos veces, mín. 24 caracteres).
  -Decrypt   site.env.enc -> site.env, para editarlo (no sobrescribe site.env sin -Force).

  bootstrap.ps1 descifra site.env.enc en memoria al desplegar; no necesita site.env.
  Si la frase se filtra, hay que cambiar las contraseñas reales: git conserva las versiones cifradas anteriores.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\site-secrets.ps1 -Decrypt
  (editar secrets\site.env)
  powershell -ExecutionPolicy Bypass -File scripts\site-secrets.ps1 -Encrypt
#>
[CmdletBinding(DefaultParameterSetName = 'Encrypt')]
param(
    [Parameter(ParameterSetName = 'Encrypt', Mandatory)][switch]$Encrypt,
    [Parameter(ParameterSetName = 'Decrypt', Mandatory)][switch]$Decrypt,
    [Parameter(ParameterSetName = 'Decrypt')][switch]$Force,
    [SecureString]$Passphrase
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'lib\Common.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'lib\SiteSecrets.psm1') -Force

$secretsDir = Join-Path (Get-RepoRoot) 'secrets'
$plainFile = Join-Path $secretsDir 'site.env'
$encFile = Join-Path $secretsDir 'site.env.enc'

function Get-SecureLength([SecureString]$Value) { return $Value.Length }

if ($Encrypt) {
    Write-Step 'Cifrar secrets\site.env'
    if (-not (Test-Path $plainFile)) { Stop-WithError "No existe $plainFile. Cópielo de secrets\site.env.example o use -Decrypt." }
    $text = [IO.File]::ReadAllText($plainFile)
    # Valida antes de cifrar: variables permitidas y sin repetir
    try { $values = ConvertFrom-SiteEnvText $text } catch { Stop-WithError $_.Exception.Message }
    $empty = @(Get-SiteSecretsAllowedKeys | Where-Object { $_ -notmatch '_PROXY$' -and -not $values[$_] })
    if ($empty.Count -gt 0) { Write-Warn "Variables vacías o ausentes (bootstrap las reportará): $($empty -join ', ')" }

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
    Write-Ok "Escrito $encFile ($($values.Count) variables). Haga commit de este archivo, nunca de site.env."
}

if ($Decrypt) {
    Write-Step 'Descifrar secrets\site.env.enc'
    if (-not (Test-Path $encFile)) { Stop-WithError "No existe $encFile." }
    if ((Test-Path $plainFile) -and -not $Force) { Stop-WithError "$plainFile ya existe. Use -Force para sobrescribirlo." }
    if (-not $Passphrase) { $Passphrase = Read-Host -AsSecureString 'Frase de cifrado' }
    try { $text = Unprotect-SiteEnv -EncryptedJson ([IO.File]::ReadAllText($encFile)) -Passphrase $Passphrase } catch { Stop-WithError $_.Exception.Message }
    Write-Utf8NoBom $plainFile $text
    Write-Ok "Escrito $plainFile (en claro, fuera de git). Edítelo y vuelva a cifrar con -Encrypt."
}
