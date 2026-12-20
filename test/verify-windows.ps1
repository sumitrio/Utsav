# The release job checks real signatures. This fixture uses text files.
$ErrorActionPreference = "Stop"
$verify = Join-Path $PSScriptRoot '../scripts/verify-windows.ps1'
$fixture = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$native = 'resources\app.asar.unpacked\node_modules\@koromix\koffi-win32-x64\win32_x64\koffi.node'
$koffi = Join-Path $fixture $native
$speech = 'resources\whisper\whisper-server.exe'
$selfSignedCertificate = $null

function Get-AuthenticodeSignature([string]$LiteralPath) {
  $kind = Get-Content -LiteralPath $LiteralPath
  if ($kind -in @('SelfSigned', 'UnknownError')) {
    $signer = $global:VerifyWindowsTestCertificate
  } else {
    $signer = [pscustomobject]@{
      Subject = "CN=Sumit Bera"
      Issuer = "CN=Trusted CA"
      Name = "Sumit Bera"
      Thumbprint = if ($global:VerifyWindowsTestCertificate) {
        $global:VerifyWindowsTestCertificate.Thumbprint
      } else {
        '0123456789ABCDEF0123456789ABCDEF01234567'
      }
    }
    if ($kind -eq 'Vendor') {
      $signer.Subject = "CN=Microsoft Corporation"
      $signer.Issuer = "CN=Trusted CA"
      $signer.Name = "Microsoft Corporation"
    }
    $signer | Add-Member ScriptMethod GetNameInfo { $this.Name }
  }
  $timeStamper = if ($kind -ne 'Untimed') { $signer } else { $null }
  $status = if ($kind -eq 'Unsigned') {
    'NotSigned'
  } elseif ($kind -eq 'SelfSigned') {
    'NotTrusted'
  } elseif ($kind -eq 'UnknownError') {
    'UnknownError'
  } else {
    'Valid'
  }
  [pscustomobject]@{
    SignerCertificate = $signer
    TimeStamperCertificate = $timeStamper
    Status = $status
    StatusMessage = $kind
  }
}

function Expect-Failure(
  [string]$Pattern,
  [string]$Thumbprint = "",
  [string]$Target = $fixture
) {
  try {
    & $verify -Path $Target -PublisherThumbprint $Thumbprint
  } catch {
    if ($_.Exception.Message -notmatch $Pattern) { throw }
    return
  }
  throw "Verification unexpectedly passed for $Pattern"
}

try {
  $selfSignedCertificate = New-SelfSignedCertificate `
    -Subject 'CN=Sumit Bera' `
    -Type CodeSigningCert `
    -CertStoreLocation Cert:\CurrentUser\My
  $global:VerifyWindowsTestCertificate = $selfSignedCertificate
  [IO.Directory]::CreateDirectory((Split-Path $koffi)) | Out-Null
  [IO.Directory]::CreateDirectory((Join-Path $fixture (Split-Path $speech))) | Out-Null
  [IO.Directory]::CreateDirectory((Join-Path $fixture 'resources\llama')) | Out-Null
  foreach ($name in 'Utsav.exe', 'dxcompiler.dll', 'ffmpeg.dll', 'Utsav_wer.dll',
                     'vk_swiftshader.dll', 'vulkan-1.dll', $speech,
                     'resources\whisper\whisper-server-compat.exe',
                     'resources\llama\llama-server.exe', $native) {
    Set-Content -LiteralPath (Join-Path $fixture $name) -Value 'Valid'
  }
  Set-Content -LiteralPath (Join-Path $fixture 'd3dcompiler_47.dll') -Value 'Vendor'
  & $verify -Path $fixture
  & $verify -Path (Join-Path $fixture 'Utsav.exe')
  $nested = Join-Path $fixture 'resources\d3dcompiler_47.dll'
  Set-Content -LiteralPath $nested -Value 'Vendor'
  Expect-Failure 'd3dcompiler_47.*Microsoft Corporation'
  Remove-Item -LiteralPath $nested
  foreach ($kind in 'Unsigned', 'Untimed', 'Vendor') {
    Set-Content -LiteralPath $koffi -Value $kind
    if ($kind -eq 'Vendor') {
      Expect-Failure 'koffi.node.*Microsoft Corporation'
    } else {
      Expect-Failure 'Expected a timestamped signature.*koffi.node'
    }
  }
  Set-Content -LiteralPath $koffi -Value 'SelfSigned'
  & $verify -Path $fixture -PublisherThumbprint $selfSignedCertificate.Thumbprint
  Set-Content -LiteralPath $koffi -Value 'UnknownError'
  & $verify -Path $fixture -PublisherThumbprint $selfSignedCertificate.Thumbprint
  Expect-Failure 'Expected a timestamped signature.*koffi.node' `
    '0123456789ABCDEF0123456789ABCDEF01234567' $koffi
  Set-Content -LiteralPath $koffi -Value 'Valid'
  Remove-Item -LiteralPath (Join-Path $fixture $speech)
  Expect-Failure 'Missing Windows components.*whisper-server.exe'
  Set-Content -LiteralPath (Join-Path $fixture $speech) -Value 'Valid'
  Remove-Item -LiteralPath $koffi
  Expect-Failure 'Missing Windows components.*koffi.node'
  Expect-Failure 'Expected a timestamped signature.*Utsav.exe' `
    'FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF' (Join-Path $fixture 'Utsav.exe')
} finally {
  if (Test-Path -LiteralPath $fixture) { Remove-Item -LiteralPath $fixture -Recurse -Force }
  if ($selfSignedCertificate) {
    Remove-Item -LiteralPath "Cert:\CurrentUser\My\$($selfSignedCertificate.Thumbprint)" -Force
  }
  Remove-Variable -Name VerifyWindowsTestCertificate -Scope Global -ErrorAction SilentlyContinue
}
