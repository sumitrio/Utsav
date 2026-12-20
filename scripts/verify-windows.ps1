# Verify one installer or a complete extracted Windows x64 package.
param(
  [Parameter(Mandatory)][string]$Path,
  [string]$Publisher = "Sumit Bera",
  [string]$PublisherThumbprint = $env:WINDOWS_CSC_THUMBPRINT
)
$ErrorActionPreference = "Stop"
if ($PublisherThumbprint -and $PublisherThumbprint -notmatch '^[A-Fa-f0-9]{40}$') {
  throw "Invalid pinned Windows signing certificate thumbprint"
}

function Assert-Publisher([string]$File, [string]$Expected) {
  $sig = Get-AuthenticodeSignature -LiteralPath $File
  # Windows can report an OS catalog signature for the vendor DLL instead
  # of the Authenticode signature embedded in the distributed file.
  if ($Expected -eq "Microsoft Corporation" -and $sig.Status -eq "Valid" -and
      $sig.SignatureType -eq "Catalog") {
    Write-Host "Checking embedded signature beneath catalog $($sig.SignerCertificate.Subject)"
    $bin = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
    $tool = Get-ChildItem "$bin\10.*\x64\signtool.exe" -File |
      Sort-Object { [version]$_.Directory.Parent.Name } -Descending | Select-Object -First 1
    if (!$tool) { throw "Windows SDK SignTool is required to verify the embedded signature on $File" }
    # Without /a, SignTool checks embedded signatures. /tw warns on a
    # missing timestamp. Treat warnings (exit code 2) as failures.
    & $tool.FullName verify /pa /all /tw /v $File
    if ($LASTEXITCODE -ne 0) { throw "Embedded signature or timestamp verification failed on $File" }
    $cert = [Security.Cryptography.X509Certificates.X509Certificate]::CreateFromSignedFile($File)
    $signer = [Security.Cryptography.X509Certificates.X509Certificate2]::new($cert)
    if ($signer.GetNameInfo("SimpleName", $false) -ne $Expected) {
      throw "Expected an embedded signature from $Expected on $File"
    }
    return
  }
  $signer = $sig.SignerCertificate
  $nameMatches = $signer -and $signer.GetNameInfo("SimpleName", $false) -eq $Expected
  $thumbprintMatches = $PublisherThumbprint -and
    $signer -and $signer.Thumbprint -eq $PublisherThumbprint
  $thumbprintRequired = $Expected -eq "Sumit Bera" -and $PublisherThumbprint
  $untrustedRootOnly = $false
  if ($signer -and $signer.Subject -eq $signer.Issuer) {
    $chain = [Security.Cryptography.X509Certificates.X509Chain]::new()
    try {
      $chain.ChainPolicy.RevocationMode = [Security.Cryptography.X509Certificates.X509RevocationMode]::NoCheck
      $chainBuilds = $chain.Build($signer)
      $chainStatuses = @(
        $chain.ChainStatus |
          ForEach-Object { $_.Status } |
          Where-Object {
            $_ -ne [Security.Cryptography.X509Certificates.X509ChainStatusFlags]::NoError
          }
      )
      $untrustedRootOnly = !$chainBuilds -and
        $chainStatuses.Count -eq 1 -and
        $chainStatuses[0] -eq [Security.Cryptography.X509Certificates.X509ChainStatusFlags]::UntrustedRoot
    } finally {
      $chain.Dispose()
    }
  }
  $validSelfSigned = $sig.Status -in @("NotTrusted", "UnknownError") -and
    $Expected -eq "Sumit Bera" -and
    $thumbprintMatches -and
    $untrustedRootOnly
  if (($sig.Status -ne "Valid" -and !$validSelfSigned) -or
      !$sig.TimeStamperCertificate -or !$nameMatches -or
      ($thumbprintRequired -and !$thumbprintMatches)) {
    throw "Expected a timestamped signature from $Expected on $File. $($sig.StatusMessage) Type=$($sig.SignatureType) signer=$($sig.SignerCertificate.Subject) timestamp=$($sig.TimeStamperCertificate.Subject)"
  }
  Write-Host "Verified $File from $($signer.Subject) and timestamp from $($sig.TimeStamperCertificate.Subject)"
}

$item = Get-Item -LiteralPath $Path -Force
if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
  throw "Unexpected link at $Path"
}
if (!$item.PSIsContainer) {
  Assert-Publisher $item.FullName $Publisher
  return
}

$root = $item.FullName
$required = @{}
foreach ($name in @(
  'Utsav.exe',
  'dxcompiler.dll',
  'd3dcompiler_47.dll',
  'ffmpeg.dll',
  'Utsav_wer.dll',
  'vk_swiftshader.dll',
  'vulkan-1.dll',
  'resources\whisper\whisper-server.exe',
  'resources\whisper\whisper-server-compat.exe',
  'resources\llama\llama-server.exe',
  'resources\app.asar.unpacked\node_modules\@koromix\koffi-win32-x64\win32_x64\koffi.node'
)) {
  $required[(Join-Path $root $name)] = $true
}

# Only the top-level copy of this DLL ships signed by Microsoft.
$compiler = Join-Path $root 'd3dcompiler_47.dll'
foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -Force) {
  if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) {
    throw "Unexpected link at $($file.FullName)"
  }
  if ($file.PSIsContainer -or $file.Extension -notin '.exe', '.dll', '.node') { continue }
  if ($file.FullName -eq $compiler) {
    Assert-Publisher $file.FullName "Microsoft Corporation"
  } else {
    Assert-Publisher $file.FullName $Publisher
  }
  $required.Remove($file.FullName)
}
if ($required.Count) { throw "Missing Windows components $($required.Keys -join ', ')" }
