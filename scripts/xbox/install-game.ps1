# Installs an RPG Maker XP / VX / VX Ace game on an Xbox in Developer Mode, for RetroArch with the mkxp-z core.
# Runs on Windows (Windows PowerShell 5.1 or PowerShell 7) and sends files over the network through Xbox Device
# Portal. It copies:
#   - the game folder                -> LocalState\<game folder name>\
#   - the RPG Maker RTP the game needs, if it isn't on the console yet (from this PC's RTP install, or -Rtp)
#                                    -> LocalState\system\mkxp-z\RTP\<RTP name>\
#   - mkxp-z_libretro.info (next to this script), so RetroArch shows the core's name -> LocalState\info\
#
# Easiest: drag the game folder onto install-game.bat. Or:
#   powershell -ExecutionPolicy Bypass -File install-game.ps1 [-Game <folder>] [-XboxIp <address>] [-Rtp <folder>]
#   powershell -ExecutionPolicy Bypass -File install-game.ps1 -Game <folder> -Update Scripts\Options.rb, Data\Map001.rxdata
# Without -Game a folder picker opens. The Xbox address is remembered in %APPDATA%\mkxp-z-xbox\settings.json.
# Device Portal asks for the username and password you set in Dev Home (Remote Access settings).
#
# A new install unpacks zip files on the console. Unpacking skips files that already exist there, so running the
# install again after an interruption finishes it without sending duplicates, but it cannot change files that are
# already on the console: send changed files with -Update, which replaces them one by one.
param(
    [string]$Game,
    [string]$XboxIp,
    [string]$Rtp,
    [string[]]$Update,
    [switch]$SkipRtp,
    [System.Management.Automation.PSCredential]$Credential,
    [switch]$NoPause
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Net.Http
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$RetroArchIdentity = '1e4cf179-f3c2-404f-b9f3-cb2070a5aad8_'   # RetroArch's package family prefix
$SkipNames = @('Game.AppImage', 'discord_game_sdk.so')        # files the core never uses (Linux launchers)
$here = Split-Path -Parent $MyInvocation.MyCommand.Path

function Stop-WithError([string]$msg) {
    Write-Host ''
    Write-Host "ERROR: $msg" -ForegroundColor Red
    if (-not $NoPause) { Read-Host 'Press Enter to close' | Out-Null }
    exit 1
}

# ---------------------------------------------------------------- inputs
if (-not $Game) {
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'Choose the game folder (the one with Game.ini in it)'
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { exit 1 }
    $Game = $dlg.SelectedPath
}
$Game = (Resolve-Path -LiteralPath $Game).Path.TrimEnd('\')
if (Test-Path -LiteralPath $Game -PathType Leaf) { $Game = Split-Path -Parent $Game }   # Game.ini dropped instead
$ini = Get-ChildItem -LiteralPath $Game -File | Where-Object { $_.Name -ieq 'Game.ini' } | Select-Object -First 1
if (-not $ini) { Stop-WithError "$Game has no Game.ini. Choose the folder that has Game.ini (and Game.exe) in it." }
$name = Split-Path -Leaf $Game

$settingsDir = Join-Path $env:APPDATA 'mkxp-z-xbox'
$settingsFile = Join-Path $settingsDir 'settings.json'
$settings = @{}
if (Test-Path $settingsFile) {
    (Get-Content $settingsFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $settings[$_.Name] = $_.Value }
}
if (-not $XboxIp) {
    $prompt = 'Xbox address, as shown in Dev Home under Remote Access (for example 192.168.1.50)'
    if ($settings.XboxIp) { $prompt += " [$($settings.XboxIp)]" }
    $XboxIp = Read-Host $prompt
    if (-not $XboxIp) { $XboxIp = $settings.XboxIp }
}
if (-not $XboxIp) { Stop-WithError 'No Xbox address given.' }
$XboxIp = $XboxIp -replace '^https?://', '' -replace '/.*$', ''
if ($XboxIp -notmatch ':\d+$') { $XboxIp += ':11443' }
New-Item -ItemType Directory -Force -Path $settingsDir | Out-Null
@{ XboxIp = ($XboxIp -replace ':11443$', '') } | ConvertTo-Json | Set-Content $settingsFile
if (-not $Credential) { $Credential = Get-Credential -Message 'Device Portal username and password (set in Dev Home, Remote Access)' }
if (-not $Credential) { exit 1 }

# ---------------------------------------------------------------- Device Portal
$base = "https://$XboxIp"
$handler = New-Object System.Net.Http.HttpClientHandler
$handler.CookieContainer = New-Object System.Net.CookieContainer
# Device Portal uses a self-signed HTTPS certificate.
$handler.ServerCertificateCustomValidationCallback = [System.Net.Http.HttpClientHandler]::DangerousAcceptAnyServerCertificateValidator
$http = New-Object System.Net.Http.HttpClient($handler)
$http.Timeout = [System.Threading.Timeout]::InfiniteTimeSpan
$pair = '{0}:{1}' -f $Credential.UserName, $Credential.GetNetworkCredential().Password
$http.DefaultRequestHeaders.Authorization = New-Object System.Net.Http.Headers.AuthenticationHeaderValue('Basic', [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($pair)))

function Invoke-Portal([string]$method, [string]$path, $content) {
    $req = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::new($method), "$base$path")
    $csrf = $handler.CookieContainer.GetCookies([Uri]$base)['CSRF-Token']
    if ($csrf) { $req.Headers.Add('X-CSRF-Token', $csrf.Value) }
    if ($content) { $req.Content = $content }
    try { $resp = $http.SendAsync($req).GetAwaiter().GetResult() }
    catch { Stop-WithError "Can't reach Device Portal at $base. Check the address, that the Xbox is on and in Dev Mode, and that Remote Access is enabled in Dev Home. ($($_.Exception.InnerException.Message))" }
    $body = $resp.Content.ReadAsStringAsync().GetAwaiter().GetResult()
    return [pscustomobject]@{ Code = [int]$resp.StatusCode; Body = $body }
}

$r = Invoke-Portal 'GET' '/api/app/packagemanager/packages' $null
if ($r.Code -eq 401) { Stop-WithError 'Device Portal refused the username or password.' }
if ($r.Code -ne 200) { Stop-WithError "Device Portal answered HTTP $($r.Code) when listing apps." }
$packages = ($r.Body | ConvertFrom-Json).InstalledPackages
$ra = @($packages | Where-Object { $_.PackageFullName.StartsWith($RetroArchIdentity) })
if (-not $ra) { $ra = @($packages | Where-Object { $_.Name -match 'RetroArch' }) }
if (-not $ra) { Stop-WithError 'RetroArch is not installed on this Xbox. Install it first (see the guide).' }
$pfn = $ra[0].PackageFullName
Write-Host "RetroArch package: $pfn"

function Get-ConsoleItems([string]$consoleDir) {   # names in LocalState\<consoleDir>, or $null if it doesn't exist
    $q = "/api/filesystem/apps/files?knownfolderid=LocalAppData&packagefullname=$([Uri]::EscapeDataString($pfn))&path=$([Uri]::EscapeDataString("\LocalState\$consoleDir"))"
    $r = Invoke-Portal 'GET' $q $null
    if ($r.Code -ne 200) { return $null }
    return @(($r.Body | ConvertFrom-Json).Items | ForEach-Object { $_.Name })
}

function Send-ToConsole([string]$file, [string]$consoleDir, [bool]$extract) {
    $size = (Get-Item -LiteralPath $file).Length
    Write-Host ('  sending {0} ({1:N1} MB)' -f (Split-Path -Leaf $file), ($size / 1MB))
    $stream = [System.IO.File]::OpenRead($file)
    try {
        $part = New-Object System.Net.Http.StreamContent($stream)
        $type = 'application/octet-stream'; if ($extract) { $type = 'application/zip' }
        $part.Headers.ContentType = New-Object System.Net.Http.Headers.MediaTypeHeaderValue($type)
        $form = New-Object System.Net.Http.MultipartFormDataContent
        $form.Add($part, 'file', (Split-Path -Leaf $file))
        $q = "/api/filesystem/apps/file?knownfolderid=LocalAppData&packagefullname=$([Uri]::EscapeDataString($pfn))&path=$([Uri]::EscapeDataString("\LocalState$consoleDir"))&extract=$($extract.ToString().ToLower())"
        $r = Invoke-Portal 'POST' $q $form
    } finally { $stream.Dispose() }
    if ($r.Code -ne 200) { Stop-WithError "Sending $(Split-Path -Leaf $file) failed: HTTP $($r.Code) $($r.Body)" }
}

$work = Join-Path $env:TEMP ('mkxp-z-xbox-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $work | Out-Null

# Zips $sources (pairs of local path and path inside the zip, using /) without compression, sends it to
# LocalState and unpacks it there.
function Send-Zip([string]$label, $entries) {
    $zip = Join-Path $work (($label -replace '[^\w.-]', '_') + '.zip')
    $fs = [System.IO.File]::Open($zip, [System.IO.FileMode]::Create)
    try {
        $archive = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create)
        foreach ($e in $entries) {
            if ($e.Dir) { [void]$archive.CreateEntry($e.Entry.TrimEnd('/') + '/'); continue }
            [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $e.Path, $e.Entry, [System.IO.Compression.CompressionLevel]::NoCompression)
        }
        $archive.Dispose()
    } finally { $fs.Dispose() }
    Send-ToConsole $zip '' $true
    Remove-Item -LiteralPath $zip
}

# Entries for every file (and empty folder) under $dir, named $prefix/<relative path>.
function Get-TreeEntries([string]$dir, [string]$prefix) {
    $root = (Get-Item -LiteralPath $dir).FullName.TrimEnd('\')
    foreach ($item in Get-ChildItem -LiteralPath $dir -Recurse -Force) {
        $rel = $prefix + '/' + $item.FullName.Substring($root.Length + 1).Replace('\', '/')
        if ($item.PSIsContainer) {
            if (-not (Get-ChildItem -LiteralPath $item.FullName -Force | Select-Object -First 1)) { [pscustomobject]@{ Dir = $true; Entry = $rel } }
        } else { [pscustomobject]@{ Dir = $false; Path = $item.FullName; Entry = $rel } }
    }
}

try {
    # ------------------------------------------------------------ update mode: replace single files
    if ($Update) {
        foreach ($rel in $Update) {
            $rel = $rel.TrimStart('.', '\', '/').Replace('/', '\')
            $file = Join-Path $Game $rel
            if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { Stop-WithError "Not a file in $name`: $rel" }
            $dir = Split-Path -Parent $rel
            $target = "\$name"; if ($dir) { $target += "\$dir" }
            if ($null -eq (Get-ConsoleItems $target.TrimStart('\'))) { Stop-WithError "LocalState$target is not on the console. Install the whole game first." }
            Send-ToConsole $file $target $false
        }
        Write-Host 'Done. Restart the game in RetroArch to use the changed files.' -ForegroundColor Green
        return
    }

    # ------------------------------------------------------------ core info file
    # Next to this script in a release; in the source tree it lives in retroarch\.
    $info = @((Join-Path $here 'mkxp-z_libretro.info'), (Join-Path $here '..\..\retroarch\mkxp-z_libretro.info')) |
        Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($info) {
        Write-Host 'Core info file:'
        $have = Get-ConsoleItems 'info'
        if ($null -ne $have) { Send-ToConsole $info '\info' $false }
        else { Send-Zip 'info' @([pscustomobject]@{ Dir = $false; Path = $info; Entry = 'info/mkxp-z_libretro.info' }) }
    }

    # ------------------------------------------------------------ RTP
    # Game.ini names the RTP: RTP1..RTP3 (XP, e.g. Standard), RTP (VX: RPGVX, VX Ace: RPGVXAce).
    $rtpNames = @(Get-Content -LiteralPath $ini.FullName | ForEach-Object {
        if ($_ -match '^\s*RTP[123]?\s*=\s*(.+?)\s*$') { $Matches[1] } } | Where-Object { $_ } | Select-Object -Unique)
    if ($rtpNames -and -not $SkipRtp) {
        $onConsole = Get-ConsoleItems 'system\mkxp-z\RTP'
        foreach ($rtpName in $rtpNames) {
            if ($onConsole -and ($onConsole | Where-Object { $_ -ieq $rtpName })) { Write-Host "RTP $rtpName is already on the console."; continue }
            $src = $null
            if ($Rtp) {
                if ((Split-Path -Leaf $Rtp) -ieq $rtpName) { $src = $Rtp }
                elseif (Test-Path -LiteralPath (Join-Path $Rtp $rtpName)) { $src = Join-Path $Rtp $rtpName }
            }
            if (-not $src) {
                $common = @(${env:CommonProgramFiles(x86)}, $env:CommonProgramFiles) | Where-Object { $_ }
                foreach ($c in $common) { foreach ($v in 'RGSS', 'RGSS2', 'RGSS3') {
                    $p = Join-Path $c "Enterbrain\$v\$rtpName"
                    if (-not $src -and (Test-Path -LiteralPath $p)) { $src = $p } } }
            }
            if (-not $src) {
                Write-Host "WARNING: the game needs the RPG Maker RTP '$rtpName', which isn't on this PC or the console." -ForegroundColor Yellow
                Write-Host '  Install the free RTP for the game''s RPG Maker version (XP: Standard, VX: RPGVX, VX Ace: RPGVXAce)' -ForegroundColor Yellow
                Write-Host '  on this PC and run this again, or pass its folder with -Rtp. Without it the game may lack' -ForegroundColor Yellow
                Write-Host '  graphics or sounds, or stop with an error.' -ForegroundColor Yellow
                continue
            }
            Write-Host "RTP $rtpName (from $src):"
            Send-Zip "rtp-$rtpName" @(Get-TreeEntries $src "system/mkxp-z/RTP/$rtpName")
        }
    }

    # ------------------------------------------------------------ game
    if ($null -ne (Get-ConsoleItems $name)) {
        Write-Host "LocalState\$name is already on the console: sending only what's missing there." -ForegroundColor Yellow
        Write-Host '  (Files already there are kept. To replace changed files, use -Update.)' -ForegroundColor Yellow
    }
    Write-Host "Game $name`:"
    $top = Get-ChildItem -LiteralPath $Game -Force | Where-Object { $SkipNames -notcontains $_.Name }
    $loose = @($top | Where-Object { -not $_.PSIsContainer } | ForEach-Object { [pscustomobject]@{ Dir = $false; Path = $_.FullName; Entry = "$name/$($_.Name)" } })
    if ($loose) { Send-Zip "$name-files" $loose }
    foreach ($d in ($top | Where-Object { $_.PSIsContainer })) {
        $entries = @(Get-TreeEntries $d.FullName "$name/$($d.Name)")
        if (-not $entries) { $entries = @([pscustomobject]@{ Dir = $true; Entry = "$name/$($d.Name)" }) }
        Send-Zip "$name-$($d.Name)" $entries
    }
    Write-Host ''
    Write-Host "Done. In RetroArch: Load Content -> the LocalState folder -> $name -> Game.ini" -ForegroundColor Green
} finally {
    Remove-Item -Recurse -Force -LiteralPath $work -ErrorAction SilentlyContinue
    $http.Dispose()
}
if (-not $NoPause) { Read-Host 'Press Enter to close' | Out-Null }
