# Stage 3: add the mkxp-z core to the RetroArch UWP package for Xbox Dev Mode.
# RetroArch UWP loads cores only from <install dir>\cores, so the core must be inside the package.
# Run on Windows with the Windows SDK installed (for makeappx.exe and signtool.exe):
#   powershell -ExecutionPolicy Bypass -File repack-retroarch.ps1 -Appx <RetroArch .appx> -Core <mkxp-z_libretro.dll> -Out <folder>
# Output: <Out>\RetroArch-mkxp-z_x64.appx, signed with a self-signed "CN=libretro" certificate
# (the publisher in RetroArch's manifest), plus the .cer. Install it through Xbox Device Portal.
# The 4th part of the package version goes up on every repack (hours since 2026-01-01, or one
# more than the last repack's, kept in <Out>\last-revision.txt), so each repack installs as an
# update over the last one and keeps LocalState (uploaded games, saves).
# Before the first install, uninstall any other RetroArch build: same identity, different signature.
param(
    [Parameter(Mandatory = $true)][string]$Appx,
    [Parameter(Mandatory = $true)][string]$Core,
    [Parameter(Mandatory = $true)][string]$Out
)
$ErrorActionPreference = 'Stop'

$kits = 'C:\Program Files (x86)\Windows Kits\10\bin'
$bin = Get-ChildItem $kits -Directory -Filter '10.*' -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending |
    ForEach-Object { Join-Path $_.FullName 'x64' } |
    Where-Object { Test-Path (Join-Path $_ 'makeappx.exe') } |
    Select-Object -First 1
if (-not $bin) { throw "makeappx.exe not found under $kits. Install the Windows SDK." }
$makeappx = Join-Path $bin 'makeappx.exe'
$signtool = Join-Path $bin 'signtool.exe'
Write-Host "SDK tools: $bin"

New-Item -ItemType Directory -Force -Path $Out | Out-Null
$work = Join-Path $env:TEMP 'retroarch-repack'
if (Test-Path $work) { Remove-Item -Recurse -Force $work }

& $makeappx unpack /p $Appx /d $work /nv /o
if ($LASTEXITCODE -ne 0) { throw "makeappx unpack failed ($LASTEXITCODE)" }
foreach ($f in 'AppxSignature.p7x', 'AppxBlockMap.xml', 'AppxMetadata') {
    $p = Join-Path $work $f
    if (Test-Path $p) { Remove-Item -Recurse -Force $p }
}

# Bump the revision so this installs as an update (keeps LocalState).
$manifest = Join-Path $work 'AppxManifest.xml'
$xml = [System.IO.File]::ReadAllText($manifest)
$revFile = Join-Path $Out 'last-revision.txt'
$rev = [int](((Get-Date) - [datetime]'2026-01-01').TotalHours)
if (Test-Path $revFile) {
    $last = [int](Get-Content $revFile -Raw).Trim()
    if ($rev -le $last) { $rev = $last + 1 }
}
if ($rev -gt 65535) { throw "Package revision $rev is over 65535; bump the 3rd version part instead." }
$identity = [regex]'(<Identity\b[^>]*\bVersion=")(\d+)\.(\d+)\.(\d+)\.\d+(")'
if (-not $identity.IsMatch($xml)) { throw 'Identity Version not found in AppxManifest.xml' }
$xml = $identity.Replace($xml, { param($m) "$($m.Groups[1].Value)$($m.Groups[2].Value).$($m.Groups[3].Value).$($m.Groups[4].Value).$rev$($m.Groups[5].Value)" }, 1)
[System.IO.File]::WriteAllText($manifest, $xml)
Write-Host "Package version revision: $rev"

$cores = Join-Path $work 'cores'
New-Item -ItemType Directory -Force -Path $cores | Out-Null
Copy-Item $Core (Join-Path $cores 'mkxp-z_libretro.dll') -Force

$pkg = Join-Path $Out 'RetroArch-mkxp-z_x64.appx'
& $makeappx pack /d $work /p $pkg /nv /o
if ($LASTEXITCODE -ne 0) { throw "makeappx pack failed ($LASTEXITCODE)" }

# Self-signed code-signing certificate whose subject matches the manifest's Publisher.
$publisher = 'CN=libretro'
$cert = Get-ChildItem Cert:\CurrentUser\My | Where-Object { $_.Subject -eq $publisher -and $_.HasPrivateKey } | Select-Object -First 1
if (-not $cert) {
    $cert = New-SelfSignedCertificate -Type Custom -Subject $publisher -KeyUsage DigitalSignature `
        -FriendlyName 'RetroArch mkxp-z repack' -CertStoreLocation Cert:\CurrentUser\My `
        -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3', '2.5.29.19={text}')
}
& $signtool sign /fd SHA256 /sha1 $cert.Thumbprint $pkg
if ($LASTEXITCODE -ne 0) { throw "signtool sign failed ($LASTEXITCODE)" }
Export-Certificate -Cert $cert -FilePath (Join-Path $Out 'RetroArch-mkxp-z_x64.cer') | Out-Null

Set-Content -Path $revFile -Value $rev
Remove-Item -Recurse -Force $work
Write-Host "Done: $pkg (version revision $rev)"
