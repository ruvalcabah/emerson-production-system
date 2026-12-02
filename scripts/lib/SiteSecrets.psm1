# Secretos del sitio (iguales en todas las PCs), versionados cifrados en secrets/site.env.enc.
# Compatible con Windows PowerShell 5.1 (.NET Framework 4.7.2+) y PowerShell 7. Sin programas externos.
#
# Formato del archivo cifrado (JSON):
#   AES-256-CBC + HMAC-SHA256 (encrypt-then-MAC). Llaves derivadas de la frase con PBKDF2-SHA256:
#   64 bytes = 32 para AES + 32 para HMAC. El MAC cubre encabezado, salt, IV y texto cifrado:
#   si el archivo se altera o la frase es incorrecta, el descifrado falla con error explícito.
Set-StrictMode -Version 2.0

$script:Format = 'eps-site-env'
$script:FormatVersion = 1
$script:Iterations = 600000
$script:MinPassphraseLength = 24

# Variables que puede traer site.env (todo lo demás es propio de cada estación y se rechaza)
$script:AllowedKeys = @(
    'MSSQL_HOST', 'MSSQL_PORT', 'MSSQL_DATABASE', 'MSSQL_USER', 'MSSQL_PASSWORD',
    'NR_CREDENTIAL_SECRET', 'NR_ADMIN_USER', 'NR_ADMIN_PASSWORD_HASH',
    'POSTGRES_USER', 'POSTGRES_PASSWORD',
    'DOCKHAND_ENCRYPTION_KEY',
    'HTTP_PROXY', 'HTTPS_PROXY', 'NO_PROXY'
)

function Get-SiteSecretsAllowedKeys { return $script:AllowedKeys }
function Get-SiteSecretsMinPassphraseLength { return $script:MinPassphraseLength }

