$ErrorActionPreference = "Stop"
$script = Join-Path $PSScriptRoot '../scripts/get-windows-signing-thumbprint.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$pfx = Join-Path $root 'signer.pfx'
$output = Join-Path $root 'environment'
$signedFile = Join-Path $root 'sample.ps1'
$passwordText = [guid]::NewGuid().ToString()
$password = ConvertTo-SecureString $passwordText -AsPlainText -Force
$certificate = $null

try {
  New-Item -ItemType Directory -Path $root | Out-Null
  $certificate = New-SelfSignedCertificate `
    -Subject 'CN=Sumit Bera' `
    -Type CodeSigningCert `
    -CertStoreLocation Cert:\CurrentUser\My
  Export-PfxCertificate -Cert $certificate -FilePath $pfx -Password $password | Out-Null
  $env:WINDOWS_CSC_LINK = [Convert]::ToBase64String([IO.File]::ReadAllBytes($pfx))
  $env:WINDOWS_CSC_KEY_PASSWORD = $passwordText

  & $script -OutputPath $output
  $expected = "WINDOWS_CSC_THUMBPRINT=$($certificate.Thumbprint)"
  if ((Get-Content -LiteralPath $output -Raw).Trim() -ne $expected) {
    throw "The certificate thumbprint was not exported to the workflow environment"
  }
  Set-Content -LiteralPath $signedFile -Value "Write-Output 'synthetic signature test'"
  Set-AuthenticodeSignature -FilePath $signedFile -Certificate $certificate | Out-Null
  $signature = Get-AuthenticodeSignature -LiteralPath $signedFile
  $chain = [Security.Cryptography.X509Certificates.X509Chain]::new()
  $chain.ChainPolicy.RevocationMode = [Security.Cryptography.X509Certificates.X509RevocationMode]::NoCheck
  $chainBuilds = $chain.Build($certificate)
  $chainStatuses = @($chain.ChainStatus | ForEach-Object { $_.Status })
  if ($signature.Status -notin @("NotTrusted", "UnknownError") -or
      $signature.SignerCertificate.Thumbprint -ne $certificate.Thumbprint -or
      $chainBuilds -or
      "UntrustedRoot" -notin $chainStatuses) {
    throw "Expected the synthetic signature to fail only because its pinned root is untrusted; status=$($signature.Status), chain=$($chainStatuses -join ',')"
  }
} finally {
  if ($certificate) {
    Remove-Item -LiteralPath "Cert:\CurrentUser\My\$($certificate.Thumbprint)" -Force
  }
  Remove-Item Env:\WINDOWS_CSC_LINK -ErrorAction SilentlyContinue
  Remove-Item Env:\WINDOWS_CSC_KEY_PASSWORD -ErrorAction SilentlyContinue
  if (Test-Path -LiteralPath $root) {
    Remove-Item -LiteralPath $root -Recurse -Force
  }
}
