param([string]$OutputPath = $env:GITHUB_ENV)
$ErrorActionPreference = "Stop"

if (!$env:WINDOWS_CSC_LINK -or !$env:WINDOWS_CSC_KEY_PASSWORD) {
  throw "Windows signing certificate secrets are required"
}

$pfx = [Convert]::FromBase64String($env:WINDOWS_CSC_LINK)
$flags = [Security.Cryptography.X509Certificates.X509KeyStorageFlags]::EphemeralKeySet
$signer = [Security.Cryptography.X509Certificates.X509Certificate2]::new(
  $pfx,
  $env:WINDOWS_CSC_KEY_PASSWORD,
  $flags
)
if ($signer.GetNameInfo("SimpleName", $false) -ne "Sumit Bera" -or
    $signer.Subject -ne $signer.Issuer) {
  throw "Expected a self-signed Windows signing certificate for Sumit Bera"
}
$now = [DateTime]::UtcNow
if ($now -lt $signer.NotBefore.ToUniversalTime() -or
    $now -gt $signer.NotAfter.ToUniversalTime()) {
  throw "The Windows signing certificate is not currently valid"
}
$codeSigningOid = "1.3.6.1.5.5.7.3.3"
$eku = $signer.Extensions |
  Where-Object { $_ -is [Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension] }
if (!$eku -or $codeSigningOid -notin $eku.EnhancedKeyUsages.Value) {
  throw "The Windows signing certificate lacks the code-signing usage"
}

$thumbprint = $signer.Thumbprint
$signer.Dispose()
if ($OutputPath) {
  Add-Content -LiteralPath $OutputPath -Value "WINDOWS_CSC_THUMBPRINT=$thumbprint" -Encoding utf8
} else {
  Write-Output $thumbprint
}