# Texto de un SecureString como bytes UTF-8 (el BSTR intermedio se borra de memoria)
function ConvertTo-PassphraseBytes([SecureString]$Passphrase) {
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Passphrase)
    try {
        $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
        return [Text.Encoding]::UTF8.GetBytes($plain)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

function Get-DerivedKeys([byte[]]$PassphraseBytes, [byte[]]$Salt, [int]$Iterations) {
    $kdf = New-Object Security.Cryptography.Rfc2898DeriveBytes($PassphraseBytes, $Salt, $Iterations,
        [Security.Cryptography.HashAlgorithmName]::SHA256)
    try {
        $all = $kdf.GetBytes(64)
        return @{ Enc = $all[0..31]; Mac = $all[32..63] }
    } finally { $kdf.Dispose() }
}

function Get-MacInput([int]$Iterations, [byte[]]$Salt, [byte[]]$Iv, [byte[]]$Cipher) {
    $header = [Text.Encoding]::UTF8.GetBytes("$($script:Format)|$($script:FormatVersion)|$Iterations|")
    $buffer = New-Object IO.MemoryStream
    foreach ($part in @($header, $Salt, $Iv, $Cipher)) { $buffer.Write($part, 0, $part.Length) }
    return $buffer.ToArray()
}

function Get-Hmac([byte[]]$Key, [byte[]]$Data) {
    $hmac = New-Object Security.Cryptography.HMACSHA256 (, $Key)
    try { return $hmac.ComputeHash($Data) } finally { $hmac.Dispose() }
}

# Comparación en tiempo constante
function Test-BytesEqual([byte[]]$A, [byte[]]$B) {
    if ($A.Length -ne $B.Length) { return $false }
    $diff = 0
    for ($i = 0; $i -lt $A.Length; $i++) { $diff = $diff -bor ($A[$i] -bxor $B[$i]) }
    return ($diff -eq 0)
}

# Cifra el texto de site.env; devuelve el JSON que va en site.env.enc
function Protect-SiteEnv {
    param([Parameter(Mandatory)][string]$PlainText, [Parameter(Mandatory)][SecureString]$Passphrase)
    $salt = New-Object byte[] 16
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($salt)
    $pass = ConvertTo-PassphraseBytes $Passphrase
    try { $keys = Get-DerivedKeys $pass $salt $script:Iterations } finally { [Array]::Clear($pass, 0, $pass.Length) }

    $aes = [Security.Cryptography.Aes]::Create()
    try {
        $aes.Mode = 'CBC'; $aes.Padding = 'PKCS7'; $aes.KeySize = 256
        $aes.Key = [byte[]]$keys.Enc
        $aes.GenerateIV()
        $iv = $aes.IV
        $data = [Text.Encoding]::UTF8.GetBytes($PlainText)
        $encryptor = $aes.CreateEncryptor()
        try { $cipher = $encryptor.TransformFinalBlock($data, 0, $data.Length) } finally { $encryptor.Dispose() }
    } finally { $aes.Dispose() }

    $mac = Get-Hmac ([byte[]]$keys.Mac) (Get-MacInput $script:Iterations $salt $iv $cipher)
    $doc = [ordered]@{
        format     = $script:Format
        version    = $script:FormatVersion
        kdf        = 'PBKDF2-SHA256'
        iterations = $script:Iterations
        cipher     = 'AES-256-CBC+HMAC-SHA256'
        salt       = [Convert]::ToBase64String($salt)
        iv         = [Convert]::ToBase64String($iv)
        ciphertext = [Convert]::ToBase64String($cipher)
        mac        = [Convert]::ToBase64String($mac)
    }
    return ($doc | ConvertTo-Json)
}

# Descifra el JSON de site.env.enc; devuelve el texto de site.env. Falla con error claro si la frase no
# corresponde o el archivo fue alterado.
function Unprotect-SiteEnv {
    param([Parameter(Mandatory)][string]$EncryptedJson, [Parameter(Mandatory)][SecureString]$Passphrase)
    try { $doc = $EncryptedJson | ConvertFrom-Json } catch { throw 'site.env.enc no es un JSON válido.' }
    if ($doc.format -ne $script:Format -or $doc.version -ne $script:FormatVersion) {
        throw "site.env.enc: formato no soportado ($($doc.format) v$($doc.version))."
    }
    $iterations = [int]$doc.iterations
    if ($iterations -lt 100000) { throw 'site.env.enc: número de iteraciones inválido.' }
    $salt = [Convert]::FromBase64String($doc.salt)
    $iv = [Convert]::FromBase64String($doc.iv)
    $cipher = [Convert]::FromBase64String($doc.ciphertext)
    $mac = [Convert]::FromBase64String($doc.mac)

    $pass = ConvertTo-PassphraseBytes $Passphrase
    try { $keys = Get-DerivedKeys $pass $salt $iterations } finally { [Array]::Clear($pass, 0, $pass.Length) }

    $expected = Get-Hmac ([byte[]]$keys.Mac) (Get-MacInput $iterations $salt $iv $cipher)
    if (-not (Test-BytesEqual $expected $mac)) {
        throw 'No se pudo descifrar site.env.enc: la frase es incorrecta o el archivo fue alterado.'
    }
    $aes = [Security.Cryptography.Aes]::Create()
    try {
        $aes.Mode = 'CBC'; $aes.Padding = 'PKCS7'; $aes.KeySize = 256
        $aes.Key = [byte[]]$keys.Enc
        $aes.IV = $iv
        $decryptor = $aes.CreateDecryptor()
        try { $plain = $decryptor.TransformFinalBlock($cipher, 0, $cipher.Length) } finally { $decryptor.Dispose() }
    } finally { $aes.Dispose() }
    return [Text.Encoding]::UTF8.GetString($plain)
}

# Interpreta el texto de site.env (KEY=VALUE, # comentarios, comillas externas opcionales).
# Falla si trae variables fuera de la lista permitida o repetidas.
function ConvertFrom-SiteEnvText {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $result = @{}
    $lineNo = 0
    foreach ($line in ($Text -split "`r?`n")) {
        $lineNo++
        if ($line -match '^\s*(#|$)') { continue }
        if ($line -notmatch '=') { throw "site.env línea ${lineNo}: se esperaba KEY=VALUE." }
        $idx = $line.IndexOf('=')
        $key = $line.Substring(0, $idx).Trim()
        $value = $line.Substring($idx + 1).Trim()
        if ($value.Length -ge 2 -and (($value.StartsWith("'") -and $value.EndsWith("'")) -or ($value.StartsWith('"') -and $value.EndsWith('"')))) {
            $value = $value.Substring(1, $value.Length - 2)
        }
        if ($key -notin $script:AllowedKeys) { throw "site.env línea ${lineNo}: $key no es una variable del sitio (permitidas: $($script:AllowedKeys -join ', '))." }
        if ($result.ContainsKey($key)) { throw "site.env línea ${lineNo}: $key está repetida." }
        $result[$key] = $value
    }
    return $result
}

# Valor listo para escribir en .env: con $ va entre comillas simples (compose interpola $ en otro caso)
function Format-DotEnvValue([string]$Value) {
    if ($Value -match '\$') {
        if ($Value -match "'") { throw "Un valor con `$ no puede contener comilla simple." }
        return "'$Value'"
    }
    return $Value
}

Export-ModuleMember -Function Get-SiteSecretsAllowedKeys, Get-SiteSecretsMinPassphraseLength, Protect-SiteEnv,
    Unprotect-SiteEnv, ConvertFrom-SiteEnvText, Format-DotEnvValue
