<#
  Miles Installer and Updater  -  We Are One Voice launcher kit
  Plain readable source. Compiled to "Miles Installer and Updater.exe" by ..\build-kit.ps1 (ps2exe).
  Contract: waov-comm skill, i-install\install.txt. Codes: i-install\codes.txt.

  Modes
    (no switch)   install: loading screen, version check, 4 folders, zip copy, kit install, tool check, then the menu
    -Menu         open the menu only (what the Start menu and desktop shortcuts run)
    -Uninstall    remove %LOCALAPPDATA%\WAOV, shortcuts and the Apps list entry (never Documents\WAOV assets)
  Test switches (never needed by a buyer)
    -Simulate "Blender,UnityHub"   treat those tools as missing      -DocsRoot / -AppRoot   redirect folders
    -NoSystem     skip shortcuts and the Apps list entry               -SnapDir   save window PNGs, then close
    -LatestUrl    use another latest.json (file:// for tests)          -NoUpdateCheck   skip the GitHub check
    -VccSettings  use another VCC settings.json (slider 3 tests)        -NoLaunch  slider 3 never starts Unity
    -DryRun       GO runs a 2 second stand-in instead of winget/Hub/pip  -AutoGo  press GO by itself (snapshot runs)
    -TestLink     paste this Google Drive link and press RUN by itself (snapshot runs)
  2.0: ONE screen with four clickable dots (1 CHECKS, 2 DOWNLOADS, 3 MAP ITEM, 4 VRCHAT). GO installs every missing tool
  with one install bar; RUN downloads a pasted Drive link with launcher\drive-fetch.py; VRChat sign-in is always the buyer's own.
  Slider 3 MAP ITEM TO AVATAR lives in launcher\map-avatar.ps1 (dot-sourced below), install.txt section 5b.
  Update rule (every open, install or -Menu): read latest.json from the waov-installer GitHub release. Newer and signed
  with Chad's key -> download, verify, and hand over to that newer kit. Offline -> run this kit (WAOV-W30).
#>
param(
  [switch]$Menu,
  [switch]$Uninstall,
  [string]$Simulate = "",
  [string]$DocsRoot = "",
  [string]$AppRoot = "",
  [switch]$NoSystem,
  [string]$SnapDir = "",
  [string]$LatestUrl = "https://github.com/cdowns78999/waov-installer/releases/latest/download/latest.json",
  [switch]$NoUpdateCheck,
  [string]$ZipRootOverride = "",
  [string]$VccSettings = "",
  [switch]$NoLaunch,
  [string]$PairApiOverride = "",
  [switch]$NoBrowser,
  [switch]$DryRun,
  [switch]$AutoGo,
  [string]$TestLink = ""
)

$ErrorActionPreference = 'Stop'
$KitVersion = '3.44'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms

# ---------- paths ----------
if ($PSCommandPath) { $Here = Split-Path -Parent $PSCommandPath }
else { $Here = Split-Path -Parent ([System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) }
if (Test-Path (Join-Path $Here 'launcher\base.png')) { $Launcher = Join-Path $Here 'launcher' } else { $Launcher = $Here }
# the zip root holds the .exe and {NAME}-asset.zip; launcher\ sits inside it (the .ps1 may run from launcher\ itself)
$ZipRoot = Split-Path -Parent $Launcher
if ($Launcher -eq $Here -and -not (Get-ChildItem -Path $ZipRoot -Filter '*-asset.zip' -ErrorAction SilentlyContinue)) { $ZipRoot = $Here }
if ($ZipRootOverride) { $ZipRoot = $ZipRootOverride }   # set when an older kit hands over to a newer one

if (-not $AppRoot) { $AppRoot = Join-Path $env:LOCALAPPDATA 'WAOV' }
if (-not $DocsRoot) { $DocsRoot = [Environment]::GetFolderPath('MyDocuments') }
$AssetsRoot = Join-Path $DocsRoot 'WAOV assets'
$PairFile = Join-Path $AppRoot 'pair.json'
$PairApi = $(if ($PairApiOverride) { $PairApiOverride } else { 'https://waov.art/.netlify/functions/widget-pair' })
$Sub = [ordered]@{ AVI = 'WAOV avatars'; ITE = 'WAOV items'; WOR = 'WAOV worlds' }
$NamePattern = '^(AVI|ITE|WOR)-0[12][123]00-\d{8}-\d{4}'
$Simulated = @($Simulate -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$script:Muted = $false

# ---------- log ----------
$LogDir = Join-Path $AppRoot 'logs'
# puts text on the clipboard. clip.exe is the fast, reliable way here (the WPF clipboard can sit blocked for many seconds when another
# program holds it), so it goes first for plain codes; the WPF clipboard and Set-Clipboard are the fallbacks. No trailing newline.
function Copy-Text([string]$Text) {
  if ($Text -match '^[A-Za-z0-9\-]{1,40}$') {
    try { $cl = '<nul set /p="' + $Text + '"|clip.exe'; cmd.exe /c $cl 2>$null | Out-Null; if ($LASTEXITCODE -eq 0) { return $true } } catch { }
  }
  try { [System.Windows.Clipboard]::SetDataObject($Text, $true); return $true } catch { }
  try { Set-Clipboard -Value $Text; return $true } catch { }
  return $false
}
function Write-Log([string]$Code, [string]$Text) {
  try {
    if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
    Add-Content -Path (Join-Path $LogDir 'install.log') -Value ("{0}  {1}  {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Code, $Text)
  } catch { }
}

# ---------- sound ----------
$script:Music = $null; $script:Beep = $null
try {
  $script:Music = New-Object System.Media.SoundPlayer (Join-Path $Launcher 'chiptune.wav')
  $script:Beep = New-Object System.Media.SoundPlayer (Join-Path $Launcher 'beep.wav')
  $script:Beep.Load()
} catch { Write-Log 'WAOV-W01' 'sound device or files missing, running muted'; $script:Muted = $true }
function Play-Beep { if (-not $script:Muted -and $script:Beep) { try { $script:Beep.Play() } catch { } } }

# ---------- tools ----------
$Tools = @(
  @{ Key = 'CreatorCompanion'; Label = 'VRChat Creator Companion'; Winget = 'VRChat.CreatorCompanion'; Page = 'https://vrchat.com/download/vcc'; Ok = 'WAOV-I10'; Bad = 'WAOV-E10' },
  @{ Key = 'UnityHub'; Label = 'Unity Hub'; Winget = 'Unity.UnityHub'; Page = 'https://unity.com/download'; Ok = 'WAOV-I11'; Bad = 'WAOV-E11' },
  @{ Key = 'Unity'; Label = 'Unity 2022.3.22f1'; Winget = ''; Page = 'https://unity.com/releases/editor/archive'; Ok = 'WAOV-I12'; Bad = 'WAOV-E12' },
  @{ Key = 'Blender'; Label = 'Blender'; Winget = 'BlenderFoundation.Blender'; Page = 'https://www.blender.org/download/'; Ok = 'WAOV-I13'; Bad = 'WAOV-E13' },
  @{ Key = 'Python'; Label = 'Python 3.12 + gdown'; Winget = 'Python.Python.3.12'; Page = 'https://www.python.org/downloads/'; Ok = 'WAOV-I15'; Bad = 'WAOV-E15' }
)
# 2.0: installs.json ships INSIDE the signed kit and may only pick from this allow-list of winget ids (WAOV-E16 when refused)
$AllowedIds = @('VRChat.CreatorCompanion', 'Unity.UnityHub', 'BlenderFoundation.Blender', 'Python.Python.3.12', 'Microsoft.DotNet.SDK.8')   # 3.30: .NET 8 is only the helper for vpm (SDK project GET)
$mf = Join-Path $Launcher 'installs.json'
if (Test-Path $mf) {
  try {
    $mj = Get-Content $mf -Raw | ConvertFrom-Json
    foreach ($t in $Tools) {
      $e = @($mj.tools) | Where-Object { $_.key -eq $t.Key } | Select-Object -First 1
      if ($e -and $e.winget) { if ($AllowedIds -contains [string]$e.winget) { $t.Winget = [string]$e.winget } else { Write-Log 'WAOV-E16' "installs.json id refused: $($e.winget)" } }
    }
  } catch { Write-Log 'WAOV-E16' "installs.json unreadable: $($_.Exception.Message)" }
}
# 2.0: the base Google Drive link lives in launcher\drive.json (DriveLink). Empty = the DOWNLOAD AVATARS button opens the store page.
$DriveLink = ''
$df = Join-Path $Launcher 'drive.json'
$AvatarsLink = ''   # 2026-11-30: public WAOV Avatars folder, one sub folder per avatar (SEE AVATARS)
if (Test-Path $df) { try { $dj = Get-Content $df -Raw | ConvertFrom-Json; $DriveLink = [string]$dj.DriveLink; $AvatarsLink = [string]$dj.AvatarsLink } catch { } }
$script:DrySet = @{}
$UnityVersion = '2022.3.22f1'
$UnityChangeset = '887be4894c44'   # Unity 2022.3.22f1 changeset, used by the Hub headless install

# slider 3 helpers (map an item to an avatar); a kit without the file simply has no slider 3
$script:HasMap = $false
$mapSrc = Join-Path $Launcher 'map-avatar.ps1'
if (Test-Path $mapSrc) { try { . $mapSrc; $script:HasMap = $true } catch { Write-Log 'WAOV-E66' "map-avatar.ps1 failed to load: $($_.Exception.Message)" } }
foreach ($extra in 'map-verify.ps1', 'map-unity-check.ps1') {   # 2026-11-14: three picks + fast and Unity checks
  $xs = Join-Path $Launcher $extra
  if ($script:HasMap -and (Test-Path $xs)) { try { . $xs } catch { Write-Log 'WAOV-E66' "$extra failed to load: $($_.Exception.Message)"; $script:HasMap = $false } }
}

function Get-UninstallNames {
  $keys = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
          'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
          'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
  $names = foreach ($k in $keys) { Get-ItemProperty $k -ErrorAction SilentlyContinue | ForEach-Object { $_.DisplayName } }
  @($names | Where-Object { $_ })
}
function Get-HubExe {
  foreach ($p in @("$env:ProgramFiles\Unity Hub\Unity Hub.exe", "$env:LOCALAPPDATA\Programs\Unity Hub\Unity Hub.exe")) { if (Test-Path $p) { return $p } }
  return $null
}
function Get-PythonExe {
  $c = @()
  $c += @(Get-ChildItem "$env:LOCALAPPDATA\Programs\Python" -Filter python.exe -Recurse -Depth 1 -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | ForEach-Object { $_.FullName })
  $c += @(Get-ChildItem "$env:ProgramFiles\Python3*" -Filter python.exe -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
  $cmd = Get-Command python -ErrorAction SilentlyContinue
  if ($cmd -and $cmd.Source -notmatch 'WindowsApps') { $c += $cmd.Source }
  foreach ($p in $c) { if ($p -and (Test-Path $p)) { return $p } }
  return $null
}
function Test-PyLibs([string]$py) {
  try { $p = Start-Process -FilePath $py -ArgumentList @('-c', '"import gdown, PIL"') -PassThru -Wait -WindowStyle Hidden; return ($p.ExitCode -eq 0) } catch { return $false }
}
function Test-Tool([string]$Key) {
  if ($script:DrySet[$Key]) { return $true }
  if ($Simulated -contains $Key) { return $false }
  $names = Get-UninstallNames
  switch ($Key) {
    'CreatorCompanion' { return [bool](($names -like '*Creator Companion*') -or (Test-Path "$env:LOCALAPPDATA\Programs\VRChat Creator Companion")) }
    'UnityHub'         { return [bool]((Get-HubExe) -or ($names -like 'Unity Hub*')) }
    'Unity' {
      $roots = @("$env:ProgramFiles\Unity\Hub\Editor")
      $sec = Join-Path $env:APPDATA 'UnityHub\secondaryInstallPath.json'
      if (Test-Path $sec) { try { $p = (Get-Content $sec -Raw | ConvertFrom-Json); if ($p) { $roots += [string]$p } } catch { } }
      foreach ($r in $roots) { if ($r -and (Test-Path (Join-Path $r "$UnityVersion\Editor\Unity.exe"))) { return $true } }
      return $false
    }
    'Blender' { return [bool](($names -like 'Blender*') -or (Get-ChildItem "$env:ProgramFiles\Blender Foundation" -Filter blender.exe -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1)) }
    'Python' { $py = Get-PythonExe; if (-not $py) { return $false }; return (Test-PyLibs $py) }
  }
  return $false
}

# ---------- the two setup checks beyond the tools (one definition, used by the loading screen and the CHECKS page) ----------
function Test-SdkProject { return [bool]($script:HasMap -and @(Get-AvatarChoices | Where-Object { $_.from -eq 'VCC' }).Count) }
# paired = a saved pairing file; -Verify also asks waov.art once (5 s) and drops a file the server no longer knows
function Test-Paired([switch]$Verify) {
  if (-not (Test-Path $PairFile)) { return $false }
  if ($Verify) {
    try {
      $pj = Get-Content $PairFile -Raw | ConvertFrom-Json
      $pg = Invoke-RestMethod -Method Post -Uri $PairApi -ContentType 'application/json' -Body (@{ op = 'widget.ping'; token = $pj.token } | ConvertTo-Json) -TimeoutSec 5
      if (-not $pg.paired) { Remove-Item $PairFile -Force; return $false }
    } catch { }   # offline: trust the saved file
  }
  return $true
}

# ---------- install steps ----------
function Get-AssetName {
  $z = Get-ChildItem -Path $ZipRoot -Filter '*-asset.zip' -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $NamePattern } | Select-Object -First 1
  if ($z) { return @{ Name = ($z.Name -replace '-asset\.zip$', ''); AssetZip = $z.FullName } }
  return $null
}
function Step-Version {
  $vf = Join-Path $AppRoot 'version.json'
  $installed = $null
  if (Test-Path $vf) { try { $installed = [version]((Get-Content $vf -Raw | ConvertFrom-Json).kit) } catch { } }
  $mine = [version]$KitVersion
  if (-not $installed) { $script:KitAction = 'install'; return 'no kit installed yet: full install' }
  if ($mine -gt $installed) { $script:KitAction = 'update'; return "newer kit $mine replaces $installed" }
  if ($mine -eq $installed) { $script:KitAction = 'skip'; Write-Log 'WAOV-I05' "kit $mine already installed, kit install skipped"; return "kit $mine already installed" }
  $script:KitAction = 'keep'; Write-Log 'WAOV-I06' "zip kit $mine is older than installed $installed, kept $installed"; return "kept the newer kit $installed"
}
function Step-Folders {
  $made = 0
  $all = @($AssetsRoot) + @($Sub.Values | ForEach-Object { Join-Path $AssetsRoot $_ })
  foreach ($f in $all) {
    if (Test-Path $f) { Write-Log 'WAOV-I07' "found $f" }
    else {
      try { New-Item -ItemType Directory -Path $f -Force | Out-Null; $made++; Write-Log 'WAOV-I07' "made $f" }
      catch { Write-Log 'WAOV-E02' "could not make $f : $($_.Exception.Message)"; throw }
    }
  }
  return "WAOV assets folders ready ($made made, $(4 - $made) found)"
}
function Step-ZipCopy {
  $a = Get-AssetName
  if (-not $a) { Write-Log 'WAOV-W02' 'no named asset zip next to the installer, nothing copied'; return 'no WAOV asset zip found next to the installer' }
  $prefix = $a.Name.Substring(0, 3)
  $dest = Join-Path $AssetsRoot $Sub[$prefix]
  $outer = @((Join-Path (Split-Path -Parent $ZipRoot) "$($a.Name).zip"), (Join-Path $ZipRoot "$($a.Name).zip"), (Join-Path ([Environment]::GetFolderPath('UserProfile')) "Downloads\$($a.Name).zip")) |
           Where-Object { Test-Path $_ } | Select-Object -First 1
  if ($outer) { $src = $outer } else { $src = $a.AssetZip }
  $target = Join-Path $dest (Split-Path -Leaf $src)
  if ((Test-Path $target) -and ((Get-Item $target).Length -eq (Get-Item $src).Length)) {
    Write-Log 'WAOV-I08' "already there: $target"; return "$(Split-Path -Leaf $src) already in $($Sub[$prefix])"
  }
  Copy-Item -Path $src -Destination $target -Force
  Write-Log 'WAOV-I08' "copied $src -> $target"
  return "copied $(Split-Path -Leaf $src) into $($Sub[$prefix])"
}
function New-Shortcut([string]$Path, [string]$LinkArgs) {   # 3.1: $Args is a PowerShell automatic variable, it always arrived empty
  $ws = New-Object -ComObject WScript.Shell
  $s = $ws.CreateShortcut($Path)
  $s.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
  $s.Arguments = $LinkArgs
  $s.IconLocation = (Join-Path $AppRoot 'widget\current\waov.ico') + ',0'
  $s.WorkingDirectory = Join-Path $AppRoot 'widget\current'
  $s.Save()
}
function Step-Kit {
  if ($script:KitAction -in @('skip', 'keep')) { return 'kit install not needed' }
  $cur = Join-Path $AppRoot 'widget\current'; $prev = Join-Path $AppRoot 'widget\previous'
  New-Item -ItemType Directory -Path (Join-Path $AppRoot 'widget') -Force | Out-Null
  if (Test-Path $cur) {
    if (Test-Path $prev) { Remove-Item $prev -Recurse -Force }
    Move-Item $cur $prev
  }
  try {
    Copy-Item -Path $Launcher -Destination $cur -Recurse -Force
    if (-not (Test-Path (Join-Path $cur 'Miles Installer and Updater.ps1'))) { throw 'self-test: launcher script missing after copy' }
    @{ kit = $KitVersion; installed = (Get-Date -Format 'yyyy-MM-dd HH:mm') } | ConvertTo-Json | Set-Content (Join-Path $AppRoot 'version.json')
  } catch {
    Write-Log 'WAOV-E50' "kit install failed, rolled back: $($_.Exception.Message)"
    if (Test-Path $cur) { Remove-Item $cur -Recurse -Force }
    if (Test-Path $prev) { Move-Item $prev $cur }
    return 'kit install failed, rolled back to the previous kit'
  }
  if ($script:KitAction -eq 'update') { Write-Log 'WAOV-I04' "kit $KitVersion installed, old kit moved to previous" } else { Write-Log 'WAOV-I02' "kit $KitVersion copied" }
  if (-not $NoSystem) {
    $menuArgs = '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + (Join-Path $cur 'Miles Installer and Updater.ps1') + '" -Menu'
    New-Shortcut (Join-Path ([Environment]::GetFolderPath('Programs')) 'We Are One Voice.lnk') $menuArgs
    New-Shortcut (Join-Path ([Environment]::GetFolderPath('Desktop')) 'We Are One Voice.lnk') $menuArgs
    $uk = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\WAOV'
    New-Item -Path $uk -Force | Out-Null
    $un = 'powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + (Join-Path $cur 'Miles Installer and Updater.ps1') + '" -Uninstall'
    Set-ItemProperty $uk -Name DisplayName -Value 'We Are One Voice'
    Set-ItemProperty $uk -Name DisplayVersion -Value $KitVersion
    Set-ItemProperty $uk -Name Publisher -Value 'Miles'
    Set-ItemProperty $uk -Name DisplayIcon -Value (Join-Path $cur 'waov.ico')
    Set-ItemProperty $uk -Name UninstallString -Value $un
    Set-ItemProperty $uk -Name NoModify -Value 1 -Type DWord
    Write-Log 'WAOV-I03' 'shortcuts and uninstall entry made'
  }
  return "kit $KitVersion installed"
}
$script:ToolState = @{}
function Step-Check([switch]$Verify) {
  $todo = @()
  foreach ($t in $Tools) {
    $ok = Test-Tool $t.Key
    $script:ToolState[$t.Key] = $ok
    if ($ok) { Write-Log $t.Ok "$($t.Label) found" } else { Write-Log $t.Bad "$($t.Label) not found"; $todo += $t.Label }
  }
  $sdk = Test-SdkProject
  if ($sdk) { Write-Log 'WAOV-I17' 'VRChat Avatar SDK project found' } else { Write-Log 'WAOV-E17' 'no avatar project with the VRChat SDK yet'; $todo += 'VRChat Avatar SDK' }
  $paired = Test-Paired -Verify:$Verify
  if ($paired) { Write-Log 'WAOV-I18' 'this PC is paired with waov.art' } else { Write-Log 'WAOV-E18' 'this PC is not paired yet'; $todo += 'Paired' }
  $total = $Tools.Count + 2
  $n = $total - $todo.Count
  if ($todo.Count) { return "checks: $n of $total ready. To do: $($todo -join ', ')" }
  return "checks: all $total ready"
}

# ---------- uninstall ----------
if ($Uninstall) {
  foreach ($l in @((Join-Path ([Environment]::GetFolderPath('Programs')) 'We Are One Voice.lnk'), (Join-Path ([Environment]::GetFolderPath('Desktop')) 'We Are One Voice.lnk'))) {
    if (Test-Path $l) { Remove-Item $l -Force }
  }
  Remove-Item 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\WAOV' -Recurse -Force -ErrorAction SilentlyContinue
  Add-Content -Path (Join-Path $env:TEMP 'waov-uninstall.log') -Value ("{0}  uninstalled, Documents\WAOV assets kept" -f (Get-Date))
  # the running script lives inside AppRoot, so remove it after this process exits
  Start-Process -WindowStyle Hidden cmd.exe -ArgumentList "/c timeout /t 2 >nul & rmdir /s /q `"$AppRoot`""
  [System.Windows.MessageBox]::Show('We Are One Voice was removed. Your Documents\WAOV assets folder was kept.', 'We Are One Voice') | Out-Null
  return
}

# ---------- update check (every open: install and -Menu) ----------
$script:UpdateNote = ''
function Get-Remote([string]$Url, [string]$OutFile) {
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $req = [System.Net.WebRequest]::Create($Url); $req.Timeout = 8000
  if ($req -is [System.Net.HttpWebRequest]) { $req.UserAgent = 'WAOV-Installer'; $req.AllowAutoRedirect = $true }
  $resp = $req.GetResponse(); $s = $resp.GetResponseStream()
  try {
    if ($OutFile) { $fs = [IO.File]::Create($OutFile); $s.CopyTo($fs); $fs.Close(); return $OutFile }
    return (New-Object IO.StreamReader($s)).ReadToEnd()
  } finally { $s.Close(); $resp.Close() }
}
function Invoke-UpdateCheck {
  if ($NoUpdateCheck) { return }
  try { $j = (Get-Remote $LatestUrl $null) | ConvertFrom-Json }
  catch { Write-Log 'WAOV-W30' "update check offline, running kit $KitVersion"; $script:UpdateNote = 'offline'; return }
  if ([version]$j.version -le [version]$KitVersion) { Write-Log 'WAOV-I30' "update check: kit $KitVersion is the latest"; return }
  Add-Type -AssemblyName PresentationFramework
  $ask = [System.Windows.MessageBox]::Show(
    "A new version of We Are One Voice is out!`n`nYou have v$KitVersion. New: v$($j.version)`n`nPlease download the new version now?",
    'We Are One Voice · new version', 'YesNo', 'Information')
  if ($ask -ne 'Yes') { Write-Log 'WAOV-I32' "user skipped update $($j.version)"; $script:UpdateNote = "v$($j.version) available"; return }
  Write-Log 'WAOV-I31' "newer kit $($j.version) found, downloading"
  try {
    $tmp = Join-Path $env:TEMP ('waov-kit-' + $j.version)
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
    New-Item -ItemType Directory -Path $tmp | Out-Null
    $zip = Join-Path $tmp $j.file
    $url = $j.url
    if (-not $url) { $url = ($LatestUrl -replace '[^/]+$', '') + $j.file }
    [void](Get-Remote $url $zip)
    $hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
    if ($hash -ne ([string]$j.sha256).ToLower()) { throw 'hash does not match latest.json' }
    $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
    $rsa.FromXmlString((Get-Content (Join-Path $Launcher 'waov-update.pub.xml') -Raw))
    if (-not $rsa.VerifyData([IO.File]::ReadAllBytes($zip), 'SHA256', [Convert]::FromBase64String($j.sig))) { throw 'signature is not from Chad''s key' }
    Expand-Archive -Path $zip -DestinationPath (Join-Path $tmp 'kit') -Force
  } catch {
    Write-Log 'WAOV-E51' "update $($j.version) refused: $($_.Exception.Message)"
    $script:UpdateNote = "v$($j.version) available"
    return
  }
  # hand over to the newer kit; it installs itself (newer than installed -> I04) and opens the menu
  $a = @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $tmp 'kit\Miles Installer and Updater.ps1') + '"'),
         '-NoUpdateCheck', '-ZipRootOverride', ('"' + $ZipRoot + '"'))
  if ($PSBoundParameters.ContainsKey('DocsRoot') -or $DocsRoot -ne [Environment]::GetFolderPath('MyDocuments')) { $a += @('-DocsRoot', ('"' + $DocsRoot + '"')) }
  if ($AppRoot -ne (Join-Path $env:LOCALAPPDATA 'WAOV')) { $a += @('-AppRoot', ('"' + $AppRoot + '"')) }
  if ($Simulate) { $a += @('-Simulate', $Simulate) }
  if ($NoSystem) { $a += '-NoSystem' }
  if ($SnapDir) { $a += @('-SnapDir', ('"' + $SnapDir + '"')) }
  Write-Log 'WAOV-I31' "handing over to kit $($j.version)"
  Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $a -WindowStyle Hidden -Wait
  exit
}
Invoke-UpdateCheck

# ---------- shared look ----------
$Styles = @'
<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
  <Style x:Key="Px" TargetType="Button">
    <Setter Property="FontFamily" Value="Consolas"/><Setter Property="FontWeight" Value="Bold"/><Setter Property="FontSize" Value="15"/>
    <Setter Property="Foreground" Value="#000000"/><Setter Property="Background" Value="#AAAAAA"/><Setter Property="Cursor" Value="Hand"/>
    <Setter Property="Padding" Value="14,6"/><Setter Property="Margin" Value="6,0"/>
    <Setter Property="Template"><Setter.Value>
      <ControlTemplate TargetType="Button">
        <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="#000000" BorderThickness="2">
          <Border BorderBrush="#FFFFFF" BorderThickness="2,2,0,0"><Border BorderBrush="#555555" BorderThickness="0,0,3,3">
            <ContentPresenter Margin="{TemplateBinding Padding}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border></Border>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#FFFF55"/></Trigger>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="Background" Value="#55FFFF"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.45"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
</ResourceDictionary>
'@
function New-Xaml([string]$x) { [Windows.Markup.XamlReader]::Parse($x) }
function Fade-In($el) {
  $a = New-Object System.Windows.Media.Animation.DoubleAnimation(0, 1, [TimeSpan]::FromSeconds(2))
  $e = New-Object System.Windows.Media.Animation.SineEase; $e.EasingMode = 'EaseInOut'; $a.EasingFunction = $e
  $el.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $a)
}
function Save-Snap($win, [string]$file) {
  if (-not $SnapDir) { return }
  New-Item -ItemType Directory -Path $SnapDir -Force | Out-Null
  $c = $win.Content
  $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap([int]$c.ActualWidth, [int]$c.ActualHeight, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
  $bmp.Render($c)
  $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
  $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
  $fs = [IO.File]::Create((Join-Path $SnapDir $file)); $enc.Save($fs); $fs.Close()
}
function Img([string]$name) {
  $b = New-Object System.Windows.Media.Imaging.BitmapImage
  $b.BeginInit(); $b.UriSource = New-Object Uri (Join-Path $Launcher $name); $b.CacheOption = 'OnLoad'; $b.EndInit(); $b
}

# ---------- menu window ----------
function Show-Menu {
  $x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
  FontWeight="Bold" Title="We Are One Voice" Width="860" Height="620" WindowStartupLocation="CenterScreen" ResizeMode="CanMinimize" Background="#000000"
  TextOptions.TextRenderingMode="Aliased" TextOptions.TextFormattingMode="Display" FontFamily="Consolas">
  <Grid x:Name="Root" Opacity="0" Margin="10" Background="#0000AA">
    <Border BorderBrush="#55FFFF" BorderThickness="3"/>
    <StackPanel HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,16,20,0" Panel.ZIndex="5">
      <TextBlock x:Name="Stamp" FontSize="18" FontWeight="Bold" Foreground="#55FFFF" HorizontalAlignment="Right"/>
      <TextBlock x:Name="StampNote" FontSize="14" FontWeight="Bold" Foreground="#FFFF55" HorizontalAlignment="Right"/>
    </StackPanel>
    <Border x:Name="CopyBadge" Panel.ZIndex="9" Opacity="0" HorizontalAlignment="Center" VerticalAlignment="Top" Margin="0,12,0,0" Background="#FFFF55" BorderBrush="#000000" BorderThickness="3" Padding="22,6" IsHitTestVisible="False">
      <TextBlock x:Name="CopyBadgeText" Text="CODE COPIED" FontSize="26" FontWeight="Bold" Foreground="#000000"/>
    </Border>
    <DockPanel Margin="18">
      <StackPanel DockPanel.Dock="Top">
        <StackPanel Orientation="Horizontal">
          <TextBlock Text="WE ARE ONE VOICE" FontSize="26" FontWeight="Bold" Foreground="#FFFF55"/>
          <TextBlock x:Name="Cursor" Text="_" FontSize="26" FontWeight="Bold" Foreground="#FFFFFF"/>
        </StackPanel>
        <StackPanel Orientation="Horizontal" Margin="0,12,0,14">
          <TextBlock x:Name="Dot1" Text="(o) 1 CHECKS" FontSize="18" FontWeight="Bold" Foreground="#FFFFFF" Margin="0,0,26,0" Cursor="Hand"/>
          <TextBlock x:Name="Dot2" Text="( ) 2 BUILD" FontSize="18" FontWeight="Bold" Foreground="#AAAAAA" Margin="0,0,26,0" Cursor="Hand"/>
          <TextBlock x:Name="Dot3" Text="( ) 3 MAP ITEM" Visibility="Collapsed" FontSize="18" FontWeight="Bold" Foreground="#AAAAAA" Margin="0,0,26,0" Cursor="Hand"/>
          <TextBlock x:Name="Dot4" Text="( ) 4 VRCHAT" Visibility="Collapsed" FontSize="18" FontWeight="Bold" Foreground="#AAAAAA" Cursor="Hand"/>
        </StackPanel>
        <Rectangle Height="3" Fill="#55FFFF"/>
      </StackPanel>
      <DockPanel DockPanel.Dock="Bottom" Margin="0,12,0,0" LastChildFill="False">
        <Button x:Name="Mute" DockPanel.Dock="Left" Content="MUTE" Style="{DynamicResource Px}"/>
        <Button x:Name="Next" DockPanel.Dock="Right" Content="NEXT &gt;" Style="{DynamicResource Px}"/>
        <Button x:Name="Back" DockPanel.Dock="Right" Content="&lt; BACK" Style="{DynamicResource Px}" Visibility="Collapsed"/>
        <Button x:Name="Recheck" DockPanel.Dock="Right" Content="RE-CHECK" Style="{DynamicResource Px}"/>
      </DockPanel>
      <Grid>
        <DockPanel x:Name="Slide1" Margin="4,10,4,0">
          <StackPanel DockPanel.Dock="Bottom" Margin="0,6,0,0">
            <DockPanel>
              <Button x:Name="Go" DockPanel.Dock="Left" Content="GO" Style="{DynamicResource Px}" Margin="0,0,14,0" FontSize="18" Padding="30,6"/>
              <TextBlock x:Name="GoText" FontSize="18" FontWeight="Bold" Foreground="#FFFF55" VerticalAlignment="Center" TextWrapping="Wrap"/>
            </DockPanel>
            <Grid x:Name="BarBox" Visibility="Collapsed" Height="24" Margin="0,8,0,0"><Border BorderBrush="#FFFFFF" BorderThickness="3"/><Border x:Name="BarFill" Background="#55FF55" HorizontalAlignment="Left" Width="0" Margin="3"/></Grid>
          </StackPanel>
          <StackPanel><StackPanel x:Name="Rows1"/><StackPanel x:Name="Rows1b" Margin="0,4,0,0"/></StackPanel>
        </DockPanel>
        <Grid x:Name="Build" Visibility="Collapsed" Margin="4,10,4,0">
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="14"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
          <Grid Grid.Column="0">
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
            <StackPanel Grid.Row="0" Margin="0,0,0,8">
              <TextBlock Text="DIALS" FontSize="14" Foreground="#AAAAAA" Margin="3,0,0,2"/>
              <UniformGrid Rows="1" Columns="3">
                <Button x:Name="TabA" Content="A  DOWNLOAD" Style="{DynamicResource Px}" FontSize="18" Margin="3" Padding="0,6"/>
                <Button x:Name="TabC" Content="B  UPLOAD" Style="{DynamicResource Px}" FontSize="18" Margin="3" Padding="0,6"/>
                <Button x:Name="TabB" Content="C  LIBRARY" Style="{DynamicResource Px}" FontSize="18" Margin="3" Padding="0,6"/>
              </UniformGrid>
            </StackPanel>
            <Grid Grid.Row="1">
              <!-- 3.0 DOWNLOAD: three skinny stacked bars. PAIR, DOWNLOAD ALL, LOCAL SYNC stay wired but hidden (SYNC ALL runs them) -->
              <UniformGrid x:Name="TilesA" Rows="3" Columns="1" Visibility="Collapsed">
                <Grid Margin="3"><Button x:Name="Download" Content="OPEN WAOV STORE" Style="{DynamicResource Px}" FontSize="18" Margin="0"/><TextBlock Text="Browse and claim rewards" FontSize="13" FontWeight="Bold" Foreground="#000000" HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,8" IsHitTestVisible="False"/></Grid>
                <Grid Margin="3"><Button x:Name="DriveAuto" Content="AUTO OPEN DRIVE · OFF" Style="{DynamicResource Px}" FontSize="18" Margin="0"/><TextBlock Text="Avatar Google Drive on start" FontSize="13" FontWeight="Bold" Foreground="#000000" HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,8" IsHitTestVisible="False"/></Grid>
                <Grid Margin="3"><Button x:Name="SyncAll" Content="SYNC ALL AVATARS" Style="{DynamicResource Px}" FontSize="18" Margin="0"/><TextBlock Text="Into your WAOV Library" FontSize="13" FontWeight="Bold" Foreground="#000000" HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,8" IsHitTestVisible="False"/><TextBlock x:Name="SyncDot" Text="●" FontSize="16" Foreground="#C9BE6A" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,6,10,0" IsHitTestVisible="False"/></Grid>
              </UniformGrid>
              <StackPanel x:Name="TilesAHidden" Visibility="Collapsed">
                <Button x:Name="Pair" Content="NOT PAIRED"/><Button x:Name="Run" Content="DOWNLOAD ALL"/><Button x:Name="LocalSync" Content="LOCAL SYNC"/>
              </StackPanel>
              <!-- 2.8 MAP page squares: MY AVI, MY UPLOADS, WAOV (avis items worlds), MAP -->
              <!-- 3.0 LIBRARY: three skinny stacked bars; the right panel shows WORLDS | ITEMS | AVIS columns -->
              <UniformGrid x:Name="TilesB" Rows="3" Columns="1" Visibility="Collapsed">
                <Grid Margin="3"><Button x:Name="WaovBtn" Content="WAOV LIBRARY" Style="{DynamicResource Px}" FontSize="18" Margin="0"/><TextBlock Text="Worlds · items · avis" FontSize="13" FontWeight="Bold" Foreground="#000000" HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,8" IsHitTestVisible="False"/></Grid>
                <Grid Margin="3"><Button x:Name="MapGo" Content="MATCH TO AVI" Style="{DynamicResource Px}" FontSize="18" Margin="0"/><TextBlock Text="Pick 1 avi + 1 item" FontSize="13" FontWeight="Bold" Foreground="#000000" HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,8" IsHitTestVisible="False"/></Grid>
                <Grid Margin="3"><Button x:Name="MapOwn" Content="MY AVI" Style="{DynamicResource Px}" FontSize="18" Margin="0"/><TextBlock Text="Your own avatar" FontSize="13" FontWeight="Bold" Foreground="#000000" HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,8" IsHitTestVisible="False"/></Grid>
              </UniformGrid>
              <StackPanel x:Name="TilesBHidden" Visibility="Collapsed"><Button x:Name="MyUp" Content="MY UPLOADS"/></StackPanel>
              <!-- 2.9 UPLOAD page: PREPARE, SIGN IN, FINAL CHECK, SEE IT (old UPLOAD 1/2, HUB, MY AVATARS live hidden in Slide4) -->
              <StackPanel x:Name="TilesC" Visibility="Collapsed" VerticalAlignment="Center"><!-- 3.9 4 tile stairs: each step sits lower and further right -->
                <Grid Margin="0,3,150,3" Height="58"><Button x:Name="UpPrep" Content="PREPARE" Style="{DynamicResource Px}" FontSize="18" Margin="0"/><TextBlock Text="Pick what to upload" FontSize="14" FontWeight="Bold" Foreground="#000000" HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,4" IsHitTestVisible="False"/><TextBlock x:Name="UpPrepOk" Text="[v]" FontSize="16" FontWeight="Bold" Foreground="#007A00" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,8,10,0" Visibility="Collapsed" IsHitTestVisible="False"/></Grid>
                <Grid Margin="50,3,100,3" Height="58"><Button x:Name="UpSign" Content="UNITY + SIGN IN" Style="{DynamicResource Px}" FontSize="18" Margin="0"/><TextBlock Text="Avatar loads while you sign in" FontSize="14" FontWeight="Bold" Foreground="#000000" HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,4" IsHitTestVisible="False"/><TextBlock x:Name="UpSignOk" Text="[v]" FontSize="16" FontWeight="Bold" Foreground="#007A00" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,8,10,0" Visibility="Collapsed" IsHitTestVisible="False"/></Grid>
                <Grid Margin="100,3,50,3" Height="58"><Button x:Name="UpFinal" Content="FINAL CHECK" Style="{DynamicResource Px}" FontSize="18" Margin="0"/><TextBlock Text="Ready to build?" FontSize="14" FontWeight="Bold" Foreground="#000000" HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,4" IsHitTestVisible="False"/><TextBlock x:Name="UpFinalOk" Text="[v]" FontSize="16" FontWeight="Bold" Foreground="#007A00" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,8,10,0" Visibility="Collapsed" IsHitTestVisible="False"/></Grid>
                <Grid Margin="150,3,0,3" Height="58"><Button x:Name="UpSee" Content="SEE IT" Style="{DynamicResource Px}" FontSize="18" Margin="0"/><TextBlock Text="On VRChat" FontSize="14" FontWeight="Bold" Foreground="#000000" HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,4" IsHitTestVisible="False"/><TextBlock x:Name="UpSeeOk" Text="[v]" FontSize="16" FontWeight="Bold" Foreground="#007A00" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,8,10,0" Visibility="Collapsed" IsHitTestVisible="False"/></Grid>
              </StackPanel>
            </Grid>
          </Grid>
          <!-- 2.8 calmer right panel: navy fill, thin dim edge, smooth text, 3 sizes (16 heading, 15 body, 13 hint) -->
          <Border Grid.Column="2" Background="#0B1430" BorderBrush="#2A6F80" BorderThickness="1" Padding="14"
                  TextOptions.TextRenderingMode="ClearType" TextOptions.TextFormattingMode="Ideal" TextElement.FontWeight="Normal">
            <Grid>
              <DockPanel x:Name="Slide2" Visibility="Collapsed">
                <Button DockPanel.Dock="Top" x:Name="TwoDown" Visibility="Collapsed" Content="DOWNLOAD 1/2" Style="{DynamicResource Px}" FontSize="16" Padding="0,8" Margin="0,0,0,8" IsEnabled="False"/>
                <DockPanel DockPanel.Dock="Top" Margin="0,0,0,8">
                  <Button DockPanel.Dock="Left" x:Name="Sync" Visibility="Collapsed" Content="SYNC" Style="{DynamicResource Px}" FontSize="14" Padding="10,4" Margin="0,0,8,0"/>
                  <TextBlock x:Name="AviNote" Text="WAOV avatars on Drive" FontSize="13" Foreground="#8C95A8" VerticalAlignment="Center" TextWrapping="Wrap"/>
                </DockPanel>
                <Button DockPanel.Dock="Top" x:Name="SeeAvi" Visibility="Collapsed"/>
                <WrapPanel DockPanel.Dock="Top" x:Name="AviTiles" Visibility="Collapsed"/>
                <TextBlock DockPanel.Dock="Top" x:Name="Links" Visibility="Collapsed"/>
                <DockPanel DockPanel.Dock="Top" Margin="0,0,0,8"><Button DockPanel.Dock="Right" x:Name="SyncRows" Content="SYNC ALL" Style="{DynamicResource Px}" FontSize="14" Padding="10,4" Margin="6,0,0,0" VerticalAlignment="Center"/><TextBlock x:Name="PairCode" FontSize="15" FontWeight="Bold" Foreground="#FFFF55" TextWrapping="Wrap" VerticalAlignment="Center"/></DockPanel>
                <DockPanel DockPanel.Dock="Top" Visibility="Collapsed">
                  <Button DockPanel.Dock="Right" x:Name="FindDrive" Content="FIND" Style="{DynamicResource Px}" FontSize="13" Width="52" Padding="0" Margin="6,0,0,0"/>
                  <Grid>
                    <TextBox x:Name="LinkBox" FontSize="15" Background="#0B1430" Foreground="#E6E9F0" BorderBrush="#2A6F80" BorderThickness="1" CaretBrush="#E6E9F0" Padding="4" VerticalContentAlignment="Center"/>
                    <TextBlock x:Name="LinkPh" Text="Drive link" FontSize="15" Foreground="#5A6378" Margin="8,0,0,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
                  </Grid>
                </DockPanel>
                <TextBlock DockPanel.Dock="Top" x:Name="LinkHint" Visibility="Collapsed"/>
                <Grid DockPanel.Dock="Top" x:Name="FetchBox" Height="10" Margin="0,8,0,0"><Border BorderBrush="#2A6F80" BorderThickness="1"/><Border x:Name="FetchFill" Background="#55FFFF" HorizontalAlignment="Left" Width="0" Margin="2"/></Grid>
                <TextBlock DockPanel.Dock="Top" x:Name="FetchText" FontSize="15" Foreground="#FFFF55" Margin="0,4,0,0" TextWrapping="Wrap"/>
                <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,4,0,0">
                  <Button x:Name="Get" Content="GET" Style="{DynamicResource Px}" FontSize="14" Visibility="Collapsed"/>
                  <Button x:Name="Unpack" Content="UNPACK" Style="{DynamicResource Px}" FontSize="14" Visibility="Collapsed" Margin="0"/>
                  <Button x:Name="OpenDl" Content="OPEN FOLDER" Style="{DynamicResource Px}" FontSize="13" Padding="8,3" Visibility="Collapsed" Margin="0"/>
                  <TextBlock x:Name="Flash" Text="[v] SYNCED" FontSize="15" Foreground="#55FF55" Opacity="0"/>
                </StackPanel>
                <Border DockPanel.Dock="Top" x:Name="UpTile" Visibility="Collapsed" Height="0"><Button x:Name="UpGo" Content="CONTINUE" Style="{DynamicResource Px}"/></Border>
                <Grid DockPanel.Dock="Top" x:Name="ResultBox" Visibility="Collapsed" Margin="0,8,0,0">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="104"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <Border BorderBrush="#2A6F80" BorderThickness="1" Width="96" Height="54" HorizontalAlignment="Left"><Image x:Name="FeatureImg" Stretch="Uniform"/></Border>
                  <TextBlock Grid.Column="1" x:Name="ResultText" FontSize="15" Foreground="#55FF55" TextWrapping="Wrap" VerticalAlignment="Center"/>
                </Grid>
                <TextBlock DockPanel.Dock="Bottom" x:Name="SyncWhere" FontSize="13" Foreground="#8C95A8" TextWrapping="Wrap" Margin="0,6,0,0"/>
                <ScrollViewer VerticalScrollBarVisibility="Auto" Margin="0,8,0,0"><StackPanel><StackPanel x:Name="LocalList"/><StackPanel x:Name="DriveList"/><StackPanel x:Name="Catalog" Visibility="Collapsed"/><StackPanel x:Name="SyncList" Visibility="Collapsed"/></StackPanel></ScrollViewer>
              </DockPanel>
              <!-- 2.8 MAP page right side: one tab bar, three sliders. WAOV = AVATARS | WORLDS | ITEMS (browse),
                   MAP = AVATARS | MAP | ITEMS (tick 1 + 1, then GO), MY UPLOADS = your own avatars. -->
              <DockPanel x:Name="Slide3" Visibility="Collapsed">
                <TextBlock DockPanel.Dock="Top" x:Name="TileBInfo" FontSize="13" Foreground="#8C95A8" Margin="0,0,0,6"/>
                <UniformGrid DockPanel.Dock="Top" x:Name="SlTabs" Rows="1" Columns="3" Margin="0,0,0,8">
                  <Border x:Name="Sl1B" BorderThickness="2" BorderBrush="Transparent" Margin="2"><Button x:Name="Sl1" Style="{DynamicResource Px}" FontSize="14" Padding="0,4" Margin="0"/></Border>
                  <Border x:Name="Sl2B" BorderThickness="2" BorderBrush="Transparent" Margin="2"><Button x:Name="Sl2" Style="{DynamicResource Px}" FontSize="14" Padding="0,4" Margin="0"/></Border>
                  <Border x:Name="Sl3B" BorderThickness="2" BorderBrush="Transparent" Margin="2"><Button x:Name="Sl3" Style="{DynamicResource Px}" FontSize="14" Padding="0,4" Margin="0"/></Border>
                </UniformGrid>
                <Button DockPanel.Dock="Top" x:Name="AddMine" Content="+ ADD MY AVATAR" Style="{DynamicResource Px}" FontSize="14" Padding="0,4" Margin="0,0,0,8" Visibility="Collapsed"/>
                <StackPanel DockPanel.Dock="Bottom" x:Name="OldMap" Visibility="Collapsed">
                  <ListBox x:Name="AviList"/><ListBox x:Name="ItemList"/><StackPanel x:Name="MapRows"/><TextBlock x:Name="MapSteps"/>
                  <Button x:Name="UCheck" IsEnabled="False"/><Button x:Name="Approve" IsEnabled="False"/>
                </StackPanel>
                <Grid>
                  <ScrollViewer x:Name="BrowseScroll" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="Browse"/></ScrollViewer>
                  <StackPanel x:Name="MapView" Visibility="Collapsed">
                    <TextBlock Text="YOUR PICKS" FontSize="16" FontWeight="Bold" Foreground="#FFFF55" Margin="0,0,0,6"/>
                    <TextBlock x:Name="PickAvi" FontSize="15" Foreground="#E6E9F0" TextWrapping="Wrap" Margin="0,0,0,4"/>
                    <TextBlock x:Name="PickItem" FontSize="15" Foreground="#E6E9F0" TextWrapping="Wrap" Margin="0,0,0,10"/>
                    <TextBlock Text="BODY PART" FontSize="13" Foreground="#8C95A8" Margin="0,0,0,2"/>
                    <ComboBox x:Name="PartPick" FontSize="15" Margin="0,0,0,10"/>
                    <Button x:Name="GoMap" Content="GO" Style="{DynamicResource Px}" FontSize="16" Padding="0,6" Margin="0" IsEnabled="False"/>
                    <TextBlock x:Name="MapNote" FontSize="13" Foreground="#8C95A8" TextWrapping="Wrap" Margin="0,8,0,0"/>
                  </StackPanel>
                </Grid>
              </DockPanel>
              <DockPanel x:Name="Slide4" Visibility="Collapsed">
                <TextBlock DockPanel.Dock="Top" x:Name="UpHead" FontSize="16" FontWeight="Bold" Foreground="#FFFF55" Margin="0,0,0,8"/>
                <UniformGrid DockPanel.Dock="Top" x:Name="UpTabs" Rows="1" Columns="3" Margin="0,0,0,8">
                  <Button x:Name="U1" Style="{DynamicResource Px}" FontSize="14" Padding="0,4" Margin="2"/>
                  <Button x:Name="U2" Style="{DynamicResource Px}" FontSize="14" Padding="0,4" Margin="2"/>
                  <Button x:Name="U3" Style="{DynamicResource Px}" FontSize="14" Padding="0,4" Margin="2"/>
                </UniformGrid>
                <StackPanel DockPanel.Dock="Bottom" x:Name="OldUp" Visibility="Collapsed">
                  <Button x:Name="Upload" IsEnabled="False"/><Button x:Name="OpenHub"/><Button x:Name="OpenVrc"/>
                  <TextBlock x:Name="UpCheck"/><TextBlock x:Name="Slide4Text"/>
                </StackPanel>
                <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="UpBody"/></ScrollViewer>
              </DockPanel>
            </Grid>
          </Border>
        </Grid>
      </Grid>
    </DockPanel>
  </Grid>
</Window>
'@
  if (-not $SnapDir) {
    $createdNew = $false
    $script:MenuMutex = New-Object System.Threading.Mutex($true, 'Local\WAOV-We-Are-One-Voice-Menu', [ref]$createdNew)
    if (-not $createdNew) {
      # 3.3: a click always opens a fresh widget. Close any older We Are One Voice widget copy, then take its place.
      Write-Log 'WAOV-I68' 'a menu was already open, closing it and opening fresh'
      $script:MenuMutex.Dispose()
      Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match 'Miles Installer and Updater\.ps1' } |
        ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force -ErrorAction Stop } catch { } }
      $got = $false
      for ($i = 0; $i -lt 20 -and -not $got; $i++) {
        Start-Sleep -Milliseconds 250
        $script:MenuMutex = New-Object System.Threading.Mutex($false, 'Local\WAOV-We-Are-One-Voice-Menu')
        try { $got = $script:MenuMutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $got = $true }
        if (-not $got) { $script:MenuMutex.Dispose() }
      }
      if (-not $got) { Write-Log 'WAOV-E68' 'an older widget would not close'; return }
    }
  }
  $w = New-Xaml $x
  $fromApp = ($Here -like (Join-Path $AppRoot '*'))
  $w.Title = "We Are One Voice v$KitVersion" + $(if ($fromApp) { '' } else { ' (repo copy)' })
  $w.Resources.MergedDictionaries.Add((New-Xaml $Styles))
  try { $w.Icon = Img 'waov.ico' } catch { }
  $g = @{}; foreach ($n in 'Root','DriveAuto','SyncAll','SyncDot','Cursor','Dot1','Dot2','Dot3','Dot4','Mute','Next','Back','Recheck','Slide1','Slide2','Slide3','Slide4','Sync','SyncRows','Download','Pair','PairCode','Get','Unpack','Catalog','Flash','SyncWhere','SyncList','Stamp','StampNote','MapOwn','AviList','ItemList','MapRows','Approve','MapSteps','PartPick','UCheck','Rows1','Rows1b','CopyBadge','CopyBadgeText','FindDrive','TwoDown','Links','UpCheck','Build','TabA','TabB','TabC','TilesA','TilesB','TilesC','TileBInfo','Go','GoText','BarBox','BarFill','Run','LinkBox','LinkHint','FetchBox','FetchFill','FetchText','ResultBox','FeatureImg','ResultText','Upload','UpTile','UpGo','SeeAvi','AviNote','AviTiles','Slide4Text','OpenHub','OpenVrc','LocalSync','MyUp','WaovBtn','MapGo','Sl1','Sl2','Sl3','Sl1B','Sl2B','Sl3B','SlTabs','AddMine','Browse','MapView','PickAvi','PickItem','GoMap','MapNote','LinkPh','DriveList','LocalList','OpenDl','BrowseScroll','UpPrep','UpSign','UpFinal','UpSee','UpPrepOk','UpSignOk','UpFinalOk','UpSeeOk','UpHead','UpTabs','U1','U2','U3','UpBody') { $g[$n] = $w.FindName($n) }
  if (-not $script:HasMap) { $g.Dot3.Visibility = 'Collapsed' }
  $g.Stamp.Text = "v$KitVersion"
  if ($script:UpdateNote -and $script:UpdateNote -ne 'offline') { $g.Stamp.Foreground = '#FFFF55'; $g.StampNote.Text = 'UPDATE AVAILABLE: ' + $script:UpdateNote }
  elseif ($script:UpdateNote -eq 'offline') { $g.StampNote.Text = 'offline, not checked' }
  if ($script:Muted) { $g.Mute.Content = 'SOUND ON' }

  $render1 = {
    $g.Rows1.Children.Clear()
    foreach ($t in $Tools) {
      $ok = [bool]$script:ToolState[$t.Key]
      $row = New-Object System.Windows.Controls.DockPanel; $row.Margin = '0,0,0,4'; $row.MinHeight = 32; $row.LastChildFill = $false
      $mark = New-Object System.Windows.Controls.TextBlock
      $mark.FontSize = 18; $mark.FontWeight = 'Bold'; $mark.Width = 56; $mark.VerticalAlignment = 'Center'
      if ($ok) { $mark.Text = '[v]'; $mark.Foreground = '#55FF55' } else { $mark.Text = '[X]'; $mark.Foreground = '#FF5555' }
      $lab = New-Object System.Windows.Controls.TextBlock
      $lab.Text = $t.Label; $lab.FontSize = 18; $lab.FontWeight = 'Bold'; $lab.Foreground = '#FFFFFF'; $lab.VerticalAlignment = 'Center'
      [System.Windows.Controls.DockPanel]::SetDock($mark, 'Left'); [System.Windows.Controls.DockPanel]::SetDock($lab, 'Left')
      [void]$row.Children.Add($mark); [void]$row.Children.Add($lab)
      if ($ok) {
        $st = New-Object System.Windows.Controls.TextBlock; $st.Text = 'installed'; $st.FontSize = 18; $st.Foreground = '#55FF55'; $st.VerticalAlignment = 'Center'
        $slot = New-Object System.Windows.Controls.Border; $slot.Width = 40
        [System.Windows.Controls.DockPanel]::SetDock($slot, 'Right'); [void]$row.Children.Add($slot)
        [System.Windows.Controls.DockPanel]::SetDock($st, 'Right'); [void]$row.Children.Add($st)
      } else {
        $btn = New-Object System.Windows.Controls.Button
        $btn.Style = $w.FindResource('Px'); $btn.Tag = $t
        $btn.MinWidth = 40; $btn.Height = 32; $btn.Padding = '8,0'; $btn.Margin = '0'; $btn.FontSize = 14
        $needHub = ($t.Key -eq 'Unity' -and -not $script:ToolState['UnityHub'])
        $noWinget = (-not (Get-Command winget -ErrorAction SilentlyContinue)) -and $t.Winget
        $rs = [string]$script:RowState[$t.Key]; if (-not $rs) { $rs = 'missing' }
        $why = 'missing'; $whyCol = '#FFFF55'
        # 3.31 row flow: INSTALL -> installing NN% -> CHECK INSTALLED -> (RECHECK INSTALL) -> [v]
        if ($rs -eq 'installing') { $btn.Content = '...'; $btn.IsEnabled = $false; $why = 'installing now ' + [string]$script:RowPct[$t.Key] }
        elseif ($rs -eq 'done-unchecked') { $btn.Content = 'CHECK INSTALLED'; $why = 'install finished' }
        elseif ($rs -eq 'still-missing') { $btn.Content = 'RECHECK INSTALL'; $why = 'still missing'; $whyCol = '#FF5555' }
        elseif ($needHub) { $btn.Content = '--'; $btn.IsEnabled = $false; $why = 'needs Hub' }
        elseif ($noWinget -or $script:GetIt[$t.Key]) { $btn.Content = 'WEB' }
        else { $btn.Content = 'INSTALL' }
        $btn.Add_Click({ param($s, $e) Play-Beep; & $installTool $s })
        $st = New-Object System.Windows.Controls.TextBlock; $st.Text = $why; $st.FontSize = 18; $st.Foreground = $whyCol; $st.VerticalAlignment = 'Center'; $st.Margin = '0,0,10,0'
        $script:RowPctText[$t.Key] = $st
        [System.Windows.Controls.DockPanel]::SetDock($btn, 'Right'); [System.Windows.Controls.DockPanel]::SetDock($st, 'Right')
        [void]$row.Children.Add($btn); [void]$row.Children.Add($st)
      }
      [void]$g.Rows1.Children.Add($row)
    }
    $g.Rows1b.Children.Clear()
    $sdkOk = Test-SdkProject
    $paired = Test-Paired
    foreach ($info in @(
        @('VRChat Avatar SDK', $sdkOk, 'add a project'),
        @('Paired', $paired, 'pair in BUILD'))) {
      $r = New-Object System.Windows.Controls.DockPanel; $r.Margin = '0,0,0,4'; $r.MinHeight = 32; $r.LastChildFill = $false
      $m = New-Object System.Windows.Controls.TextBlock; $m.FontSize = 18; $m.FontWeight = 'Bold'; $m.Width = 56; $m.VerticalAlignment = 'Center'
      if ($info[1]) { $m.Text = '[v]'; $m.Foreground = '#55FF55' } else { $m.Text = '[X]'; $m.Foreground = '#FF5555' }
      $l = New-Object System.Windows.Controls.TextBlock; $l.Text = $info[0]; $l.FontSize = 18; $l.FontWeight = 'Bold'; $l.Foreground = '#FFFFFF'; $l.VerticalAlignment = 'Center'
      $h = New-Object System.Windows.Controls.TextBlock; $h.FontSize = 18; $h.VerticalAlignment = 'Center'; $h.Margin = '0,0,8,0'
      if ($info[1]) { $h.Text = 'ready'; $h.Foreground = '#55FF55' } else { $h.Text = $info[2]; $h.Foreground = '#FFFF55' }
      [System.Windows.Controls.DockPanel]::SetDock($m, 'Left'); [System.Windows.Controls.DockPanel]::SetDock($l, 'Left'); [System.Windows.Controls.DockPanel]::SetDock($h, 'Right')
      [void]$r.Children.Add($m); [void]$r.Children.Add($l)
      if ($info[0] -eq 'VRChat Avatar SDK' -and -not $info[1]) {
        # 3.30: one click makes an avatar project with the VRChat SDK (vpm), WEB opens the VCC page if that failed
        $sb = New-Object System.Windows.Controls.Button; $sb.Style = $w.FindResource('Px'); $sb.Width = 40; $sb.Height = 32; $sb.Padding = '0'; $sb.FontSize = 14
        $srs = [string]$script:RowState['SDK']; $sb.MinWidth = 40; $sb.Width = [double]::NaN; $sb.Padding = '8,0'
        if ($srs -eq 'installing') { $sb.Content = '...'; $sb.IsEnabled = $false; $h.Text = 'installing now ' + [string]$script:RowPct['SDK'] }
        elseif ($srs -eq 'done-unchecked') { $sb.Content = 'CHECK INSTALLED'; $h.Text = 'install finished' }
        elseif ($srs -eq 'still-missing') { $sb.Content = 'RECHECK INSTALL'; $h.Text = 'still missing'; $h.Foreground = '#FF5555' }
        elseif ($script:SdkWeb) { $sb.Content = 'WEB' } else { $sb.Content = 'INSTALL' }
        $script:RowPctText['SDK'] = $h
        $sb.Add_Click({ param($x) Play-Beep; $c = [string]$x.Content
          if ($c -eq 'WEB') { Start-Process 'https://vrchat.com/download/vcc' } elseif ($c -like '*CHECK*') { & $rowCheck 'SDK' } else { $x.IsEnabled = $false; & $sdkFix } })
        [System.Windows.Controls.DockPanel]::SetDock($sb, 'Right'); [void]$r.Children.Add($sb)
      } else {
      $slot = New-Object System.Windows.Controls.Border; $slot.Width = 40
      [System.Windows.Controls.DockPanel]::SetDock($slot, 'Right'); [void]$r.Children.Add($slot)
      }
      [void]$r.Children.Add($h); [void]$g.Rows1b.Children.Add($r)
    }
    $miss = @($Tools | Where-Object { -not $script:ToolState[$_.Key] }).Count
    if (-not ($script:QTimer2 -and $script:QTimer2.IsEnabled)) {
      if ($miss) { $g.Go.IsEnabled = $true; $g.GoText.Text = "$miss missing"; & $setBar 0 '' }
      else { $g.Go.IsEnabled = $true; $g.GoText.Text = '[v] All set'; & $setBar 1 '' }
    }
    if ($paintDots) { & $paintDots }
  }
  $script:GetIt = @{}; $script:RowState = @{}; $script:RowPct = @{}; $script:RowPctText = @{}
  $script:Queue = @(); $script:QPos = 0; $script:QProc = $null; $script:QPhase = ''; $script:QStart = Get-Date; $script:QTimer2 = $null
  $setBar = {
    param([double]$f, [string]$txt)
    $wd = [math]::Max(0, $g.BarBox.ActualWidth - 6)
    $g.BarFill.Width = [math]::Max(0, [math]::Min(1, $f)) * $wd
    if ($txt) { $g.GoText.Text = $txt }
  }
  # starts the process for the tool at the head of the queue (winget, Unity Hub headless, or pip); $false = nothing can run
  $startPhase = {
    $key = $script:Queue[$script:QPos]
    $t = $Tools | Where-Object { $_.Key -eq $key } | Select-Object -First 1
    $script:QPhase = ''
    if ($key -eq 'Unity') {
      $hub = Get-HubExe; if (-not $hub -and -not $DryRun) { return $false }
      $file = $hub; $argv = @('--', '--headless', 'install', '--version', $UnityVersion, '--changeset', $UnityChangeset, '--module', 'windows-mono'); $script:QPhase = 'hub'
    } elseif ($key -eq 'Python' -and (Get-PythonExe)) {
      $file = Get-PythonExe; $argv = @('-m', 'pip', 'install', '--user', '--quiet', 'gdown', 'pillow'); $script:QPhase = 'pip'
    } else {
      if (-not $DryRun -and -not (Get-Command winget -ErrorAction SilentlyContinue)) { return $false }
      if (-not $t.Winget -and -not $DryRun) { return $false }
      $file = 'winget'; $argv = @('install', '--id', $t.Winget, '--exact', '--silent', '--accept-package-agreements', '--accept-source-agreements'); $script:QPhase = 'winget'
    }
    if ($DryRun) { $file = 'cmd.exe'; $argv = @('/c', 'timeout /t 2 >nul') }
    $script:QStart = Get-Date
    try { $script:QProc = Start-Process -FilePath $file -ArgumentList $argv -PassThru -WindowStyle Hidden } catch { $script:QProc = $null; return $false }
    return $true
  }
  $runQueue = {
    param($keys, [bool]$auto)
    if ($script:QTimer2 -and $script:QTimer2.IsEnabled) { return }
    $script:QAuto = $auto
    $script:Queue = @($keys | Where-Object { $_ }); $script:QPos = 0; $script:QProc = $null; $script:QFail = @()
    if (-not $script:Queue.Count) { & $setBar 1 '[v] All set'; return }
    $g.Go.IsEnabled = $false
    $script:QTimer2 = New-Object System.Windows.Threading.DispatcherTimer; $script:QTimer2.Interval = [TimeSpan]::FromSeconds(1)
    $script:QTimer2.Add_Tick({
      $finish = {
        $script:QTimer2.Stop(); $g.Go.IsEnabled = $true
        $msg = $(if (-not $script:QAuto) { 'Install finished. Press CHECK INSTALLED on the row.' } elseif (@($Tools | Where-Object { -not $script:ToolState[$_.Key] }).Count) { 'Still missing: RECHECK INSTALL or WEB on the red rows' } else { '[v] All set' })
        & $render1; & $setBar 1 $msg
      }
      if (-not $script:QProc) {
        while ($script:QPos -lt $script:Queue.Count -and (Test-Tool $script:Queue[$script:QPos])) { $script:ToolState[$script:Queue[$script:QPos]] = $true; $script:QPos++ }
        if ($script:QPos -ge $script:Queue.Count) { & $finish; return }
        $k = $script:Queue[$script:QPos]; $lab = ($Tools | Where-Object { $_.Key -eq $k }).Label
        if ($k -eq 'Unity' -and -not (Test-Tool 'UnityHub')) { $script:QFail += $lab; $script:GetIt[$k] = $true; Write-Log 'WAOV-E14' "$lab skipped, Unity Hub is not installed"; $script:QPos++; return }
        if (-not (& $startPhase)) { $script:QFail += $lab; $script:GetIt[$k] = $true; Write-Log 'WAOV-E14' "$lab could not start, GET IT offered"; $script:QPos++; & $render1; return }
        $script:RowState[$k] = 'installing'; $script:RowPct[$k] = '0%'; & $render1
        return
      }
      $k = $script:Queue[$script:QPos]; $lab = ($Tools | Where-Object { $_.Key -eq $k }).Label
      $secs = ((Get-Date) - $script:QStart).TotalSeconds
      $script:RowPct[$k] = '{0}% · {1} s' -f [int](100 * [math]::Min(0.9, $secs / 150)), [int]$secs; if ($script:RowPctText[$k]) { $script:RowPctText[$k].Text = 'installing now ' + $script:RowPct[$k] }
      & $setBar (($script:QPos + [math]::Min(0.9, $secs / 150)) / $script:Queue.Count) ("{0} of {1}: installing {2} ..." -f ($script:QPos + 1), $script:Queue.Count, $lab)
      if ($script:QProc.HasExited) {
        if ($DryRun) { $script:DrySet[$k] = $true }
        $ok = Test-Tool $k
        if (-not $ok -and $k -eq 'Python' -and $script:QPhase -eq 'winget' -and (Get-PythonExe)) { if (& $startPhase) { return } }   # Python is in, now add gdown and pillow
        Write-Log 'WAOV-I14' "$lab install step finished (exit $($script:QProc.ExitCode))"
        $script:RowState[$k] = 'done-unchecked'; $script:RowPct[$k] = '100%'
        if (-not $ok) { $script:QFail += $lab }
        $script:QProc = $null; $script:QPos++
        if ($script:QAuto) { & $rowCheck $k } else { & $render1 }
      }
    })
    $script:QTimer2.Start()
  }
  # ---------- 3.30 SDK GET: .NET 8 (winget) -> vpm (dotnet tool) -> vpm new Avatar project, each step hidden, checked every 1 s ----------
  $script:SdkWeb = $false
  $sdkFix = {
    if ($script:SdkTimer -and $script:SdkTimer.IsEnabled) { return }
    $script:SdkStep = 0; $script:SdkProc = $null; $script:SdkT0 = Get-Date; $script:RowState['SDK'] = 'installing'; $script:RowPct['SDK'] = '0%'; & $render1
    $script:SdkTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:SdkTimer.Interval = [TimeSpan]::FromSeconds(1)
    $script:SdkTimer.Add_Tick({ try {
      $vpm = Join-Path $env:USERPROFILE '.dotnet\tools\vpm.exe'
      $dotnet = $(if (Get-Command dotnet -ErrorAction SilentlyContinue) { 'dotnet' } elseif (Test-Path "$env:ProgramFiles\dotnet\dotnet.exe") { "$env:ProgramFiles\dotnet\dotnet.exe" } else { $null })
      $projRoot = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'WAOV projects'
      $secs = [int]((Get-Date) - $script:SdkT0).TotalSeconds
      if ($script:SdkProc -and -not $script:SdkProc.HasExited) { $script:RowPct['SDK'] = '{0}% · {1} s' -f [int](100 * [math]::Min(0.95, ($script:SdkStep + [math]::Min(0.9, $secs / 120)) / 4)), $secs; if ($script:RowPctText['SDK']) { $script:RowPctText['SDK'].Text = 'installing now ' + $script:RowPct['SDK'] }; & $setBar ([math]::Min(0.95, ($script:SdkStep + [math]::Min(0.9, $secs / 120)) / 4)) ("SDK project {0} of 4: {1} ... {2} s" -f ($script:SdkStep + 1), $script:SdkLabel, $secs); return }
      $script:SdkProc = $null
      $run = { param([string]$f, [string[]]$a, [string]$lab) $script:SdkLabel = $lab; $script:SdkT0 = Get-Date; Write-Log 'WAOV-I19' "sdk: $lab"
        if ($DryRun) { $f = 'cmd.exe'; $a = @('/c', 'timeout /t 2 >nul') }
        $script:SdkProc = Start-Process -FilePath $f -ArgumentList $a -PassThru -WindowStyle Hidden }
      $fail = { param([string]$why) $script:SdkTimer.Stop(); $script:SdkWeb = $true; $script:RowState['SDK'] = 'still-missing'; & $render1; Write-Log 'WAOV-E19' "sdk project: $why"; & $setBar 1 "SDK project could not be made ($why). WEB opens the VCC page. (WAOV-E19)" }
      switch ($script:SdkStep) {
        0 { $script:SdkStep = 1; if (-not $dotnet -and -not (Test-Path $vpm)) { if (-not (Get-Command winget -ErrorAction SilentlyContinue) -and -not $DryRun) { & $fail 'winget is missing'; return }; & $run 'winget' @('install', '--id', 'Microsoft.DotNet.SDK.8', '--exact', '--silent', '--accept-package-agreements', '--accept-source-agreements') 'installing .NET 8' } }
        1 { $script:SdkStep = 2; if (-not (Test-Path $vpm)) { if (-not $dotnet -and -not $DryRun) { & $fail '.NET 8 did not install'; return }; & $run $(if ($dotnet) { $dotnet } else { 'dotnet' }) @('tool', 'install', '--global', 'vrchat.vpm.cli') 'installing vpm' } }
        2 { $script:SdkStep = 3; if (-not (Test-Path $vpm) -and -not $DryRun) { & $fail 'vpm did not install'; return }; & $run $vpm @('install', 'templates') 'getting the VRChat templates' }
        3 { $script:SdkStep = 4; New-Item -ItemType Directory -Path $projRoot -Force | Out-Null
            if (Test-Path (Join-Path $projRoot 'WAOV Avatar Project')) { Write-Log 'WAOV-I19' 'sdk: WAOV Avatar Project already there, not overwritten' }
            else { & $run $vpm @('new', '"WAOV Avatar Project"', 'Avatar', '-p', ('"' + $projRoot + '"')) 'making WAOV Avatar Project (about 1 minute)' } }
        4 { $script:SdkTimer.Stop()
            $script:RowState['SDK'] = 'done-unchecked'; Write-Log 'WAOV-I19' 'sdk: install steps finished, waiting for CHECK INSTALLED'
            if ($script:SdkAuto) { $script:SdkAuto = $false; & $rowCheck 'SDK' } else { & $render1; & $setBar 1 'SDK project steps finished. Press CHECK INSTALLED.' } }
      }
    } catch { Write-Log 'WAOV-E19' "sdk tick: $($_.Exception.Message)" } })
    $script:SdkTimer.Start()
  }
  # 3.31: CHECK INSTALLED / RECHECK INSTALL = the real check again, then green or red
  $rowCheck = {
    param([string]$key)
    $ok = $(if ($key -eq 'SDK') { [bool](Test-SdkProject) } else { [bool](Test-Tool $key) })
    $lab = $(if ($key -eq 'SDK') { 'VRChat Avatar SDK project' } else { ($Tools | Where-Object { $_.Key -eq $key }).Label })
    if ($key -ne 'SDK') { $script:ToolState[$key] = $ok }
    $script:RowState[$key] = $(if ($ok) { 'ok' } else { 'still-missing' })
    if ($ok) { Write-Log $(if ($key -eq 'SDK') { 'WAOV-I17' } else { 'WAOV-I14' }) "$lab checked after install: verified"; if ($key -eq 'SDK') { $script:SdkWeb = $false } }
    else { Write-Log $(if ($key -eq 'SDK') { 'WAOV-E19' } else { 'WAOV-E14' }) "$lab checked after install: still missing" }
    & $render1
    if ($ok) { & $setBar 1 "[v] $lab verified" } else { & $setBar 1 "$lab still missing. RECHECK INSTALL, or WEB to get it by hand." }
  }
  $installTool = {
    param($btn)
    $t = $btn.Tag
    if ([string]$btn.Content -eq 'WEB') { Start-Process $t.Page; return }
    if ([string]$btn.Content -like '*CHECK*') { & $rowCheck $t.Key; return }
    & $runQueue @($t.Key)
  }

  $syncNow = {
    $addTile = { param($tb, [string]$edge) $b = New-Object System.Windows.Controls.Border; $b.BorderBrush = $edge; $b.BorderThickness = [System.Windows.Thickness]2; $b.Padding = '8,3,8,3'; $b.Margin = '8,0,0,4'; $tb.Margin = '0'; $b.Child = $tb; [void]$g.SyncList.Children.Add($b) }
    $g.SyncList.Children.Clear()
    $g.SyncWhere.Text = 'Documents\WAOV assets'
    $total = 0
    foreach ($k in $Sub.Keys) {
      $h = New-Object System.Windows.Controls.TextBlock
      $h.Text = ($Sub[$k] -replace '^WAOV ', '').ToUpper(); $h.FontSize = 18; $h.FontWeight = 'Bold'; $h.Foreground = '#FFFF55'; $h.Margin = '0,10,0,4'
      [void]$g.SyncList.Children.Add($h)
      $dir = Join-Path $AssetsRoot $Sub[$k]
      $files = @(Get-ChildItem -Path $dir -File -ErrorAction SilentlyContinue)
      $dirs = @(Get-ChildItem -Path $dir -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path (Join-Path $_.FullName 'unpacked.json') })
      if (-not $files.Count -and -not $dirs.Count) {
        $e = New-Object System.Windows.Controls.TextBlock; $e.Text = '  nothing here yet'; $e.FontSize = 18; $e.Foreground = '#FFFFFF'
        [void]$g.SyncList.Children.Add($e)
      }
      foreach ($f in $files) {
        $line = New-Object System.Windows.Controls.TextBlock; $line.FontSize = 18; $line.Margin = '12,0,0,2'; $line.TextWrapping = 'Wrap'
        if ($f.Name -match $NamePattern -and $f.Name.Substring(0,3) -eq $k) {
          $code = $f.Name.Substring(4, 5); $dt = $f.Name.Substring(10, 13)
          $store = if ($code[1] -eq '1') { 'store' } else { 'regular' }
          $kind = @{ '1' = 'item'; '2' = 'world'; '3' = 'avatar' }[[string]$code[2]]
          $when = '{0}/{1}/{2} {3}:{4}' -f $dt.Substring(0,2), $dt.Substring(2,2), $dt.Substring(4,4), $dt.Substring(9,2), $dt.Substring(11,2)
          $line.Text = "$($Sub[$k])\$($f.Name)   $store $kind, $when"; $line.Foreground = '#FFFFFF'; $total++
        } else {
          $line.Text = "$($Sub[$k])\$($f.Name)   not a WAOV asset"; $line.Foreground = '#AAAAAA'
        }
        & $addTile $line $(if ($line.Text -match 'not a WAOV asset') { '#AAAAAA' } else { '#55FFFF' })
      }
      foreach ($d in $dirs) {
        $dl = New-Object System.Windows.Controls.TextBlock; $dl.FontSize = 18; $dl.Margin = '12,0,0,2'; $dl.TextWrapping = 'Wrap'; $dl.Foreground = '#55FF55'
        $dl.Text = "$($Sub[$k])\$($d.Name)   unpacked"; $total++
        & $addTile $dl '#55FF55'
      }
    }
    if ($total -gt 0) { $script:Ready4 = $true; if ($paintDots) { & $paintDots } }
    Write-Log 'WAOV-I09' "sync scan finished, $total WAOV assets found"
    $a = New-Object System.Windows.Media.Animation.DoubleAnimationUsingKeyFrames
    foreach ($kf in @(@(0, 0), @(0.15, 1), @(0.9, 1), @(1.6, 0))) {
      [void]$a.KeyFrames.Add((New-Object System.Windows.Media.Animation.DiscreteDoubleKeyFrame($kf[1], [TimeSpan]::FromSeconds($kf[0]))))
    }
    if ($SnapDir) { $g.Flash.Opacity = 1 } else { $g.Flash.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $a) }
  }

  # ---------- slider 3: MAP ITEM TO AVATAR (helpers in map-avatar.ps1) ----------
  $script:MapRows = @()
  $fillLists = {
    $g.AviList.Items.Clear(); $script:AviChoices = @(Get-AvatarChoices)
    foreach ($a in $script:AviChoices) { [void]$g.AviList.Items.Add(('{0}   ({1})' -f $a.name, $a.from)) }
    if (-not $script:AviChoices.Count) { [void]$g.AviList.Items.Add('no avatar yet: MAP YOUR OWN') }
    $g.PartPick.Items.Clear(); $script:Parts = @(Get-BodyParts); foreach ($p in $script:Parts) { [void]$g.PartPick.Items.Add($p.label) }
    $g.ItemList.Items.Clear(); $script:ItemChoices = @(Get-UnpackedItems)
    foreach ($i in $script:ItemChoices) { [void]$g.ItemList.Items.Add(('{0}   {1}' -f $i.name, $(if ($i.item) { $i.item.bone } else { 'no item.json' }))) }
    if (-not $script:ItemChoices.Count) { [void]$g.ItemList.Items.Add('no items yet: GET, then UNPACK') }
    $g.TileBInfo.Text = ("{0} avatars · {1} items" -f $script:AviChoices.Count, $script:ItemChoices.Count)
  }
  $render3 = {
    $g.MapRows.Children.Clear(); $g.Approve.IsEnabled = $false
    $g.UCheck.IsEnabled = $false
    $ai = $g.AviList.SelectedIndex; $ii = $g.ItemList.SelectedIndex; $pi = $g.PartPick.SelectedIndex
    if ($ai -ge 0 -and $ai -lt $script:AviChoices.Count -and $ii -ge 0 -and $ii -lt $script:ItemChoices.Count -and $pi -lt 0) {
      $want = [string]$script:ItemChoices[$ii].item.bone   # preselect the body part the item was made for
      for ($k = 0; $k -lt $script:Parts.Count; $k++) { if ($script:Parts[$k].role -eq $want) { $g.PartPick.SelectedIndex = $k; return } }
    }
    if ($ai -lt 0 -or $ai -ge $script:AviChoices.Count -or $ii -lt 0 -or $ii -ge $script:ItemChoices.Count -or $pi -lt 0) {
      $t = New-Object System.Windows.Controls.TextBlock; $t.Text = 'Pick avatar, part, item.'; $t.FontSize = 18; $t.Foreground = '#FFFFFF'
      [void]$g.MapRows.Children.Add($t); return
    }
    $script:MapPick = @{ Avi = $script:AviChoices[$ai]; Item = $script:ItemChoices[$ii]; Part = $script:Parts[$pi] }
    $script:MapRows = @(Test-MapPicks $script:MapPick.Avi.path $script:MapPick.Part $script:MapPick.Item)
    foreach ($r in $script:MapRows) {
      $row = New-Object System.Windows.Controls.TextBlock; $row.FontSize = 18; $row.Margin = '0,0,0,3'; $row.TextWrapping = 'Wrap'
      switch ($r.state) { 'ok' { $m = '[v]'; $c = '#55FF55' } 'warn' { $m = '[!]'; $c = '#FFFF55' } default { $m = '[X]'; $c = '#FF5555' } }
      $row.Text = ('{0} {1}: {2}' -f $m, $r.label, $r.note); $row.Foreground = $c
      if ($r.state -ne 'ok') { $row.Text += "  ($($r.code))" }
      [void]$g.MapRows.Children.Add($row)
    }
    $g.UCheck.IsEnabled = -not ($script:MapRows | Where-Object { $_.state -eq 'bad' })   # APPROVE waits for the Unity check
    $g.MapSteps.Text = 'Fast check done. Click RUN UNITY CHECK to prove the mapping (about a minute).'
  }
  if ($script:HasMap) {
    $g.AviList.Add_SelectionChanged({ & $render3 })
    $g.ItemList.Add_SelectionChanged({ & $render3 })
    $g.PartPick.Add_SelectionChanged({ & $render3 })
    $g.UCheck.Add_Click({
      Play-Beep; $g.UCheck.IsEnabled = $false; $g.MapSteps.Foreground = '#FFFF55'
      $script:UJob = Start-UnityMapCheck $script:MapPick.Avi.path $script:MapPick.Part $script:MapPick.Item
      $script:UDots = 0
      $script:UTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:UTimer.Interval = [TimeSpan]::FromSeconds(1)
      $script:UTimer.Add_Tick({
        $st = Read-UnityMapCheck $script:UJob
        if (-not $st.done) {
          $script:UDots = ($script:UDots + 1) % 4
          $word = @{ copy = 'copying your project to a safe temp folder'; unity = 'Unity is checking in the background' }[[string]$st.stage]
          $g.MapSteps.Text = "$word$('.' * ($script:UDots + 1))   ($($st.minutes) min)`nYou can keep using the menu."; return
        }
        $script:UTimer.Stop(); & $script:UFinish $st.result
      })
      $script:UTimer.Start()
    })
    $script:UFinish = {
      param($res)
      foreach ($r in $res.rows) {
        $row = New-Object System.Windows.Controls.TextBlock; $row.FontSize = 18; $row.Margin = '0,0,0,3'; $row.TextWrapping = 'Wrap'
        switch ($r.state) { 'ok' { $m = '[v]'; $c = '#55FF55' } 'warn' { $m = '[!]'; $c = '#FFFF55' } default { $m = '[X]'; $c = '#FF5555' } }
        $row.Text = ('{0} UNITY {1}: {2}' -f $m, $r.label, $r.note); $row.Foreground = $c; [void]$g.MapRows.Children.Add($row)
      }
      if ($res.pass) { $g.Approve.IsEnabled = $true; $g.MapSteps.Text = '[v] Mapping proven in Unity. APPROVE opens your real project.'; $g.MapSteps.Foreground = '#55FF55' }
      else { $g.UCheck.IsEnabled = $true; $g.MapSteps.Text = 'The Unity check found a problem (red rows). Fix it and run again.'; $g.MapSteps.Foreground = '#FF5555' }
    }
    $g.MapOwn.Add_Click({
      Play-Beep
      $d = New-Object System.Windows.Forms.FolderBrowserDialog
      $d.Description = 'Pick your avatar''s Unity project folder (the one with Assets and Packages inside)'
      if ($d.ShowDialog() -eq 'OK') { Save-Avatar $d.SelectedPath; & $fillLists; $g.AviList.SelectedIndex = 0 }
    })
    $g.Approve.Add_Click({
      Play-Beep
      $g.Approve.IsEnabled = $false
      try {
        $vcc = Open-UnpackedInUnity $script:MapPick.Avi.path $script:MapPick.Item
        $g.MapSteps.Text = "VCC: $vcc. Unity is opening.`nDo these in Unity:`n`n" + ((Get-UnpackedSteps $script:MapPick.Item $script:MapPick.Part) -join "`n")
        $g.MapSteps.Foreground = '#FFFFFF'; $script:MapDone = $true; & $paintDots
      } catch {
        $g.MapSteps.Text = 'problem: ' + $_.Exception.Message; $g.MapSteps.Foreground = '#FF5555'; $g.Approve.IsEnabled = $true
      }
    })
  }

  $script:Slide = 1; $script:Skip1 = $false; $script:Ready4 = $false; $script:MapDone = $false
  $allGreen = { -not (@($Tools | Where-Object { -not $script:ToolState[$_.Key] }).Count) }
  $reachable = {
    param([int]$n)
    if ($SnapDir) { return $true }
    switch ($n) {
      1 { return $true }
      2 { return [bool]((& $allGreen) -or $script:Skip1) }
      3 { return [bool]($script:HasMap -and ((& $allGreen) -or $script:Skip1)) }
      4 { return [bool]((& $allGreen) -or $script:Skip1) }
    }
    return $false
  }
  $paintDots = {
    $ok2 = [bool](& $reachable 2)
    if ($script:Slide -eq 1) { $m1 = '(o) '; $c1 = '#FFFFFF' } elseif (& $allGreen) { $m1 = '[v] '; $c1 = '#55FF55' } else { $m1 = '( ) '; $c1 = '#AAAAAA' }
    $g.Dot1.Text = $m1 + '1 CHECKS'; $g.Dot1.Foreground = $c1
    if ($script:Slide -ge 2) { $m2 = '(o) '; $c2 = '#FFFFFF' } elseif ($script:Ready4) { $m2 = '[v] '; $c2 = '#55FF55' } elseif ($ok2) { $m2 = '( ) '; $c2 = '#AAAAAA' } else { $m2 = '( ) '; $c2 = '#666666' }
    $g.Dot2.Text = $m2 + '2 BUILD'; $g.Dot2.Foreground = $c2
    $g.Dot2.Cursor = $(if ($ok2) { 'Hand' } else { 'Arrow' })
    $g.TabA.IsEnabled = $ok2; $g.TabB.IsEnabled = [bool](& $reachable 3); $g.TabC.IsEnabled = [bool](& $reachable 4)
  }
  # typewriter: when a page opens, its text types out line by line (about a second, never longer). Text another part of the
  # launcher writes while it types is left alone.
  $script:TypeTimer = $null; $script:TypeItems = @(); $script:TypeIdx = 0; $script:TypeStep = 2
  $typeIn = {
    param($root)
    if ($script:TypeTimer) { $script:TypeTimer.Stop(); foreach ($it in $script:TypeItems) { if ($it.el.Text -eq $it.shown) { $it.el.Text = $it.full } } }
    $items = New-Object System.Collections.ArrayList
    $walk = {
      param($el)
      if ($el -is [System.Windows.Controls.TextBlock]) { if ($el.Visibility -eq 'Visible' -and $el.Text) { [void]$items.Add(@{ el = $el; full = [string]$el.Text; shown = ''; pos = 0 }) }; return }
      if ($el -is [System.Windows.UIElement] -and $el.Visibility -ne 'Visible') { return }
      foreach ($c in [System.Windows.LogicalTreeHelper]::GetChildren($el)) { if ($c -is [System.Windows.DependencyObject]) { & $walk $c } }
    }
    & $walk $root
    if (-not $items.Count) { return }
    $total = 0; foreach ($it in $items) { $total += $it.full.Length }
    $script:TypeStep = [math]::Max(2, [int][math]::Ceiling($total / 50))
    foreach ($it in $items) { $it.el.Text = '' }
    $script:TypeItems = $items; $script:TypeIdx = 0
    $script:TypeTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:TypeTimer.Interval = [TimeSpan]::FromMilliseconds(20)
    $script:TypeTimer.Add_Tick({
      if ($script:TypeIdx -ge $script:TypeItems.Count) { $script:TypeTimer.Stop(); return }
      $it = $script:TypeItems[$script:TypeIdx]
      if ($it.el.Text -ne $it.shown) { $script:TypeIdx++; return }
      $it.pos = [math]::Min($it.full.Length, $it.pos + $script:TypeStep)
      if ($it.pos -ge $it.full.Length) { $it.shown = $it.full; $script:TypeIdx++ } else { $it.shown = $it.full.Substring(0, $it.pos) + '_' }
      $it.el.Text = $it.shown
    })
    $script:TypeTimer.Start()
  }
  $go = {
    param([int]$n)
    if ($n -lt 1) { $n = 1 }; if ($n -gt 4) { $n = 4 }
    if (-not (& $reachable $n)) { return }
    $script:Slide = $n
    $g.Slide1.Visibility = $(if ($n -eq 1) { 'Visible' } else { 'Collapsed' })
    $g.Build.Visibility = $(if ($n -ge 2) { 'Visible' } else { 'Collapsed' })
    $pan = @($g.Slide2, $g.Slide3, $g.Slide4); $til = @($g.TilesA, $g.TilesB, $g.TilesC); $tab = @($g.TabA, $g.TabB, $g.TabC)
    for ($i = 0; $i -lt 3; $i++) {
      $on = ($n -eq $i + 2)
      $v = $(if ($on) { 'Visible' } else { 'Collapsed' })
      $pan[$i].Visibility = $v; $til[$i].Visibility = $v
      $tab[$i].Background = $(if ($on) { '#FFFF55' } else { '#AAAAAA' })   # 3.0: LIBRARY tab same as the others
    }
    & $paintDots
    $g.Next.Visibility = $(if ($n -eq 1) { 'Visible' } else { 'Collapsed' })
    $g.Back.Visibility = $(if ($n -gt 1) { 'Visible' } else { 'Collapsed' })
    $g.Recheck.Visibility = $(if ($n -eq 1) { 'Visible' } else { 'Collapsed' })
    if ($n -eq 3) { & $fillLists; & $render3; & $showMode $script:Mode3 }
    if ($n -eq 4) {
      $g.Upload.IsEnabled = [bool]$script:Ready4
      $g.Slide4Text.Text = "1  Open Unity 2022.3 with your avatar project (HUB).`n2  Open VRChat SDK > Show Control Panel.`n3  Sign in to VRChat yourself. We never see your password.`n4  Builder tab, then Build and Publish yourself.`n5  MY AVATARS shows it on your account."
    }
    if ($n -eq 4) { & $upShow $script:UpStep }
    & $typeIn $(if ($n -eq 1) { $g.Slide1 } else { $pan[$n - 2] })
  }
  $g.Next.Add_Click({ Play-Beep; $script:Skip1 = $true; & $go 2 })
  $g.Back.Add_Click({ Play-Beep; & $go 1 })
  $g.Dot1.Add_MouseLeftButtonUp({ Play-Beep; & $go 1 }); $g.Dot2.Add_MouseLeftButtonUp({ Play-Beep; & $go 2 })
  $g.TabA.Add_Click({ Play-Beep; & $go 2 }); $g.TabB.Add_Click({ Play-Beep; & $go 3 }); $g.TabC.Add_Click({ Play-Beep; & $go 4 })
  $g.Recheck.Add_Click({ Play-Beep; [void](Step-Check); & $render1 })
  # GO installs what is missing; when everything is ready it takes you on to BUILD
  $g.Go.Add_Click({
    Play-Beep
    $keys = @($Tools | Where-Object { -not $script:ToolState[$_.Key] } | ForEach-Object { $_.Key })
    if ($keys.Count) { & $runQueue $keys $true }
    elseif (-not (Test-SdkProject) -and $script:ToolState['Unity']) { $script:SdkAuto = $true; & $sdkFix }   # 3.30: GO also makes the SDK project
    else { $script:Skip1 = $true; & $go 2 }
  })
  # SYNC also CATCHES (2026-11-14): after a Google Drive download the script has a break (the browser saves the zip).
  # SYNC looks in Downloads for zips named like our assets (AVI-/ITE-/WOR- codes, or a store name from the list)
  # and COPIES each into the right WAOV folder. The Downloads file is left alone; a zip already there is skipped.
  $script:CatalogNames = @{}
  $script:Naming = @(@{ prefix = 'AVI'; type = 'avi'; folder = 'WAOV avatars' }, @{ prefix = 'ITE'; type = 'item'; folder = 'WAOV items' }, @{ prefix = 'WOR'; type = 'world'; folder = 'WAOV worlds' })
  $catchDownloads = {
    $dl = Join-Path $env:USERPROFILE 'Downloads'; if (-not (Test-Path $dl)) { return 0 }
    $dirOf = @{ AVI = 'WAOV avatars'; ITE = 'WAOV items'; WOR = 'WAOV worlds'; ITEM = 'WAOV items'; WORLD = 'WAOV worlds' }   # keys are case-insensitive: avi = AVI
    $names = @{}; foreach ($k in @($script:CatalogNames.Keys)) { $names[$k] = $script:CatalogNames[$k] }
    $n = 0
    foreach ($z in Get-ChildItem $dl -Filter '*.zip' -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt (Get-Date).AddDays(-14) }) {
      $base = ($z.BaseName -replace '\s*\(\d+\)$', '')        # Drive adds " (1)" on a second download
      $type = $null
      foreach ($nr in $script:Naming) { if ($base -match ('^' + [regex]::Escape([string]$nr.prefix) + '-')) { $type = [string]$nr.prefix; break } }
      if (-not $type -and $base -match '^(AVI|ITE|WOR)-\d{5}-\d{8}-\d{4}') { $type = $Matches[1] }
      elseif ($names.ContainsKey($base.ToLower())) { $type = $names[$base.ToLower()] }
      if (-not $type) { continue }
      $folder = $dirOf[$type]; foreach ($nr in $script:Naming) { if ($nr.prefix -eq $type -or $nr.type -eq $type) { $folder = [string]$nr.folder } }
      if (-not $folder) { continue }
      $dirOf[$type] = $folder
      $destDir = Join-Path $AssetsRoot $folder; New-Item -ItemType Directory -Force -Path $destDir | Out-Null
      $dest = Join-Path $destDir ($base + '.zip')
      if ((Test-Path $dest) -and ((Get-Item $dest).Length -eq $z.Length)) { continue }
      try { Copy-Item $z.FullName $dest -Force; $n++; Write-Log 'WAOV-I58' "caught $($z.Name) from Downloads into $($dirOf[$type])" }
      catch { Write-Log 'WAOV-E74' "could not copy $($z.Name): $($_.Exception.Message)" }
    }
    return $n
  }
  # 2.8: SYNC is now the Drive list (see SYNC below); catching Downloads moved to LOCAL SYNC with the strict name rule.
  # DOWNLOAD AVATARS + PAIR (2026-11-14). Opens the waov.art store; pairing uses a one-time code, never a password.
  $PairApi = $(if ($PairApiOverride) { $PairApiOverride } else { 'https://waov.art/.netlify/functions/widget-pair' })
  $PairFile = Join-Path $AppRoot 'pair.json'
  # PAIR tile and its message: red "NOT PAIRED" until this PC is paired, green "PAIRED" after
  $paintPair = {
    param([bool]$on, [string]$name)
    $bc = New-Object System.Windows.Media.BrushConverter
    if ($on) {
      $g.Pair.Content = 'PAIRED'; $g.Pair.Background = $bc.ConvertFromString('#55FF55')
      $g.PairCode.Foreground = $bc.ConvertFromString('#55FF55'); $g.PairCode.Text = $(if ($name) { "[v] Paired with $name" } else { '[v] Paired' })
    } else {
      $g.Pair.Content = 'NOT PAIRED'; $g.Pair.Background = $bc.ConvertFromString('#FF5555')
      $g.PairCode.Foreground = $bc.ConvertFromString('#FF5555'); $g.PairCode.Text = 'Not paired'
    }
  }
  $pairName = ''
  if (Test-Path $PairFile) {
    try {
      $pj = Get-Content $PairFile -Raw | ConvertFrom-Json; $pairName = [string]$pj.name
      try {
        $pg = Invoke-RestMethod -Method Post -Uri $PairApi -ContentType 'application/json' -Body (@{ op = 'widget.ping'; token = $pj.token } | ConvertTo-Json) -TimeoutSec 8
        if (-not $pg.paired) { Remove-Item $PairFile -Force }
      } catch { }
    } catch { }
  }
  & $paintPair (Test-Path $PairFile) $pairName
  # 8-bit attention ripple on PAIR every 2 s until paired: 4 stepped colour frames, 120 ms each
  $script:RipFrames = @('#FFFF55','#FFFFFF','#FF9999','#FF5555'); $script:RipI = -1
  $script:RipTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:RipTimer.Interval = [TimeSpan]::FromMilliseconds(120)
  $script:RipTick = 0
  $script:RipTimer.Add_Tick({
    if ($g.Pair.Content -eq 'PAIRED') { $g.Pair.Background = (New-Object System.Windows.Media.BrushConverter).ConvertFromString('#55FF55'); $g.Pair.BorderThickness = 0; $script:RipTimer.Stop(); return }
    $script:RipTick = ($script:RipTick + 1) % 17
    if ($script:RipTick -lt 4) {
      $g.Pair.Background = (New-Object System.Windows.Media.BrushConverter).ConvertFromString($script:RipFrames[$script:RipTick])
    } elseif ($script:RipTick -eq 4) { $g.Pair.Background = (New-Object System.Windows.Media.BrushConverter).ConvertFromString('#FF5555') }
  })
  $script:RipTimer.Start()
  # SEND TO WIDGET ground work (2026-11-14, contract i-install\unpack.txt): GET downloads, UNPACK lays it out for the map step.
  $script:QItem = $null; $script:QZip = $null
  $typeDir = @{ avi = 'WAOV avatars'; item = 'WAOV items'; world = 'WAOV worlds' }
  $checkQueue = {
    if (-not (Test-Path $PairFile)) { return }
    try { $tok = (Get-Content $PairFile -Raw | ConvertFrom-Json).token
      $qr = Invoke-RestMethod -Method Post -Uri $PairApi -ContentType 'application/json' -Body (@{ op = 'widget.queue'; token = $tok } | ConvertTo-Json) -TimeoutSec 10
    } catch { return }
    $next = @($qr.items) | Select-Object -First 1
    if ($next -and (-not $script:QItem -or $script:QItem.sendId -ne $next.sendId)) {
      $script:QItem = $next; $g.Get.Content = "GET $($next.name)"; $g.Get.Visibility = 'Visible'; $g.Unpack.Visibility = 'Collapsed'
      $g.PairCode.Text = "$($next.name) is waiting for you. Click GET."; Write-Log 'WAOV-I53' "queue item $($next.name)"
    }
  }
  function Send-Report([string]$state, [string]$note) {
    try { $tok = (Get-Content $PairFile -Raw | ConvertFrom-Json).token
      Invoke-RestMethod -Method Post -Uri $PairApi -ContentType 'application/json' -Body (@{ op = 'widget.report'; token = $tok; sendId = $script:QItem.sendId; state = $state; note = $note } | ConvertTo-Json) -TimeoutSec 10 | Out-Null } catch { }
  }
  $g.Get.Add_Click({
    Play-Beep; $it = $script:QItem; if (-not $it) { return }
    $dir = Join-Path (Join-Path $AssetsRoot $typeDir[[string]$it.type]) $it.name
    if (Test-Path $dir) { $g.PairCode.Text = "$($it.name) is already here (WAOV-E72)"; Write-Log 'WAOV-E72' "folder exists $dir"; return }
    $tmp = Join-Path $env:TEMP ("waov-" + $it.sendId + ".zip")
    $g.PairCode.Text = "downloading $($it.name)..."
    try { Invoke-WebRequest -Uri $it.url -OutFile $tmp -UseBasicParsing -TimeoutSec 900 } catch { $g.PairCode.Text = 'download failed (WAOV-E73)'; Write-Log 'WAOV-E73' $_.Exception.Message; Send-Report 'failed' 'download'; return }
    Write-Log 'WAOV-I54' "downloaded $($it.name)"
    $h = (Get-FileHash $tmp -Algorithm SHA256).Hash.ToLower()
    if ($h -ne [string]$it.sha256) { Remove-Item $tmp -Force; $g.PairCode.Text = 'file check failed (WAOV-E71)'; Write-Log 'WAOV-E71' "hash $h"; Send-Report 'failed' 'hash'; return }
    Write-Log 'WAOV-I55' 'hash ok'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    Move-Item $tmp (Join-Path $dir ($it.name + '.zip'))
    $script:QZip = $dir; Send-Report 'downloaded' ''
    $g.Get.Visibility = 'Collapsed'; $g.Unpack.Visibility = 'Visible'; $g.PairCode.Text = "[v] $($it.name) downloaded. Click UNPACK."
  })
  $g.Unpack.Add_Click({
    Play-Beep; $it = $script:QItem; $dir = $script:QZip; if (-not $it -or -not $dir) { return }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $outer = Join-Path $dir ($it.name + '.zip'); $stage = Join-Path $dir '_outer'; $asset = Join-Path $dir 'asset'
    try {
      [System.IO.Compression.ZipFile]::ExtractToDirectory($outer, $stage)
      $inner = Get-ChildItem $stage -Filter '*-asset.zip' -Recurse | Select-Object -First 1
      if ($inner) { [System.IO.Compression.ZipFile]::ExtractToDirectory($inner.FullName, $asset) } else { Move-Item $stage $asset; $stage = $null }
      if ($stage) { Remove-Item $stage -Recurse -Force }
      $ij = Get-ChildItem $asset -Filter 'item.json' -Recurse | Select-Object -First 1
      if ($ij) { Copy-Item $ij.FullName (Join-Path $dir 'item.json') }
      $files = @(Get-ChildItem $asset -Recurse -File | ForEach-Object { $_.FullName.Substring($asset.Length + 1) })
      @{ name = $it.name; type = $it.type; sha256 = $it.sha256; at = (Get-Date).ToString('s'); kitVersion = $KitVersion; files = $files } | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $dir 'unpacked.json') -Encoding UTF8
    } catch { $g.PairCode.Text = "unpack failed: $($_.Exception.Message)"; Send-Report 'failed' 'unpack'; return }
    Write-Log 'WAOV-I56' "unpacked $($it.name)"; Send-Report 'unpacked' ''
    $g.Unpack.Visibility = 'Collapsed'; $g.PairCode.Text = "[v] $($it.name) unpacked into $dir"; $script:QItem = $null
    & $syncNow
  })
  # 3.4 ONE LIBRARY: synced Drive rows and store rows share the same AVATARS / ITEMS / WORLDS groups (inside DriveList)
  # 3.33: one badge look for both sync moments (GOOGLE DRIVE above the Drive groups, LOCAL SYNC above the Downloads rows)
  $syncBadge = {
    param($panel, [string]$title, [string]$sub)
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '0,4,0,6'
    $h = New-Object System.Windows.Controls.TextBlock; $h.Text = " $title "; $h.FontWeight = 'Bold'; $h.FontSize = 18; $h.Padding = '10,4'; $h.Foreground = '#000000'; $h.Background = '#55FFFF'; $h.HorizontalAlignment = 'Left'
    [void]$sp.Children.Add($h)
    if ($sub) { $t = New-Object System.Windows.Controls.TextBlock; $t.Text = $sub; $t.FontSize = 13; $t.Foreground = '#8C95A8'; $t.Margin = '2,3,0,0'; [void]$sp.Children.Add($t) }
    [void]$panel.Children.Add($sp)
  }
  $groupPanel = {
    param([string]$tp)
    if (-not $script:DG) {
      $script:DG = @{}
      & $syncBadge $g.DriveList 'GOOGLE DRIVE' 'From the WAOV Drive folder'
      foreach ($pair in @(@('avi','AVATARS'), @('item','ITEMS'), @('world','WORLDS'))) {
        $h = New-Object System.Windows.Controls.TextBlock; $h.Text = " $($pair[1]) "; $h.FontWeight = 'Bold'; $h.FontSize = 18; $h.Padding = '10,4'; $h.Foreground = '#000000'; $h.Background = '#FFFF55'
        $h.HorizontalAlignment = 'Left'; $h.Margin = '0,12,0,6'; [void]$g.DriveList.Children.Add($h)
        $p = New-Object System.Windows.Controls.StackPanel; [void]$g.DriveList.Children.Add($p); $script:DG[$pair[0]] = $p
      }
    }
    if (-not $script:DG[$tp]) { $tp = 'avi' }
    return $script:DG[$tp]
  }
  $typeOf = {
    param([string]$name)
    if ($name -match '^\s*WAOV-([AIW])\s*:') { $code = $Matches[1].ToUpper(); if ($code -eq 'I') { return 'item' }; if ($code -eq 'W') { return 'world' }; return 'avi' }   # 3.7: WAOV-A / WAOV-I / WAOV-W folder codes
    $n = $name.ToLower(); if ($script:CatalogNames[$n]) { return [string]$script:CatalogNames[$n] }
    foreach ($nr in $script:Naming) { if ($name -match ('^' + [regex]::Escape([string]$nr.prefix) + '-')) { return [string]$nr.type } }
    if ($n -match 'world') { return 'world' }; if ($n -match 'item') { return 'item' }
    return 'avi'
  }
  $clearRows = {
    param([string]$tag)
    if ($script:DG) { foreach ($p in @($script:DG.Values)) { foreach ($c in @($p.Children)) { if ([string]$c.Tag -eq $tag -or ($tag -eq 'store' -and [string]$c.Tag -eq 'empty')) { $p.Children.Remove($c) } } } }
  }
  # STORE LIST once paired (2026-11-14): Avatars / Items / Worlds, each row has DOWNLOAD that opens its Google Drive page
  $showCatalog = {
    if (-not (Test-Path $PairFile)) { $g.Catalog.Visibility = 'Collapsed'; return }
    try { $tok = (Get-Content $PairFile -Raw | ConvertFrom-Json).token
      $cr = Invoke-RestMethod -Method Post -Uri $PairApi -ContentType 'application/json' -Body (@{ op = 'widget.catalog'; token = $tok } | ConvertTo-Json) -TimeoutSec 10
    } catch { return }
    & $clearRows 'store'
    $script:CatalogNames = @{}
    if ($cr.naming) { $script:Naming = @($cr.naming) }
    foreach ($tp in 'avi', 'item', 'world') { foreach ($r in @($cr.catalog.$tp)) { if ($r.name) { $script:CatalogNames[([string]$r.name).ToLower()] = $tp }; if ($r.code) { $script:CatalogNames[([string]$r.code).ToLower()] = $tp } } }
    # 3.6: the library shows the Google Drive avatars folder ONLY; store rows are no longer drawn (store names still sort Drive rows into groups)
    foreach ($pair in @()) {
      $gp = & $groupPanel $pair[0]
      $rows = @($cr.catalog.($pair[0]))
      # 3.2: every group and every row has OPEN DOWNLOAD, even while its url has not loaded in yet
      $grpUrl = $(if ($AvatarsLink -match '^https://drive\.google\.com/') { $AvatarsLink } elseif ($DriveLink -match '^https://drive\.google\.com/') { $DriveLink } else { 'https://drive.google.com/drive/search?q=AVI-' })
      if (-not $rows.Count) {
        $line = New-Object System.Windows.Controls.DockPanel; $line.Margin = '0,2,0,2'
        $b = New-Object System.Windows.Controls.Button; $b.Content = 'OPEN DOWNLOAD'; $b.Style = $w.FindResource('Px'); $b.Tag = $grpUrl
        [System.Windows.Controls.DockPanel]::SetDock($b, 'Right')
        $b.Add_Click({ param($sender) Play-Beep; Write-Log 'WAOV-I57' "store group download opened $($sender.Tag)"; Start-Process ([string]$sender.Tag) })
        [void]$line.Children.Add($b)
        $e = New-Object System.Windows.Controls.TextBlock; $e.Text = '  waiting for links'; $e.Foreground = '#AAAAAA'; $e.VerticalAlignment = 'Center'; [void]$line.Children.Add($e)
        $line.Tag = 'empty'; if ($gp.Children.Count -eq 0) { [void]$gp.Children.Add($line) }; continue
      }
      foreach ($r in $rows) {
        $line = New-Object System.Windows.Controls.DockPanel; $line.Margin = '0,2,0,2'
        $q = $(if ($r.code) { [string]$r.code } else { [string]$r.name })
        $u = $(if ($r.page) { [string]$r.page } elseif ($q) { 'https://drive.google.com/drive/search?q=' + [uri]::EscapeDataString($q) } else { $grpUrl })
        $b = New-Object System.Windows.Controls.Button; $b.Content = 'OPEN DOWNLOAD'; $b.Style = $w.FindResource('Px'); $b.Tag = $u
        [System.Windows.Controls.DockPanel]::SetDock($b, 'Right')
        $b.Add_Click({ param($sender) Play-Beep; Write-Log 'WAOV-I57' "store list download opened $($sender.Tag)"; Start-Process ([string]$sender.Tag) })
        [void]$line.Children.Add($b)
        $t = New-Object System.Windows.Controls.TextBlock; $t.Text = "  $($r.name)   $($r.code)"; $t.FontSize = 15; $t.Foreground = '#FFFFFF'; $t.VerticalAlignment = 'Center'; [void]$line.Children.Add($t)
        $line.Tag = 'store'; [void]$gp.Children.Add($line)
      }
    }
    $g.Catalog.Visibility = 'Collapsed'
    $g.SyncWhere.Text = "[v] store synced · $($cr.count) assets"
  }
  & $showCatalog
  $script:QTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:QTimer.Interval = [TimeSpan]::FromSeconds(10)
  $script:QTimer.Add_Tick({ if (-not $script:QItem) { & $checkQueue } }); $script:QTimer.Start(); & $checkQueue
  $g.Download.Add_Click({ Play-Beep; Write-Log 'WAOV-I50' 'open waov store'; Start-Process 'https://waov.art/perk-center#rewards' })
  # 3.0 AUTO OPEN DRIVE: one saved switch in prefs.json; ON opens the avatar Drive folder now and on every start
  $PrefFile = Join-Path $AppRoot 'prefs.json'
  $driveUrl = { if ($AvatarsLink -match '^https://drive\.google\.com/') { $AvatarsLink } elseif ($DriveLink -match '^https://drive\.google\.com/') { $DriveLink } else { '' } }
  $script:DriveAutoOn = $false; if (Test-Path $PrefFile) { try { $script:DriveAutoOn = [bool](Get-Content $PrefFile -Raw | ConvertFrom-Json).driveAuto } catch { } }
  $paintDriveAuto = { $g.DriveAuto.Content = $(if ($script:DriveAutoOn) { 'AUTO OPEN DRIVE · ON' } else { 'AUTO OPEN DRIVE · OFF' }) }
  & $paintDriveAuto
  $g.DriveAuto.Add_Click({
    Play-Beep; $script:DriveAutoOn = -not $script:DriveAutoOn; & $paintDriveAuto
    New-Item -ItemType Directory -Path $AppRoot -Force | Out-Null
    @{ driveAuto = $script:DriveAutoOn } | ConvertTo-Json | Set-Content -Path $PrefFile -Encoding UTF8
    $u = & $driveUrl; if ($script:DriveAutoOn -and $u) { Start-Process $u }
    Write-Log 'WAOV-I51' "auto open drive: $($script:DriveAutoOn)"
  })
  if ($script:DriveAutoOn) { $u = & $driveUrl; if ($u) { Start-Process $u; Write-Log 'WAOV-I51' 'auto open drive on start' } }
  # 3.0 SYNC ALL AVATARS: pair dot, then the Drive list (right panel) and LOCAL SYNC (files zips into the Library)
  $g.SyncDot.Foreground = $(if (Test-Paired) { '#55FF55' } else { '#C9BE6A' })
  $g.SyncAll.Add_Click({
    if (-not (Test-Paired)) { $g.Pair.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Button]::ClickEvent))); return }
    $g.SyncDot.Foreground = '#55FF55'
    $g.Sync.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Button]::ClickEvent)))
    $g.LocalSync.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Button]::ClickEvent)))
  })
  $g.Pair.Add_Click({
    Play-Beep
    try {
      $r = Invoke-RestMethod -Method Post -Uri $PairApi -ContentType 'application/json' -Body (@{ op = 'widget.code'; pcName = $env:COMPUTERNAME } | ConvertTo-Json) -TimeoutSec 15
    } catch { $g.PairCode.Text = 'could not reach waov.art (WAOV-E70)'; Write-Log 'WAOV-E70' "pair code request failed: $($_.Exception.Message)"; return }
    $script:PairReq = $r; $script:PairTicks = 0
    $g.PairCode.Foreground = (New-Object System.Windows.Media.BrushConverter).ConvertFromString('#FFFF55')
    $g.PairCode.Text = "Code $($r.code) · enter it on waov.art"
    Write-Log 'WAOV-I51' 'pair code shown'
    # copy first (SetDataObject with copy = true keeps it on the clipboard even if this window closes), flash the badge, then open the browser
    $copied = Copy-Text ([string]$r.code)
    $g.CopyBadgeText.Text = $(if ($copied) { 'CODE COPIED' } else { 'COPY FAILED' })
    $badge = New-Object System.Windows.Media.Animation.DoubleAnimationUsingKeyFrames
    foreach ($kf in @(@(0, 0), @(0.08, 1), @(0.20, 0), @(0.28, 1), @(1.0, 1), @(1.2, 0))) {
      [void]$badge.KeyFrames.Add((New-Object System.Windows.Media.Animation.DiscreteDoubleKeyFrame($kf[1], [TimeSpan]::FromSeconds($kf[0]))))
    }
    $g.CopyBadge.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $badge)
    Write-Log $(if ($copied) { 'WAOV-I66' } else { 'WAOV-E71' }) $(if ($copied) { 'pair code copied to the clipboard' } else { 'pair code could not be copied' })
    if ($script:OpenTimer) { $script:OpenTimer.Stop() }
    $script:OpenTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:OpenTimer.Interval = [TimeSpan]::FromMilliseconds(1200)
    $script:OpenTimer.Add_Tick({
      $script:OpenTimer.Stop()
      $pairUrl = 'https://waov.art/perk-center#rewards'
      if ($NoBrowser) { Write-Log 'WAOV-I67' "would open $pairUrl"; return }
      $chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
      if ($chrome) { Start-Process $chrome -ArgumentList @('--new-window', $pairUrl) } else { Start-Process $pairUrl }
      Write-Log 'WAOV-I67' 'pair page opened in front'
    })
    $script:OpenTimer.Start()
    if ($script:PairTimer) { $script:PairTimer.Stop() }
    $script:PairTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:PairTimer.Interval = [TimeSpan]::FromSeconds(3)
    $script:PairTimer.Add_Tick({
      $script:PairTicks++
      try {
        $p = Invoke-RestMethod -Method Post -Uri $PairApi -ContentType 'application/json' -Body (@{ op = 'widget.poll'; code = $script:PairReq.code; pollKey = $script:PairReq.pollKey } | ConvertTo-Json) -TimeoutSec 10
        if ($p.status -eq 'paired' -and $p.token) {
          $script:PairTimer.Stop()
          @{ token = $p.token; name = $p.name; at = (Get-Date).ToString('s') } | ConvertTo-Json | Set-Content -Path $PairFile -Encoding UTF8
          & $paintPair $true ([string]$p.name); Play-Beep; & $showCatalog; $g.TwoDown.IsEnabled = $true; & $downReset; & $render1
          Write-Log 'WAOV-I52' 'widget paired with a waov.art account'
        } elseif ($p.status -eq 'expired') { $script:PairTimer.Stop(); & $paintPair $false ''; $g.PairCode.Text = 'Not paired. Code expired, click PAIR again' }
      } catch { }
    })
    $script:PairTimer.Start()
  })
  $g.Mute.Add_Click({
    $script:Muted = -not $script:Muted
    if ($script:Muted) { $g.Mute.Content = 'SOUND ON'; if ($script:Music) { $script:Music.Stop() } } else { $g.Mute.Content = 'MUTE'; Play-Beep }
  })

  # ---------- 2.0 DRIVE RUN: paste a Google Drive link, drive-fetch.py downloads, unzips, files it and makes the feature image ----------
  $FetchPy = Join-Path $Launcher 'drive-fetch.py'
  $StatusFile = Join-Path $AppRoot 'fetch-status.json'
  if ($DriveLink -match '^https://drive\.google\.com/') { $g.LinkHint.Text = 'DOWNLOAD AVATARS opens our Drive folder. Pick your zips, paste the link here, press RUN.' }
  $script:FetchProc = $null; $script:FetchFinished = $false
  $setFetchBar = { param([double]$f) $wd = [math]::Max(0, $g.FetchBox.ActualWidth - 4); $g.FetchFill.Width = [math]::Max(0, [math]::Min(1, $f)) * $wd }
  $fetchFail = { param([string]$msg, [string]$code) $g.FetchText.Text = "$msg ($code)"; $g.FetchText.Foreground = '#FF5555'; Write-Log $code $msg; if ($script:KeepPending) { & $paintKeep $script:KeepPending.row $script:KeepPending.btn $false; $script:KeepPending = $null } }
  # 2.8: the user's real Downloads folder (Windows known folder, can be moved), else %USERPROFILE%\Downloads
  $getDownloads = {
    try { $v = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -ErrorAction Stop).'{374DE290-123F-4565-9164-39C4925E467B}'
      if ($v) { $v = [Environment]::ExpandEnvironmentVariables([string]$v); if (Test-Path $v) { return $v } } } catch { }
    return (Join-Path $env:USERPROFILE 'Downloads')
  }
  # one fetch path for all three: DOWNLOAD ALL (bundle, whole folder), a SYNC row DOWNLOAD (bundle, one folder),
  # and the 2-click DOWNLOAD of a pasted link (full download + unpack, as before)
  $startFetch = {
    param([string]$link, [bool]$bundle, [string]$label)
    if ($script:FetchProc -and -not $script:FetchProc.HasExited) { & $fetchFail 'A download is already running' 'WAOV-E79'; return }
    if ($link -notmatch '^https://drive\.google\.com/[A-Za-z0-9/_\-?=&%.#]+$') { & $fetchFail 'Paste a Google Drive link that starts with https://drive.google.com/' 'WAOV-E75'; return }
    $py = Get-PythonExe
    if (-not $py -or -not (Test-PyLibs $py)) { & $fetchFail 'Python is not ready. Go to 1 CHECKS and press GO' 'WAOV-E76'; return }
    if (-not (Test-Path $FetchPy)) { & $fetchFail 'drive-fetch.py is missing from this kit' 'WAOV-E77'; return }
    New-Item -ItemType Directory -Path $AppRoot -Force | Out-Null
    if (Test-Path $StatusFile) { Remove-Item $StatusFile -Force -ErrorAction SilentlyContinue }
    $g.Run.IsEnabled = $false; $g.ResultBox.Visibility = 'Collapsed'; $g.OpenDl.Visibility = 'Collapsed'; $g.Upload.IsEnabled = $false; $g.UpTile.Visibility = 'Collapsed'; $g.Upload.Content = 'UPLOAD 1/2'; $script:UpArmed = $false
    $g.FetchText.Foreground = '#FFFF55'; $g.FetchText.Text = 'starting ...'; & $setFetchBar 0.02; $script:FetchFinished = $false
    $script:FetchBundle = $bundle
    $argv = @(('"' + $FetchPy + '"'), '--link', ('"' + $link + '"'), '--assets', ('"' + $AssetsRoot + '"'), '--status', ('"' + $StatusFile + '"'), '--kit', $KitVersion)
    if ($bundle) { $argv += @('--bundle', '--out', ('"' + (& $getDownloads) + '"'), '--label', ('"' + $(if ($label) { $label } else { 'WAOV Avatars' }) + '"')) }
    $script:FetchProc = Start-Process -FilePath $py -ArgumentList $argv -PassThru -WindowStyle Hidden
    Write-Log 'WAOV-I60' $(if ($bundle) { "drive download started ($label)" } else { 'drive run started' })
    if ($script:FetchTimer) { $script:FetchTimer.Stop() }
    $script:FetchTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:FetchTimer.Interval = [TimeSpan]::FromMilliseconds(700)
    $script:FetchTimer.Add_Tick({
      $st = $null; if (Test-Path $StatusFile) { try { $st = Get-Content $StatusFile -Raw | ConvertFrom-Json } catch { } }
      if ($st) { & $setFetchBar ([double]$st.pct); $g.FetchText.Text = [string]$st.line }
      $over = ($st -and $st.done) -or $script:FetchProc.HasExited
      if (-not $over) { return }
      $script:FetchTimer.Stop(); $script:FetchFinished = $true; $g.Run.IsEnabled = $true
      if ($script:FetchBundle -and $st -and $st.done -and $st.ok -and $st.bundle) {
        & $setFetchBar 1; $g.FetchText.Foreground = '#55FF55'; $g.FetchText.Text = "$($st.line) · in Downloads. Press LOCAL SYNC to file it."
        $g.OpenDl.Tag = [string]$st.bundle; $g.OpenDl.Visibility = 'Visible'
        Write-Log 'WAOV-I69' "zip saved to Downloads: $($st.bundle)"
      } elseif ($st -and $st.done -and $st.ok -and @($st.items).Count) {
        & $setFetchBar 1
        $it = @($st.items)[0]
        try { $bi = New-Object System.Windows.Media.Imaging.BitmapImage; $bi.BeginInit(); $bi.UriSource = New-Object Uri ([string]$it.feature); $bi.CacheOption = 'OnLoad'; $bi.EndInit(); $g.FeatureImg.Source = $bi } catch { }
        $n = @($st.items).Count
        $g.ResultText.Text = "[v] $n ready · $($it.name)"
        $g.ResultBox.Visibility = 'Visible'; $g.Upload.IsEnabled = $true
        $script:Ready4 = $true; Write-Log 'WAOV-I61' "drive run finished, $n asset(s)"
        & $syncNow; & $paintDots
        try { & $renderLibrary } catch { Write-Log 'WAOV-E78' "library refresh: $($_.Exception.Message)" }   # 3.29: new items show in LIBRARY and UPLOAD PREPARE
      } else {
        $msg = if ($st -and $st.line) { [string]$st.line } else { 'The download did not finish. Check the link is shared with anyone who has it, then press RUN again.' }
        & $fetchFail $msg 'WAOV-E78'
      }
    })
    $script:FetchTimer.Start()
  }
  # DOWNLOAD ALL (2.8, was RUN): every avatar in the WAOV Avatars Drive folder, one zip into Downloads
  # 3.29: DOWNLOAD ALL downloads the whole folder, then unzips and files each item one by one (N of M line), no Downloads bundle
  $g.Run.Add_Click({ Play-Beep; & $startFetch $AvatarsLink $false 'WAOV Avatars' })
  $g.OpenDl.Add_Click({ Play-Beep; $p = [string]$g.OpenDl.Tag; if ($p -and (Test-Path $p)) { Start-Process explorer.exe -ArgumentList ('/select,"' + $p + '"') } })
  $g.LinkBox.Add_TextChanged({ $g.LinkPh.Visibility = $(if ($g.LinkBox.Text) { 'Collapsed' } else { 'Visible' }) })
  # 2-CLICK DOWNLOAD: click 1 arms (sends nothing), click 2 is the go and runs the same RUN as before. Needs a paired PC.
  $g.Links.Text = ''   # 2.8: the REWARDS square does this now
  $g.TwoDown.IsEnabled = (Test-Path $PairFile)
  if (-not $g.TwoDown.IsEnabled) { $g.TwoDown.Content = 'PAIR FIRST' }
  $script:DownArmed = $false; $script:UpArmed = $false
  $downReset = { $script:DownArmed = $false; if ($g.TwoDown.IsEnabled) { $g.TwoDown.Content = 'DOWNLOAD 1/2' } }
  $g.TwoDown.Add_Click({
    Play-Beep
    if (-not $script:DownArmed) {
      $script:DownArmed = $true; $g.TwoDown.Content = 'CONFIRM 2/2'
      if ($script:DownTimer) { $script:DownTimer.Stop() }
      $script:DownTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:DownTimer.Interval = [TimeSpan]::FromSeconds(8)
      $script:DownTimer.Add_Tick({ $script:DownTimer.Stop(); & $downReset }); $script:DownTimer.Start()
      return
    }
    if ($script:DownTimer) { $script:DownTimer.Stop() }
    & $downReset
    if (-not $g.LinkBox.Text.Trim() -and $DriveLink -match '^https://drive\.google\.com/') { $g.LinkBox.Text = $DriveLink }
    Write-Log 'WAOV-I63' '2-click download: second click, downloading the pasted link'
    & $startFetch $g.LinkBox.Text.Trim() $false ''
  })
  # ---------- 2026-11-30 SEE AVATARS: list-avatars.py reads the public Drive folder, tiles fill one by one ----------
  $ListPy = Join-Path $Launcher 'list-avatars.py'
  $AviJson = Join-Path $AppRoot 'avatars-drive.json'
  $addAviTile = { param($a)
    $b = New-Object System.Windows.Controls.Button
    $b.Content = [string]$a.title; $b.Tag = [string]$a.url; $b.Style = $w.FindResource('Px'); $b.FontSize = 14; $b.Margin = '0,0,6,6'; $b.MinWidth = 120; $b.ToolTip = 'Open this avatar on Google Drive'
    $b.Add_Click({ param($sender) Play-Beep; Write-Log 'WAOV-I92' "avatar tile opened $($sender.Content)"; if ([string]$sender.Tag -match '^https://drive\.google\.com/drive/folders/[A-Za-z0-9_-]+$') { Start-Process ([string]$sender.Tag) } })
    $b.Opacity = 0; [void]$g.AviTiles.Children.Add($b); Fade-In $b
  }
  $aviFail = { param([string]$msg, [string]$code) $g.AviNote.Text = "$msg ($code)"; $g.AviNote.Foreground = '#FF5555'; Write-Log $code $msg; $g.SeeAvi.IsEnabled = $true }
  $g.SeeAvi.Add_Click({
    Play-Beep
    if ($AvatarsLink -notmatch '^https://drive\.google\.com/drive/folders/[A-Za-z0-9_-]+$') { & $aviFail 'The avatars folder link is not set in this kit yet' 'WAOV-E94'; return }
    $py = Get-PythonExe
    if (-not $py -or -not (Test-PyLibs $py)) { & $aviFail 'Python is not ready. Run the setup check first' 'WAOV-E90'; return }
    if (-not (Test-Path $ListPy)) { & $aviFail 'list-avatars.py is missing from this kit' 'WAOV-E95'; return }
    New-Item -ItemType Directory -Path $AppRoot -Force | Out-Null
    if (Test-Path $AviJson) { Remove-Item $AviJson -Force -ErrorAction SilentlyContinue }
    $g.SeeAvi.IsEnabled = $false; $g.AviTiles.Children.Clear(); $g.AviNote.Foreground = '#FFFF55'; $g.AviNote.Text = 'reading the WAOV Avatars folder ...'
    $script:AviProc = Start-Process -FilePath $py -ArgumentList @(('"' + $ListPy + '"'), ('"' + $AvatarsLink + '"'), '--out', ('"' + $AviJson + '"')) -PassThru -WindowStyle Hidden
    if ($script:AviTimer) { $script:AviTimer.Stop() }
    $script:AviTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:AviTimer.Interval = [TimeSpan]::FromMilliseconds(400)
    $script:AviQueue = $null
    $script:AviTimer.Add_Tick({
      if ($null -eq $script:AviQueue) {
        if (-not $script:AviProc.HasExited) { return }
        $r = $null; if (Test-Path $AviJson) { try { $r = Get-Content $AviJson -Raw | ConvertFrom-Json } catch { } }
        if (-not $r -or -not $r.ok) { $script:AviTimer.Stop(); & $aviFail 'Could not read the avatars folder. Check it is shared with anyone who has the link' 'WAOV-E92'; return }
        $script:AviQueue = [System.Collections.ArrayList]@($r.avatars)
        $g.AviNote.Foreground = '#FFFFFF'; $g.AviNote.Text = "$($script:AviQueue.Count) avatar(s). Click one to open it."
        Write-Log 'WAOV-I90' "avatars listed: $($script:AviQueue.Count)"
        return
      }
      if ($script:AviQueue.Count -eq 0) { $script:AviTimer.Stop(); $g.SeeAvi.IsEnabled = $true; return }
      & $addAviTile $script:AviQueue[0]; $script:AviQueue.RemoveAt(0)
    })
    $script:AviTimer.Start()
  })
  # ---------- 2.8 SYNC: the WAOV Avatars Drive list fills row by row (OPEN + DOWNLOAD), saved on this PC ----------
  # Rows are matched by Drive folder id: new ones get NEW, ones gone from Drive drop off, an unreachable Drive changes nothing.
  $SyncCache = Join-Path $AppRoot 'sync-list.json'
  $isDriveFolder = { param([string]$u) [bool]($u -match '^https://drive\.google\.com/drive/folders/[A-Za-z0-9_-]+$') }
  $readCache = { if (Test-Path $SyncCache) { try { return @((Get-Content $SyncCache -Raw | ConvertFrom-Json).rows | Where-Object { $_.id }) } catch { } }; return @() }
  $syncNote = { param([string]$msg, [string]$color) $g.AviNote.Text = $msg; $g.AviNote.Foreground = $color }
  # 3.5 KEEP: SYNC on a row saves it into your library; the row turns green and stays green (kept.json, or the asset is already on this PC)
  $KeptFile = Join-Path $AppRoot 'kept.json'
  $script:Kept = @{}; if (Test-Path $KeptFile) { try { $kj = Get-Content $KeptFile -Raw | ConvertFrom-Json; foreach ($p in $kj.PSObject.Properties) { $script:Kept[$p.Name] = $p.Value } } catch { } }
  $saveKept = { try { New-Item -ItemType Directory -Path $AppRoot -Force | Out-Null; [pscustomobject]$script:Kept | ConvertTo-Json | Set-Content -Path $KeptFile -Encoding UTF8 } catch { } }
  $plainTitle = { param([string]$n) return ($n -replace '^\s*WAOV-[AIW]\s*:\s*', '') }
  $keptNow = {
    param($r)
    if ($script:Kept[[string]$r.id]) { return $true }
    if ($null -eq $script:LocalNames) { $script:LocalNames = @{}; foreach ($d in @(Get-ChildItem $AssetsRoot -Directory -ErrorAction SilentlyContinue)) { foreach ($x in @(Get-ChildItem $d.FullName -Directory -ErrorAction SilentlyContinue)) { $script:LocalNames[$x.Name.ToLower()] = $true } } }
    return [bool]($script:LocalNames[([string]$r.name).ToLower()] -or $script:LocalNames[(& $plainTitle ([string]$r.name)).ToLower()])
  }
  $paintKeep = {
    param($row, $btn, [bool]$on)
    # 3.12: only the button turns green KEPT; the row and the name keep their normal look
    $row.Background = '#2A2F3A'
    if ($on) { $btn.Content = 'KEPT'; $btn.Background = '#1F6B3A'; $btn.Foreground = '#E6E9F0'; $btn.IsHitTestVisible = $false } else { $btn.Content = 'SYNC'; $btn.ClearValue([System.Windows.Controls.Control]::BackgroundProperty); $btn.ClearValue([System.Windows.Controls.Control]::ForegroundProperty); $btn.IsHitTestVisible = $true; $btn.IsEnabled = $true }
  }
  # 3.12: one row look for the DOWNLOAD row (scale 1) and its LIBRARY mini copy (smaller scale)
  $rowLook = {
    param($row, $name, $btns, [double]$sc)
    $row.Background = '#2A2F3A'; $name.FontSize = [math]::Round(15 * $sc); $name.Foreground = '#E6E9F0'; $name.VerticalAlignment = 'Center'; $name.TextTrimming = 'CharacterEllipsis'
    foreach ($b in $btns) { $b.Style = $w.FindResource('Px'); $b.FontSize = [math]::Round(15 * $sc); $b.Padding = "$([math]::Round(14 * $sc)),$([math]::Round(6 * $sc))"; $b.VerticalAlignment = 'Center' }
  }
  $addDriveRow = {
    param($r, [bool]$isNew, [bool]$fade)
    $row = New-Object System.Windows.Controls.DockPanel; $row.Margin = '0,2,0,2'; $row.Tag = 'drive'
    $gp = & $groupPanel (& $typeOf ([string]$r.name))
    foreach ($c in @($gp.Children)) { if ([string]$c.Tag -eq 'empty') { $gp.Children.Remove($c) } }
    $dl = New-Object System.Windows.Controls.Button; $dl.Content = 'SYNC'; $dl.Style = $w.FindResource('Px'); $dl.Margin = '6,0,0,0'; $dl.Tag = @{ r = $r; row = $row }; $row.Background = '#2A2F3A'
    $op = New-Object System.Windows.Controls.Button; $op.Content = 'OPEN DOWNLOAD'; $op.Style = $w.FindResource('Px'); $op.Tag = [string]$r.url
    [System.Windows.Controls.DockPanel]::SetDock($dl, 'Right'); [System.Windows.Controls.DockPanel]::SetDock($op, 'Right')
    $op.Add_Click({ param($s) Play-Beep; if (& $isDriveFolder ([string]$s.Tag)) { Write-Log 'WAOV-I92' "sync row opened $($s.Tag)"; Start-Process ([string]$s.Tag) } })
    $dl.Add_Click({ param($s) Play-Beep; $x = $s.Tag.r
      if (& $keptNow $x) { return }
      # 3.8: SYNC only moves the row (title + OPEN DOWNLOAD) into the LIBRARY station. No download runs here.
      $script:Kept[[string]$x.id] = [pscustomobject]@{ name = (& $plainTitle ([string]$x.name)); url = [string]$x.url; type = (& $typeOf ([string]$x.name)); at = (Get-Date).ToString('s') }
      & $saveKept; & $paintKeep $s.Tag.row $s $true; Write-Log 'WAOV-I93' "added to library: $($x.name)" })
    $t = New-Object System.Windows.Controls.TextBlock; & $rowLook $row $t @($dl, $op) 1
    [void]$row.Children.Add($dl); [void]$row.Children.Add($op); & $paintKeep $row $dl (& $keptNow $r)
    $t.Text = (& $plainTitle ([string]$r.name))
    if ($isNew) { $nt = New-Object System.Windows.Controls.TextBlock; $nt.Text = ' NEW'; $nt.Foreground = '#55FF55'; $nt.FontSize = 12; $nt.VerticalAlignment = 'Center'; [System.Windows.Controls.DockPanel]::SetDock($nt, 'Right'); [void]$row.Children.Add($nt) }
    [void]$row.Children.Add($t)
    if ($fade) { $row.Opacity = 0; [void]$gp.Children.Insert(0, $row); Fade-In $row } else { [void]$gp.Children.Insert(0, $row) }
  }
  # 3.10 SYNC ALL: presses SYNC on every Drive row that is not kept yet
  $g.SyncRows.Add_Click({
    Play-Beep; $n = 0
    if ($script:DG) { foreach ($gp in @($script:DG.Values)) { foreach ($row in @($gp.Children)) {
      if ([string]$row.Tag -ne 'drive') { continue }
      foreach ($c in @($row.Children)) { if ($c -is [System.Windows.Controls.Button] -and [string]$c.Content -eq 'SYNC' -and $c.IsEnabled) { $c.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))); $n++ } }
    } } }
    Write-Log 'WAOV-I94' "sync all rows: $n"
    # 3.12: SYNC ALL is the mapping moment, every kept asset lands in its LIBRARY column (WAOV-A AVIS, -I ITEMS, -W WORLDS)
    $per = @{ avi = 0; item = 0; world = 0 }; foreach ($v in @($script:Kept.Values)) { if ($v -is [psobject] -and $per.ContainsKey([string]$v.type)) { $per[[string]$v.type]++ } }
    Write-Log 'WAOV-I95' "library map: avi $($per.avi), item $($per.item), world $($per.world)"
    if ($script:Slide -eq 4 -and $script:Mode3 -eq 'waov') { & $renderLibrary }
    $fa = New-Object System.Windows.Media.Animation.DoubleAnimationUsingKeyFrames
    foreach ($kf in @(@(0, 0), @(0.15, 1), @(0.9, 1), @(1.6, 0))) { [void]$fa.KeyFrames.Add((New-Object System.Windows.Media.Animation.DiscreteDoubleKeyFrame($kf[1], [TimeSpan]::FromSeconds($kf[0])))) }
    $g.Flash.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $fa)
  })
  $drawCache = {
    & $clearRows 'drive'; $script:LocalNames = $null; $rows = @(& $readCache)
    foreach ($r in $rows) { & $addDriveRow $r $false $false }
    if ($rows.Count) { & $syncNote "$($rows.Count) avatars · saved list" '#8C95A8' }
  }
  $g.Sync.Add_Click({
    Play-Beep
    if (-not (& $isDriveFolder $AvatarsLink)) { & $syncNote 'The avatars folder link is not set in this kit yet (WAOV-E94)' '#FF5555'; return }
    $py = Get-PythonExe
    if (-not $py -or -not (Test-PyLibs $py)) { & $syncNote 'Python is not ready. Run 1 CHECKS first (WAOV-E90)' '#FF5555'; return }
    if (-not (Test-Path $ListPy)) { & $syncNote 'list-avatars.py is missing from this kit (WAOV-E95)' '#FF5555'; return }
    New-Item -ItemType Directory -Path $AppRoot -Force | Out-Null
    if (Test-Path $AviJson) { Remove-Item $AviJson -Force -ErrorAction SilentlyContinue }
    $script:SyncOld = @(& $readCache)
    $g.Sync.IsEnabled = $false; & $clearRows 'drive'; $script:LocalNames = $null; & $syncNote 'syncing ...' '#FFFF55'
    $script:SyncProc = Start-Process -FilePath $py -ArgumentList @(('"' + $ListPy + '"'), ('"' + $AvatarsLink + '"'), '--out', ('"' + $AviJson + '"')) -PassThru -WindowStyle Hidden
    if ($script:SyncTimer) { $script:SyncTimer.Stop() }
    $script:SyncTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:SyncTimer.Interval = [TimeSpan]::FromMilliseconds(400)
    $script:SyncQueue = $null
    $script:SyncTimer.Add_Tick({
      if ($null -eq $script:SyncQueue) {
        if (-not $script:SyncProc.HasExited) { return }
        $r = $null; if (Test-Path $AviJson) { try { $r = Get-Content $AviJson -Raw | ConvertFrom-Json } catch { } }
        if (-not $r -or -not $r.ok) {
          $script:SyncTimer.Stop(); $g.Sync.IsEnabled = $true; & $drawCache
          & $syncNote 'Drive not reachable · your saved list is unchanged (WAOV-E92)' '#FF5555'; Write-Log 'WAOV-E92' 'sync: Drive list failed, cache kept'; return
        }
        $old = @{}; foreach ($o in $script:SyncOld) { $old[[string]$o.id] = $o }
        $now = (Get-Date).ToString('s'); $rows = New-Object System.Collections.ArrayList; $seen = @{}; $nNew = 0
        foreach ($a in @($r.avatars)) {
          $id = [string]$a.id; if (-not $id -or $seen[$id]) { continue }; $seen[$id] = $true
          $was = $old[$id]; if (-not $was) { $nNew++ }
          [void]$rows.Add([pscustomobject]@{ id = $id; name = [string]$a.title; url = [string]$a.url; firstSeen = $(if ($was) { [string]$was.firstSeen } else { $now }); isNew = (-not $was) -and ($script:SyncOld.Count -gt 0) })
        }
        $nGone = @($script:SyncOld | Where-Object { -not $seen[[string]$_.id] }).Count
        @{ saved = $now; rows = @($rows | ForEach-Object { [pscustomobject]@{ id = $_.id; name = $_.name; url = $_.url; firstSeen = $_.firstSeen } }) } | ConvertTo-Json -Depth 4 | Set-Content -Path $SyncCache -Encoding UTF8
        $script:SyncStats = "[v] $($rows.Count) avatars · $nNew new · $nGone removed"
        Write-Log 'WAOV-I90' "sync: $($rows.Count) listed, $nNew new, $nGone removed"
        $script:SyncQueue = $rows
        return
      }
      if ($script:SyncQueue.Count -eq 0) { $script:SyncTimer.Stop(); $g.Sync.IsEnabled = $true; & $syncNote $script:SyncStats '#55FF55'; return }
      $x = $script:SyncQueue[0]; $script:SyncQueue.RemoveAt(0); & $addDriveRow $x ([bool]$x.isNew) $true
    })
    $script:SyncTimer.Start()
  })
  & $drawCache

  # ---------- 2.8 LOCAL SYNC: Downloads, last 3 days, strict WAOV names; copy, unzip, file, show the path ----------
  $NameRx = '^(AVI|ITE|WOR)-0[12]([123])00-\d{8}-\d{4}$'
  $typeDigit = @{ AVI = '3'; ITE = '1'; WOR = '2' }
  $folderOf = @{ AVI = 'WAOV avatars'; ITE = 'WAOV items'; WOR = 'WAOV worlds' }
  $kindOf = @{ AVI = 'avi'; ITE = 'item'; WOR = 'world' }
  $testName = { param([string]$base) if ($base -match $NameRx -and $typeDigit[$Matches[1]] -eq $Matches[2]) { return $Matches[1] }; return $null }
  $unpackInto = {
    param([string]$zip, [string]$dir, [string]$name, [string]$kind)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $stage = Join-Path $dir '_outer'; $asset = Join-Path $dir 'asset'
    foreach ($p in @($stage, $asset)) { if (Test-Path $p) { Remove-Item $p -Recurse -Force } }
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $stage)
    $inner = Get-ChildItem $stage -Filter '*-asset.zip' -Recurse | Select-Object -First 1
    if ($inner) { [System.IO.Compression.ZipFile]::ExtractToDirectory($inner.FullName, $asset); Remove-Item $stage -Recurse -Force } else { Move-Item $stage $asset }
    $ij = Get-ChildItem $asset -Filter 'item.json' -Recurse | Select-Object -First 1
    if ($ij) { Copy-Item $ij.FullName (Join-Path $dir 'item.json') -Force }
    $files = @(Get-ChildItem $asset -Recurse -File | ForEach-Object { $_.FullName.Substring($asset.Length + 1) })
    @{ name = $name; type = $kind; sha256 = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower(); at = (Get-Date).ToString('s'); kitVersion = $KitVersion; files = $files; from = 'local sync' } | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $dir 'unpacked.json') -Encoding UTF8
  }
  $addLocalRow = {
    param([string]$title, [string]$note, [string]$color, [string]$path)
    # 3.33: same strip as a GOOGLE DRIVE row: name on the left, OPEN FOLDER + a status chip (like KEPT) on the right
    $row = New-Object System.Windows.Controls.DockPanel; $row.Margin = '0,2,0,2'; $row.Background = '#2A2F3A'; $row.ToolTip = "$note$(if ($path) { "`n$path" })"
    $disp = $title; if ($path) { try { $u = Get-Content (Join-Path $path 'unpacked.json') -Raw | ConvertFrom-Json; if ($u.display) { $disp = [string]$u.display } } catch { } }
    $chip = New-Object System.Windows.Controls.Button; $chip.IsHitTestVisible = $false; $chip.Margin = '6,0,0,0'; $chip.Foreground = '#E6E9F0'
    if ($color -eq '#55FF55') { $chip.Content = 'FILED'; $chip.Background = '#1F6B3A' } elseif ($color -eq '#FF5555') { $chip.Content = 'SKIPPED'; $chip.Background = '#8B2A2A' } else { $chip.Content = 'HERE'; $chip.Background = '#3A4152' }
    $btns = @($chip)
    if ($path) {
      $b = New-Object System.Windows.Controls.Button; $b.Content = 'OPEN FOLDER'; $b.Tag = $path
      $b.Add_Click({ param($s) Play-Beep; if (Test-Path ([string]$s.Tag)) { Start-Process explorer.exe -ArgumentList ('"' + [string]$s.Tag + '"') } })
      $btns = @($b, $chip)
    }
    $t1 = New-Object System.Windows.Controls.TextBlock; $t1.Text = $disp; $t1.Margin = '8,0,0,0'
    & $rowLook $row $t1 $btns 1.0
    $chip.Background = $(if ($color -eq '#55FF55') { '#1F6B3A' } elseif ($color -eq '#FF5555') { '#8B2A2A' } else { '#3A4152' }); $chip.Foreground = '#E6E9F0'
    foreach ($x in @($btns)[($btns.Count - 1)..0]) { [System.Windows.Controls.DockPanel]::SetDock($x, 'Right'); [void]$row.Children.Add($x) }
    [void]$row.Children.Add($t1)
    $row.Opacity = 0; [void]$g.LocalList.Children.Add($row); Fade-In $row
  }
  $g.LocalSync.Add_Click({
    Play-Beep
    if ($script:LsTimer -and $script:LsTimer.IsEnabled) { return }
    $g.LocalSync.IsEnabled = $false; $g.LocalList.Children.Clear()
    & $syncBadge $g.LocalList 'LOCAL SYNC' 'From your Downloads folder · last 3 days'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $dl = & $getDownloads; $cut = (Get-Date).AddDays(-3)
    $q = New-Object System.Collections.ArrayList; $seen = @{}; $script:LsTmp = $null
    foreach ($z in @(Get-ChildItem $dl -Filter '*.zip' -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt $cut } | Sort-Object LastWriteTime -Descending)) {
      $base = ($z.BaseName -replace '\s*\(\d+\)$', '')
      if ($base -like 'WAOV Avatars *') {          # a DOWNLOAD ALL bundle: open it in temp and take the zips inside
        try {
          if (-not $script:LsTmp) { $script:LsTmp = Join-Path $env:TEMP ('waov-ls-' + [guid]::NewGuid().ToString('N')) }
          $bt = Join-Path $script:LsTmp ([string]$q.Count); [System.IO.Compression.ZipFile]::ExtractToDirectory($z.FullName, $bt)
          foreach ($iz in Get-ChildItem $bt -Filter '*.zip' -File -Recurse) {
            $ib = ($iz.BaseName -replace '\s*\(\d+\)$', ''); if ($seen[$ib]) { continue }; $seen[$ib] = $true
            $tp = & $testName $ib; [void]$q.Add(@{ src = $iz.FullName; base = $ib; type = $tp; bad = $(if ($tp) { '' } else { 'name does not match the WAOV rule' }) })
          }
        } catch { [void]$q.Add(@{ src = $z.FullName; base = $z.Name; bad = "could not open the bundle: $($_.Exception.Message)" }) }
        continue
      }
      if ($base -like '*-asset' -or $seen[$base]) { continue }
      $tp = & $testName $base
      if ($tp) { $seen[$base] = $true; [void]$q.Add(@{ src = $z.FullName; base = $base; type = $tp; bad = '' }) }
      elseif ($base -match '^(AVI|ITE|WOR)-') { $seen[$base] = $true; [void]$q.Add(@{ src = $z.FullName; base = $base; bad = 'name does not match the WAOV rule' }) }
    }
    $script:LsQ = $q; $script:LsStats = @{ filed = 0; here = 0; bad = 0 }; $script:LsNew = @{}
    if (-not $q.Count) { & $addLocalRow 'Nothing to file' 'No WAOV zips in Downloads from the last 3 days' '#8C95A8' ''; $g.SyncWhere.Text = '[v] nothing new in Downloads'; $g.LocalSync.IsEnabled = $true; return }
    Write-Log 'WAOV-I58' "local sync: $($q.Count) candidate zip(s) in $dl"
    $script:LsTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:LsTimer.Interval = [TimeSpan]::FromMilliseconds(300)
    $script:LsTimer.Add_Tick({
      if ($script:LsQ.Count -eq 0) {
        $script:LsTimer.Stop()
        if ($script:LsTmp -and (Test-Path $script:LsTmp)) { Remove-Item $script:LsTmp -Recurse -Force -ErrorAction SilentlyContinue }
        $s = $script:LsStats; $g.SyncWhere.Text = "[v] $($s.filed) filed · $($s.here) already here · $($s.bad) skipped"
        if ($s.filed -gt 0) {
          $script:NewTypes = $script:LsNew; $script:WaovPulse = $true
          $lb = New-Object System.Windows.Controls.Button; $lb.Content = 'LINK TO WAOV'; $lb.Style = $w.FindResource('Px'); $lb.FontSize = 14; $lb.Padding = '0,6'; $lb.Margin = '0,4,0,0'
          $lb.Add_Click({ Play-Beep; & $go 3 }); [void]$g.LocalList.Children.Add($lb)
        }
        & $syncNow; $g.LocalSync.IsEnabled = $true; return
      }
      $x = $script:LsQ[0]; $script:LsQ.RemoveAt(0)
      if ($x.bad) { $script:LsStats.bad++; & $addLocalRow $x.base "skipped · $($x.bad)" '#FF5555' ''; return }
      $dir = Join-Path (Join-Path $AssetsRoot $folderOf[$x.type]) $x.base
      if (Test-Path (Join-Path $dir 'unpacked.json')) { $script:LsStats.here++; & $addLocalRow $x.base 'already here' '#8C95A8' $dir; return }
      try {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        $zip = Join-Path $dir ($x.base + '.zip'); Copy-Item $x.src $zip -Force
        & $unpackInto $zip $dir $x.base $kindOf[$x.type]
        $script:LsStats.filed++; $script:LsNew[$kindOf[$x.type]] = $true; $script:NewNames[$x.base] = $true
        & $addLocalRow $x.base '[v] filed and unzipped' '#55FF55' $dir; Write-Log 'WAOV-I56' "local sync filed $($x.base)"
      } catch {
        $script:LsStats.bad++; & $addLocalRow $x.base "still zipped · could not unzip: $($_.Exception.Message). Unzip it by hand." '#FF5555' $dir
        Write-Log 'WAOV-E84' "local sync unzip failed $($x.base): $($_.Exception.Message)"
      }
    })
    $script:LsTimer.Start()
  })

  # ---------- 2.8 MAP page: MY AVI, MY UPLOADS, WAOV (AVATARS | WORLDS | ITEMS), MAP (AVATARS | MAP | ITEMS) ----------
  $script:Mode3 = 'waov'; $script:Slider3 = 1; $script:MapSel = @{ avi = $null; item = $null }; $script:NewNames = @{}; $script:NewTypes = $null
  $script:WaovPulse = $false; $script:MapOpened = $false; $script:VrcCache = @{}; $script:Checks = @()
  $kindDir = @{ avi = 'WAOV avatars'; item = 'WAOV items'; world = 'WAOV worlds' }
  $listAssets = {
    param([string]$kind)
    $dir = Join-Path $AssetsRoot $kindDir[$kind]; $out = @()
    foreach ($d in @(Get-ChildItem $dir -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path (Join-Path $_.FullName 'unpacked.json') })) {
      $when = $d.LastWriteTime; $disp = ''; try { $u = Get-Content (Join-Path $d.FullName 'unpacked.json') -Raw | ConvertFrom-Json; if ($u.at) { $when = [datetime]$u.at }; if ($u.display) { $disp = [string]$u.display } } catch { }
      $out += [pscustomobject]@{ name = $d.Name; path = $d.FullName; when = $when; kind = $kind; display = $disp }
    }
    return @($out | Sort-Object when -Descending)
  }
  # uploaded to VRChat yet? the VRChat SDK writes the avatar id (avtr_...) or world id (wrld_...) into the scene or prefab on the first upload
  $vrcUploaded = {
    param([string]$path, [string]$kind)
    if ($script:VrcCache.ContainsKey($path)) { return $script:VrcCache[$path] }
    if (-not $path -or $path -match '^[a-z]+://' -or -not (Test-Path -LiteralPath $path)) { return $false }   # 3.20: a Drive row (web link) is never uploaded yet
    $pat = $(if ($kind -eq 'world') { 'blueprintId: wrld_' } else { 'blueprintId: avtr_' })
    $root = $(if (Test-Path (Join-Path $path 'Assets')) { Join-Path $path 'Assets' } else { $path })
    $hit = Get-ChildItem $root -Recurse -Depth 8 -File -Include '*.prefab', '*.unity' -ErrorAction SilentlyContinue | Select-Object -First 400 | Select-String -SimpleMatch $pat -List -ErrorAction SilentlyContinue | Select-Object -First 1
    $script:VrcCache[$path] = [bool]$hit; return [bool]$hit
  }
  $addTile3 = {
    param($a, [string]$kind, [bool]$pick, $into = $null)
    $b = New-Object System.Windows.Controls.Border; $b.Background = '#13204A'; $b.BorderBrush = '#2A6F80'; $b.BorderThickness = [System.Windows.Thickness]1; $b.Padding = '8,6,8,6'; $b.Margin = '0,0,0,6'
    $dp = New-Object System.Windows.Controls.DockPanel
    if ($pick) {
      $cb = New-Object System.Windows.Controls.CheckBox; $cb.VerticalAlignment = 'Center'; $cb.Margin = '8,0,0,0'; $cb.Tag = @{ a = $a; kind = $kind }
      $cb.IsChecked = [bool]($script:MapSel[$kind] -and $script:MapSel[$kind].path -eq $a.path)
      $cb.Add_Checked({ param($s)
        $k = $s.Tag.kind; $script:MapSel[$k] = $s.Tag.a
        foreach ($o in $script:Checks) { if ($o -ne $s -and $o.Tag.kind -eq $k -and $o.IsChecked) { $o.IsChecked = $false } }
        Play-Beep; & $paintPicks })
      $cb.Add_Unchecked({ param($s) $k = $s.Tag.kind; if ($script:MapSel[$k] -and $script:MapSel[$k].path -eq $s.Tag.a.path) { $script:MapSel[$k] = $null }; & $paintPicks })
      $script:Checks += $cb; [System.Windows.Controls.DockPanel]::SetDock($cb, 'Right'); [void]$dp.Children.Add($cb)
    } else {
      $ob = New-Object System.Windows.Controls.Button; $ob.Content = 'OPEN'; $ob.Style = $w.FindResource('Px'); $ob.FontSize = 12; $ob.Padding = '6,2'; $ob.Margin = '6,0,0,0'; $ob.Tag = [string]$a.path; $ob.VerticalAlignment = 'Center'
      $ob.Add_Click({ param($s) Play-Beep; if (Test-Path ([string]$s.Tag)) { Start-Process explorer.exe -ArgumentList ('"' + [string]$s.Tag + '"') } })
      [System.Windows.Controls.DockPanel]::SetDock($ob, 'Right'); [void]$dp.Children.Add($ob)
      if ($kind -eq 'item' -and $into) {   # 3.0: the old MAP flow starts from an item row
        $mb = New-Object System.Windows.Controls.Button; $mb.Content = 'MATCH'; $mb.Style = $w.FindResource('Px'); $mb.FontSize = 12; $mb.Padding = '6,2'; $mb.Margin = '4,0,0,0'; $mb.Tag = $a; $mb.VerticalAlignment = 'Center'
        $mb.Add_Click({ param($s) Play-Beep; $script:MapSel.item = $s.Tag; & $showMode 'map' })
        [System.Windows.Controls.DockPanel]::SetDock($mb, 'Right'); [void]$dp.Children.Add($mb)
      }
    }
    $sp = New-Object System.Windows.Controls.StackPanel
    $t1 = New-Object System.Windows.Controls.TextBlock; $t1.Text = $(if ($a.display) { [string]$a.display } else { [string]$a.name }); $t1.ToolTip = [string]$a.name; $t1.FontSize = 15; $t1.Foreground = '#E6E9F0'; $t1.TextTrimming = 'CharacterEllipsis'
    $l1 = New-Object System.Windows.Controls.StackPanel; $l1.Orientation = 'Horizontal'; [void]$l1.Children.Add($t1)
    if ($script:NewNames[[string]$a.name]) { $nt = New-Object System.Windows.Controls.TextBlock; $nt.Text = '  NEW'; $nt.Foreground = '#55FF55'; $nt.FontSize = 12; $nt.VerticalAlignment = 'Center'; [void]$l1.Children.Add($nt) }
    [void]$sp.Children.Add($l1)
    $t2 = New-Object System.Windows.Controls.TextBlock; $t2.FontSize = 13; $t2.Foreground = '#8C95A8'
    $lead = $(if ($kind -eq 'mine') { 'added' } else { 'downloaded' })
    $t2.Text = "$lead $($a.when.ToString('MM/dd'))"
    if ($kind -ne 'item') {
      $up = & $vrcUploaded ([string]$a.path) $(if ($kind -eq 'world') { 'world' } else { 'avi' })
      $vr = New-Object System.Windows.Controls.TextBlock; $vr.FontSize = 13; $vr.Text = $(if ($up) { '  ·  VRChat: uploaded' } else { '  ·  VRChat: not yet' }); $vr.Foreground = $(if ($up) { '#55FF55' } else { '#C9BE6A' })
    }
    $l2 = New-Object System.Windows.Controls.StackPanel; $l2.Orientation = 'Horizontal'; [void]$l2.Children.Add($t2); if ($kind -ne 'item') { [void]$l2.Children.Add($vr) }
    [void]$sp.Children.Add($l2); [void]$dp.Children.Add($sp); $b.Child = $dp
    $b.Opacity = 0; if ($into) { [void]$into.Children.Add($b) } else { [void]$g.Browse.Children.Add($b) }; Fade-In $b
  }
  # 3.0 LIBRARY: one even directory, three columns WORLDS | ITEMS | AVIS, every row the same size
  # 3.15: one grid builder; LIBRARY uses it, and the UPLOAD PREPARE stair mirrors it ($pick adds the upload tick)
  $buildLibraryGrid = {
    param($target, [bool]$pick)
    $grid = New-Object System.Windows.Controls.Grid
    foreach ($k in 0..2) { $cd = New-Object System.Windows.Controls.ColumnDefinition; $cd.Width = '*'; [void]$grid.ColumnDefinitions.Add($cd) }
    $cols = @(@('WORLDS', 'world'), @('ITEMS', 'item'), @('AVIS', 'avi'))
    for ($k = 0; $k -lt 3; $k++) {
      $col = New-Object System.Windows.Controls.StackPanel; $col.Margin = $(if ($k -eq 0) { '0,0,4,0' } elseif ($k -eq 2) { '4,0,0,0' } else { '4,0,4,0' })
      $list = @(& $listAssets $cols[$k][1])
      # 3.8: rows added with SYNC on the DOWNLOAD tab (kept.json) sit here with their OPEN DOWNLOAD button
      $keptRows = @(foreach ($kv in @($script:Kept.GetEnumerator())) { $v = $kv.Value; if ($v -is [psobject] -and $v.url -and [string]$v.type -eq $cols[$k][1]) { $v } })
      # 3.32: ONE row per avatar. When the avatar is on this PC (its Drive folder name is in unpacked.json), only the local row shows
      $here = @{}; foreach ($a in $list) { foreach ($nm in @([string]$a.name, [string]$a.display)) { if ($nm) { $here[$nm.ToLower()] = $true } } }
      $keptRows = @($keptRows | Where-Object { -not $here[([string]$_.name).ToLower()] })
      $h = New-Object System.Windows.Controls.TextBlock; $h.Text = "$($cols[$k][0])  $($list.Count + $keptRows.Count)"; $h.FontSize = 14; $h.FontWeight = 'Bold'; $h.Foreground = '#FFFF55'; $h.Margin = '0,0,0,6'
      [void]$col.Children.Add($h)
      $localNames = @{}; foreach ($a in $list) { $localNames[([string]$a.name).ToLower()] = $true }
      foreach ($v in $keptRows) {
        # 3.11: a kept row is the DOWNLOAD row in miniature: name + OPEN DOWNLOAD on the green strip, nothing else
        # 3.12: same row as DOWNLOAD (same $rowLook), scaled to 0.72: green KEPT + OPEN DOWNLOAD + name
        $kd = New-Object System.Windows.Controls.DockPanel; $kd.Margin = '0,0,0,3'
        # 3.14: LIBRARY row = name (cut with ... when long) + OPEN; no KEPT here, every LIBRARY row is kept
        $ko = New-Object System.Windows.Controls.Button; $ko.Content = 'OPEN'; $ko.Tag = [string]$v.url
        $kt = New-Object System.Windows.Controls.TextBlock; $kt.Text = [string]$v.name; $kt.ToolTip = [string]$v.name
        & $rowLook $kd $kt @($ko) 0.72; $ko.Margin = '4,0,0,0'; $kd.LastChildFill = $true
        if ($pick) { & $makeSelect $ko ([pscustomobject]@{ name = [string]$v.name; path = [string]$v.url; when = (Get-Date); kind = [string]$v.type }) }
        else { $ko.Add_Click({ param($s) Play-Beep; if (& $isDriveFolder ([string]$s.Tag)) { Start-Process ([string]$s.Tag) } }) }
        [System.Windows.Controls.DockPanel]::SetDock($ko, 'Right'); [void]$kd.Children.Add($ko)
        [void]$kd.Children.Add($kt); [void]$col.Children.Add($kd)
      }
      if (-not $list.Count -and -not $keptRows.Count) { $e = New-Object System.Windows.Controls.TextBlock; $e.Text = 'none yet'; $e.FontSize = 13; $e.Foreground = '#8C95A8'; [void]$col.Children.Add($e) }
      $keptNames = @{}; foreach ($v in $keptRows) { $keptNames[([string]$v.name).ToLower()] = $true }
      foreach ($a in $list) { if ($keptNames[([string]$a.name).ToLower()]) { continue }; & $addTile3 $a $cols[$k][1] $false $col
        if ($pick) { & $tileSelect $col.Children[$col.Children.Count - 1] $a $cols[$k][1] } }
      [System.Windows.Controls.Grid]::SetColumn($col, $k); [void]$grid.Children.Add($col)
    }
    [void]$target.Children.Add($grid)
  }
  $renderLibrary = {
    $g.SlTabs.Visibility = 'Collapsed'; $g.BrowseScroll.Visibility = 'Visible'; $g.MapView.Visibility = 'Collapsed'
    $g.Browse.Children.Clear(); $script:Checks = @()
    & $buildLibraryGrid $g.Browse $false
  }
  $tabSet = @{ waov = @(@('AVATARS', 'avi'), @('WORLDS', 'world'), @('ITEMS', 'item')); map = @(@('AVATARS', 'avi'), @('MAP', 'map'), @('ITEMS', 'item')) }
  $paintPicks = {
    $onMap = ($script:Mode3 -eq 'map'); $both = [bool]($script:MapSel.avi -and $script:MapSel.item)
    $g.Sl1B.BorderBrush = $(if ($onMap -and $script:MapSel.avi) { '#55FF55' } else { 'Transparent' })
    $g.Sl3B.BorderBrush = $(if ($onMap -and $script:MapSel.item) { '#55FF55' } else { 'Transparent' })
    if (-not $both) { $script:MapOpened = $false }
    $g.GoMap.IsEnabled = $both
  }
  $renderMapView = {
    $a = $script:MapSel.avi; $it = $script:MapSel.item
    $g.PickAvi.Text = $(if ($a) { "AVATAR  ·  $($a.name)  ·  $($a.when.ToString('MM/dd'))" } else { 'AVATAR  ·  tick one in AVATARS' })
    $g.PickItem.Text = $(if ($it) { "ITEM  ·  $($it.name)  ·  $($it.when.ToString('MM/dd'))" } else { 'ITEM  ·  tick one in ITEMS' })
    $g.PartPick.Items.Clear(); $script:Parts = @(Get-BodyParts); foreach ($p in $script:Parts) { [void]$g.PartPick.Items.Add($p.label) }
    if ($it) { try { $bone = [string](Get-Content (Join-Path $it.path 'item.json') -Raw | ConvertFrom-Json).bone; for ($k = 0; $k -lt $script:Parts.Count; $k++) { if ($script:Parts[$k].role -eq $bone) { $g.PartPick.SelectedIndex = $k } } } catch { } }
    $g.MapNote.Text = ''; & $paintPicks
  }
  $showSlider = {
    param([int]$i)
    $script:Slider3 = $i; $set = $tabSet[$script:Mode3]; $btns = @($g.Sl1, $g.Sl2, $g.Sl3)
    for ($k = 0; $k -lt 3; $k++) { $btns[$k].Content = $set[$k][0]; $btns[$k].Background = $(if ($k -eq $i - 1) { '#FFFF55' } else { '#AAAAAA' }) }
    $what = $set[$i - 1][1]
    if ($what -eq 'map') { $g.BrowseScroll.Visibility = 'Collapsed'; $g.MapView.Visibility = 'Visible'; & $renderMapView; return }
    $g.BrowseScroll.Visibility = 'Visible'; $g.MapView.Visibility = 'Collapsed'; $g.Browse.Children.Clear(); $script:Checks = @()
    $list = @(& $listAssets $what)
    if (-not $list.Count) {
      $e = New-Object System.Windows.Controls.TextBlock; $e.FontSize = 13; $e.Foreground = '#8C95A8'; $e.TextWrapping = 'Wrap'
      $e.Text = "No WAOV $($set[$i - 1][0].ToLower()) yet · SYNC ALL AVATARS on the DOWNLOAD tab"; [void]$g.Browse.Children.Add($e); return
    }
    foreach ($a in $list) { & $addTile3 $a $what ($script:Mode3 -eq 'map' -and $what -ne 'world') }
  }
  $showMode = {
    param([string]$m)
    $script:Mode3 = $m; $mine = ($m -eq 'mine')
    $g.SlTabs.Visibility = $(if ($mine) { 'Collapsed' } else { 'Visible' }); $g.AddMine.Visibility = $(if ($mine) { 'Visible' } else { 'Collapsed' })
    & $paintPicks
    if ($mine) {
      $g.BrowseScroll.Visibility = 'Visible'; $g.MapView.Visibility = 'Collapsed'; $g.Browse.Children.Clear(); $script:Checks = @()
      $own = @(Get-AvatarChoices)
      if (-not $own.Count) { $e = New-Object System.Windows.Controls.TextBlock; $e.Text = 'No avatars of your own yet · + ADD MY AVATAR'; $e.FontSize = 13; $e.Foreground = '#8C95A8'; [void]$g.Browse.Children.Add($e); return }
      foreach ($o in $own) { $when = $(try { (Get-Item ([string]$o.path) -ErrorAction Stop).LastWriteTime } catch { Get-Date }); & $addTile3 ([pscustomobject]@{ name = $o.name; path = $o.path; when = $when }) 'mine' $false }
      return
    }
    if ($m -eq 'waov') { & $renderLibrary; return }
    $start = 1
    if ($m -eq 'map' -and $script:MapSel.avi -and $script:MapSel.item) { $start = 2 }
    if ($m -eq 'waov' -and $script:NewTypes -and -not $script:NewTypes.avi) { if ($script:NewTypes.world) { $start = 2 } elseif ($script:NewTypes.item) { $start = 3 } }
    & $showSlider $start
  }
  $g.Sl1.Add_Click({ Play-Beep; & $showSlider 1 }); $g.Sl2.Add_Click({ Play-Beep; & $showSlider 2 }); $g.Sl3.Add_Click({ Play-Beep; & $showSlider 3 })
  $g.WaovBtn.Add_Click({ Play-Beep; $script:WaovPulse = $false; & $showMode 'waov'; $script:NewTypes = $null })
  $g.MapGo.Add_Click({ Play-Beep; if ($script:MapSel.avi -and $script:MapSel.item) { $script:MapOpened = $true }; & $showMode 'map' })
  $g.MyUp.Add_Click({ Play-Beep; & $showMode 'mine' })
  $g.AddMine.Add_Click({
    Play-Beep
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.Description = 'Pick your avatar''s Unity project folder (the one with Assets and Packages inside)'
    if ($d.ShowDialog() -eq 'OK') { Save-Avatar $d.SelectedPath; & $showMode 'mine' }
  })
  $g.GoMap.Add_Click({
    Play-Beep
    Write-Log 'WAOV-I97' "map GO: $($script:MapSel.avi.name) + $($script:MapSel.item.name) on $($g.PartPick.SelectedItem)"
    $g.MapNote.Foreground = '#55FF55'; $g.MapNote.Text = 'ready · mapping comes next'
  })
  # pulses: WAOV blinks green while LOCAL SYNC has filed something new; MAP breathes soft yellow once 1 avatar + 1 item are ticked
  $script:PulseT = 0.0; $script:WaovLit = $false; $script:MapLit = $false
  $script:PulseTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:PulseTimer.Interval = [TimeSpan]::FromMilliseconds(60)
  $script:PulseTimer.Add_Tick({
    $script:PulseT += 0.06
    if ($script:WaovPulse) { $script:WaovLit = $true; $g.WaovBtn.Background = $(if (([math]::Floor($script:PulseT / 0.6) % 2) -eq 0) { '#55FF55' } else { '#AAAAAA' }) }
    elseif ($script:WaovLit) { $script:WaovLit = $false; $g.WaovBtn.Background = '#AAAAAA' }
    if ($script:MapSel.avi -and $script:MapSel.item -and -not $script:MapOpened) {
      $script:MapLit = $true; $k = (1 - [math]::Cos($script:PulseT * 2 * [math]::PI / 1.6)) / 2
      $g.MapGo.Background = ('#{0:X2}{1:X2}{2:X2}' -f [int](0xAA + (0xE8 - 0xAA) * $k), [int](0xAA + (0xD8 - 0xAA) * $k), [int](0xAA + (0x70 - 0xAA) * $k))
    } elseif ($script:MapLit) { $script:MapLit = $false; $g.MapGo.Background = '#AAAAAA' }
  })
  $script:PulseTimer.Start()

  # ---------- 2.9 UPLOAD page: PREPARE -> SIGN IN -> FINAL CHECK -> SEE IT (the VRChat sign in is always the user's own) ----------
  $script:SendPick = $null; $script:UpDone = @{ 1 = $false; 2 = $false; 3 = $false; 4 = $false }; $script:UpStep = 1; $script:UpSlider = 1; $script:UpChecks = @()
  $upKinds = @(@('AVATARS', 'avi'), @('WORLDS', 'world'), @('ITEMS', 'item'))
  $vrcPage = @{ avi = 'https://vrchat.com/home/avatars'; world = 'https://vrchat.com/home/content/worlds'; item = 'https://vrchat.com/home/inventory' }
  $openChrome = {
    param([string]$url)
    if ($NoBrowser) { Write-Log 'WAOV-I67' "would open $url"; return }
    $chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($chrome) { Start-Process $chrome -ArgumentList @('--new-window', $url) } else { Start-Process $url }
  }
  $upPaint = {
    $sq = @($g.UpPrep, $g.UpSign, $g.UpFinal, $g.UpSee); $ok = @($g.UpPrepOk, $g.UpSignOk, $g.UpFinalOk, $g.UpSeeOk)
    for ($k = 0; $k -lt 4; $k++) {
      $ok[$k].Visibility = $(if ($script:UpDone[$k + 1]) { 'Visible' } else { 'Collapsed' })
      $sq[$k].Background = $(if ($script:UpStep -eq $k + 1) { '#FFFF55' } else { '#AAAAAA' })
    }
  }
  $upText = { param([string]$s, [string]$c, [int]$size) $x = New-Object System.Windows.Controls.TextBlock; $x.Text = $s; $x.Foreground = $c; $x.FontSize = $size; $x.TextWrapping = 'Wrap'; $x.Margin = '0,0,0,6'; [void]$g.UpBody.Children.Add($x) }
  $upBtn = { param([string]$label) $b = New-Object System.Windows.Controls.Button; $b.Content = $label; $b.Style = $w.FindResource('Px'); $b.FontSize = 14; $b.Padding = '0,6'; $b.Margin = '0,6,0,6'; [void]$g.UpBody.Children.Add($b); return $b }
  $upList = {
    $g.UpBody.Children.Clear(); $script:UpChecks = @(); $btns = @($g.U1, $g.U2, $g.U3)
    for ($k = 0; $k -lt 3; $k++) { $btns[$k].Content = $upKinds[$k][0]; $btns[$k].Background = $(if ($k -eq $script:UpSlider - 1) { '#FFFF55' } else { '#AAAAAA' }) }
    $kind = $upKinds[$script:UpSlider - 1][1]; $list = @(& $listAssets $kind)
    if (-not $list.Count) { & $upText "No WAOV $($upKinds[$script:UpSlider - 1][0].ToLower()) yet · SYNC ALL AVATARS on the DOWNLOAD tab" '#8C95A8' 13; return }
    foreach ($a in $list) {
      $b = New-Object System.Windows.Controls.Border; $b.Background = '#13204A'; $b.BorderBrush = '#2A6F80'; $b.BorderThickness = [System.Windows.Thickness]1; $b.Padding = '8,6,8,6'; $b.Margin = '0,0,0,6'
      $dp = New-Object System.Windows.Controls.DockPanel
      $cb = New-Object System.Windows.Controls.CheckBox; $cb.VerticalAlignment = 'Center'; $cb.Margin = '8,0,0,0'; $cb.Tag = [pscustomobject]@{ name = $a.name; path = $a.path; when = $a.when; kind = $kind }
      $cb.IsChecked = [bool]($script:SendPick -and $script:SendPick.path -eq $a.path)
      $cb.Add_Checked({ param($s)
        $changed = -not ($script:SendPick -and $script:SendPick.path -eq $s.Tag.path)
        $script:SendPick = $s.Tag; foreach ($o in $script:UpChecks) { if ($o -ne $s -and $o.IsChecked) { $o.IsChecked = $false } }
        if ($changed) { $script:UpDone[2] = $false; $script:UpDone[3] = $false; $script:UpDone[4] = $false }
        $script:UpDone[1] = $true; Play-Beep; Write-Log 'WAOV-I70' "upload pick: $($s.Tag.kind) $($s.Tag.name)"; & $upShow 2 })
      $cb.Add_Unchecked({ param($s) if ($script:SendPick -and $script:SendPick.path -eq $s.Tag.path) { $script:SendPick = $null; $script:UpDone[1] = $false; & $upPaint } })
      $script:UpChecks += $cb; [System.Windows.Controls.DockPanel]::SetDock($cb, 'Right'); [void]$dp.Children.Add($cb)
      $sp = New-Object System.Windows.Controls.StackPanel
      $t1 = New-Object System.Windows.Controls.TextBlock; $t1.Text = $(if ($a.display) { [string]$a.display } else { [string]$a.name }); $t1.ToolTip = [string]$a.name; $t1.FontSize = 15; $t1.Foreground = '#E6E9F0'; $t1.TextTrimming = 'CharacterEllipsis'; [void]$sp.Children.Add($t1)
      $l2 = New-Object System.Windows.Controls.StackPanel; $l2.Orientation = 'Horizontal'
      $t2 = New-Object System.Windows.Controls.TextBlock; $t2.Text = "downloaded $($a.when.ToString('MM/dd'))"; $t2.FontSize = 13; $t2.Foreground = '#8C95A8'; [void]$l2.Children.Add($t2)
      if ($kind -ne 'item') { $up = & $vrcUploaded ([string]$a.path) $kind; $vr = New-Object System.Windows.Controls.TextBlock; $vr.FontSize = 13; $vr.Text = $(if ($up) { '  ·  VRChat: uploaded' } else { '  ·  VRChat: not yet' }); $vr.Foreground = $(if ($up) { '#55FF55' } else { '#C9BE6A' }); [void]$l2.Children.Add($vr) }
      [void]$sp.Children.Add($l2); [void]$dp.Children.Add($sp); $b.Child = $dp
      $b.Opacity = 0; [void]$g.UpBody.Children.Add($b); Fade-In $b
    }
  }
  # 3.16: SELECT is the true pick. It sets $script:SendPick (name, path, kind) that every later stair works on
  $makeSelect = {
    param($btn, $item)
    $btn.Content = 'SELECT'; $btn.Tag = $item
    if ($script:SendPick -and $script:SendPick.path -eq $item.path) { $btn.Background = '#FFFF55' }
    $script:UpChecks += $btn
    $btn.Add_Click({ param($s)
      $it = $s.Tag; $changed = -not ($script:SendPick -and $script:SendPick.path -eq $it.path)
      $script:SendPick = $it; foreach ($o in $script:UpChecks) { $o.ClearValue([System.Windows.Controls.Control]::BackgroundProperty) }; $s.Background = '#FFFF55'
      if ($changed) { $script:UpDone[2] = $false; $script:UpDone[3] = $false; $script:UpDone[4] = $false }
      $script:UpDone[1] = $false; Play-Beep; Write-Log 'WAOV-I70' "upload select: $($it.kind) $($it.name)"; & $showLock })
  }
  $tileSelect = {
    param($tile, $a, [string]$kind)
    $dp = $tile.Child; $old = @($dp.Children | Where-Object { $_ -is [System.Windows.Controls.Button] -and [string]$_.Content -eq 'OPEN' })[0]
    $sb = New-Object System.Windows.Controls.Button; $sb.Style = $w.FindResource('Px'); $sb.FontSize = 12; $sb.Padding = '6,2'; $sb.Margin = '6,0,0,0'; $sb.VerticalAlignment = 'Center'
    & $makeSelect $sb ([pscustomobject]@{ name = $a.name; path = $a.path; when = $a.when; kind = $kind })
    $i = $(if ($old) { $dp.Children.IndexOf($old) } else { 0 }); if ($old) { $dp.Children.Remove($old) }
    [System.Windows.Controls.DockPanel]::SetDock($sb, 'Right'); [void]$dp.Children.Insert($i, $sb)
  }
  # ---------- 3.17 SIGN IN HERE: Unity loads in the background, the SDK login comes to the front when ready ----------
  $script:SignPct = 0; $script:SignStage = @{}; $script:SignT0 = $null; $script:SignFront = $false; $script:SignTimer = $null
  $signStages = @(@('helper', 10, 'helper placed in the project'), @('proc', 25, 'Unity started'), @('win', 50, 'Unity window up'), @('ready', 75, 'project loaded, helper awake'), @('panel', 90, 'VRChat SDK login open'), @('signed', 100, 'signed in'))
  # 3.18: fluid motion. The bar eases toward the real stage and creeps (never past the next stage) so it never looks stuck.
  # ---------- 3.35 TIMINGS: last 3 real durations per long wait, so the % and "about N min left" match this PC ----------
  $timFile = Join-Path $env:LOCALAPPDATA 'WAOV\timings.json'
  $timDefault = @{ 'unity-ready' = 540; 'signin' = 120 }
  $timEst = {
    param([string]$key)
    try { $tj = Get-Content $timFile -Raw | ConvertFrom-Json; $v = @($tj.$key | Where-Object { $_ -gt 0 }); if ($v.Count) { return [int](($v | Measure-Object -Average).Average) } } catch { }
    return [int]$timDefault[$key]
  }
  $timAdd = {
    param([string]$key, [int]$secs)
    try { $h = @{}; if (Test-Path $timFile) { $tj = Get-Content $timFile -Raw | ConvertFrom-Json; foreach ($pp in $tj.PSObject.Properties) { $h[$pp.Name] = @($pp.Value) } }
      $h[$key] = @(@($h[$key]) + $secs | Where-Object { $_ } | Select-Object -Last 3); $h | ConvertTo-Json | Set-Content $timFile -Encoding UTF8; Write-Log 'WAOV-I83' "timing $key = $secs s" } catch { }
  }
  $timLeft = {
    param([int]$el, [int]$est)
    if ($el -ge $est) { return 'taking longer than usual' }
    $l = $est - $el; if ($l -ge 90) { return "about $([math]::Ceiling($l / 60)) min left" } else { return "about $l s left" }
  }
  # ---------- 3.35 COME BACK: one pop-up with an X; OK brings the widget back to the front ----------
  $comeBack = {
    param([string]$title, [string]$line)
    try { if ($script:ComeBackWin) { $script:ComeBackWin.Close() } } catch { }
    $cw = New-Object System.Windows.Window; $cw.WindowStyle = 'None'; $cw.ResizeMode = 'NoResize'; $cw.Topmost = $true; $cw.ShowInTaskbar = $true
    $cw.Width = 440; $cw.SizeToContent = 'Height'; $cw.WindowStartupLocation = 'CenterScreen'; $cw.Title = 'We Are One Voice'; $cw.Background = '#0000AA'
    $bd = New-Object System.Windows.Controls.Border; $bd.BorderBrush = '#55FFFF'; $bd.BorderThickness = 4; $bd.Padding = '18,10,18,16'; $bd.Background = '#0000AA'
    $sp = New-Object System.Windows.Controls.StackPanel
    $x = New-Object System.Windows.Controls.Button; $x.Content = 'X'; $x.Style = $w.FindResource('Px'); $x.FontSize = 14; $x.Padding = '8,2'; $x.HorizontalAlignment = 'Right'
    $x.Add_Click({ Play-Beep; try { $script:ComeBackWin.Close() } catch { } }); [void]$sp.Children.Add($x)
    $t1 = New-Object System.Windows.Controls.TextBlock; $t1.Text = $title; $t1.FontSize = 22; $t1.FontWeight = 'Bold'; $t1.Foreground = '#FFFF55'; $t1.TextWrapping = 'Wrap'; $t1.Margin = '0,4,0,6'; [void]$sp.Children.Add($t1)
    $t2 = New-Object System.Windows.Controls.TextBlock; $t2.Text = $line; $t2.FontSize = 15; $t2.Foreground = '#FFFFFF'; $t2.TextWrapping = 'Wrap'; $t2.Margin = '0,0,0,12'; [void]$sp.Children.Add($t2)
    $ok = New-Object System.Windows.Controls.Button; $ok.Content = 'OK · BACK TO THE WIDGET'; $ok.Style = $w.FindResource('Px'); $ok.FontSize = 16; $ok.Padding = '0,8'; $ok.Background = '#FFFF55'
    $ok.Add_Click({ Play-Beep
      try { if ($w.WindowState -eq 'Minimized') { $w.WindowState = 'Normal' }; [void]$w.Activate(); $w.Topmost = $true; $w.Topmost = $false; & $go 4; $script:ComeBackOk = $true } catch { }
      try { $script:ComeBackWin.Close() } catch { } })
    [void]$sp.Children.Add($ok); $bd.Child = $sp; $cw.Content = $bd
    $script:ComeBackWin = $cw; $script:ComeBackOk = $false
    $cw.Add_Closed({ $script:ComeBackWin = $null })
    $cw.Show(); [void]$cw.Activate(); Play-Beep
    $script:CbFlash = 0
    $ft = New-Object System.Windows.Threading.DispatcherTimer; $ft.Interval = [TimeSpan]::FromMilliseconds(300)
    $ft.Add_Tick({ param($sd) $script:CbFlash++; try { $script:ComeBackWin.Content.BorderBrush = $(if ($script:CbFlash % 2) { '#FFFF55' } else { '#55FFFF' }) } catch { }; if ($script:CbFlash -ge 6) { $sd.Stop() } }); $ft.Start()
    Write-Log 'WAOV-I84' "come back pop-up: $title"
  }
  # ---------- 3.36 PREP DURING SIGN IN: the avatar is prepared in Unity while the user signs in ----------
  $script:PrepDone = $false
  $prepStart = {
    if (-not $script:SendPick -or -not $script:LockedCode) { return }
    $script:PrepDone = $false; $script:PrepPhase = ''; $script:PrepId = 'P' + [string](Get-Date).Ticks; $script:PrepT0 = Get-Date; $script:PrepWrongSeen = ''
    @{ id = $script:PrepId; cmd = 'prepare'; name = [string]$script:SendPick.name; display = $(if ($script:SendPick.display) { [string]$script:SendPick.display } else { [string]$script:SendPick.name }); project = [string]$waovProj; at = (Get-Date).ToUniversalTime().ToString('o') } | ConvertTo-Json | Set-Content (Join-Path $env:LOCALAPPDATA 'WAOV\unity-cmd.json') -Encoding UTF8
    Write-Log 'WAOV-I80' "prep: prepare $($script:SendPick.name) sent at Unity start"
    if (-not $script:PrepTimer) { $script:PrepTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:PrepTimer.Interval = [TimeSpan]::FromSeconds(2); $script:PrepTimer.Add_Tick({ try { & $prepTick } catch { Write-Log 'WAOV-E81' "prep tick: $($_.Exception.Message)" } }) }
    $script:PrepTimer.Start(); & $prepPaint
  }
  $prepPaint = {
    if (-not $script:QbBtn) { return }
    $dn = $(if ($script:SendPick.display) { [string]$script:SendPick.display } else { [string]$script:SendPick.name })
    if ($script:PrepDone) { $script:QbBtn.IsEnabled = $true; $script:QbBtn.Content = $(if ($script:UpDone[2]) { 'QUICK BUILD' } else { "QUICK BUILD · $dn is ready, sign in first" }); return }
    if ($script:PrepTimer -and $script:PrepTimer.IsEnabled) {
      $el = [int]((Get-Date) - $script:PrepT0).TotalSeconds; $est = & $timEst 'unity-ready'
      $script:QbBtn.IsEnabled = $false; $script:QbBtn.Content = "PREPARING $dn · $([math]::Min(95, 5 + [int](90 * $el / [math]::Max(1, $est))))% · $(& $timLeft $el $est)"
    }
  }
  # 3.42 REVIEW RULES: known SDK review items -> action, from GitHub (no reinstall needed), fallback to the kit copy. Fixed action list only.
  $revRulesLoad = {
    $script:RevRules = @(); $src = 'none'
    try { $j = Invoke-RestMethod 'https://raw.githubusercontent.com/cdowns78999/waov-installer/main/launcher/review-rules.json' -TimeoutSec 5; if ($j.rules) { $script:RevRules = @($j.rules); $src = "GitHub $($j.version)" } } catch { }
    if (-not $script:RevRules.Count) { try { $j = Get-Content (Join-Path $PSScriptRoot 'review-rules.json') -Raw | ConvertFrom-Json; $script:RevRules = @($j.rules); $src = "kit $($j.version)" } catch { } }
    Write-Log 'WAOV-I81' "review rules: $($script:RevRules.Count) from $src"
  }
  # 3.42 SEND REVIEW TO CHAD: never automatic. Zips the throwaway txt + screenshots in Downloads, shows it in Explorer,
  # puts a short message on the clipboard. The user sends it themselves (Discord / email). No passwords, no tokens inside.
  $revSendBtn = {
    if (-not $script:SignRows -or -not $script:RevTxt) { return }
    $sb = New-Object System.Windows.Controls.Button; $sb.Content = 'SEND REVIEW TO CHAD'; $sb.Margin = '0,6,0,0'; $sb.Padding = '10,4'; $sb.HorizontalAlignment = 'Left'
    $sb.Add_Click({ param($x) Play-Beep
      try { $zp = $script:RevTxt -replace '\.txt$', '-for-chad.zip'; $items = @($script:RevTxt); if (Test-Path $script:RevDir) { $items += $script:RevDir }
        Compress-Archive -Path $items -DestinationPath $zp -Force
        Set-Clipboard -Value ("WAOV review for Chad: " + [string]$script:SendPick.name + " (widget $KitVersion). Unknown items: " + ($script:RevUnknown -join ' | ') + ". File attached: " + (Split-Path $zp -Leaf))
        Start-Process explorer.exe "/select,`"$zp`""; $x.Content = 'READY · attach the zip, message is on the clipboard'; Write-Log 'WAOV-I81' "review zip for Chad: $zp" } catch { $x.Content = "could not zip: $($_.Exception.Message)" } })
    [void]$script:SignRows.Children.Add($sb)
  }
  $prepTick = {
    $bf = Join-Path $env:LOCALAPPDATA 'WAOV\unity-build.json'; $b = $null
    if (Test-Path $bf) { try { $b = Get-Content $bf -Raw | ConvertFrom-Json; if ([string]$b.id -ne $script:PrepId) { $b = $null } } catch { $b = $null } }
    if ($b -and $b.ok -and -not $script:PrepPhase -and [string]$b.avatar -ne [string]$script:SendPick.name) {
      if ($script:PrepWrongSeen -ne [string]$b.at) { $script:PrepWrongSeen = [string]$b.at; & $signNote "ID CHECK 3 · another Unity answered ('$($b.avatar)'), waiting for yours ..." '#C9BE6A' }; $b = $null
    }
    if ($b -and -not $b.ok -and -not $script:PrepPhase) { $script:PrepTimer.Stop(); & $signNote "[X] prepare: $($b.msg)" '#FF5555'; Write-Log 'WAOV-E82' "prep: $($b.msg)"; if ($script:QbBtn) { $script:QbBtn.IsEnabled = $true; $script:QbBtn.Content = 'QUICK BUILD (try again)' }; return }
    # 3.40 LIVE REVIEW (build-ready-review.md): Unity to the front, expand + screenshot the review list (BEFORE),
    # write a throwaway txt in Downloads, Auto Fix, read + screenshot again (AFTER), up to 3 rounds.
    # PASS = 0 red errors: Unity stays in front with Build & Publish in view. Never clicks Build & Publish.
    if ($script:PrepPhase -eq 'rev-wait' -and (Get-Date) -ge $script:PrepAt) {
      if ($script:RevCap) {
        $rc = $script:RevCap; $script:RevCap = $null
        # only shoot when the WAOV Unity really is the front window (never capture another app)
        $uP = & $signUnity $waovProj; try { & $signFront $uP } catch { }; Start-Sleep -Milliseconds 400
        if (-not ('Waov.FgWin' -as [type])) { Add-Type -Namespace Waov -Name FgWin -MemberDefinition '[DllImport("user32.dll")] public static extern System.IntPtr GetForegroundWindow(); [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(System.IntPtr h, out uint p);' }
        $fgPid = [uint32]0; [void][Waov.FgWin]::GetWindowThreadProcessId([Waov.FgWin]::GetForegroundWindow(), [ref]$fgPid)
        if (-not $uP -or $fgPid -ne [uint32]$uP.Id) { Add-Content $script:RevTxt '  screenshot skipped: Unity was not the front window'; $rc = $null }
        if ($rc) { try { Add-Type -AssemblyName System.Drawing; $bm = New-Object System.Drawing.Bitmap $rc[2], $rc[3]; $gx = [System.Drawing.Graphics]::FromImage($bm); $gx.CopyFromScreen($rc[0], $rc[1], 0, 0, $bm.Size); $script:RevShotN++
          $sp = Join-Path $script:RevDir ('{0}-{1:00}.png' -f $script:RevTag, $script:RevShotN); $bm.Save($sp, [System.Drawing.Imaging.ImageFormat]::Png); $gx.Dispose(); $bm.Dispose(); Add-Content $script:RevTxt "  screenshot $sp" } catch { Add-Content $script:RevTxt "  screenshot failed: $($_.Exception.Message)" } }
      }
      if (-not $script:RevQ.Count) { $script:PrepPhase = 'rev-done' } else {
        $nx = $script:RevQ[0]; $script:RevQ = @($script:RevQ | Select-Object -Skip 1); $script:RevCmd = $nx
        $cmdN = ($nx -split ':')[0]; $script:PrepId = 'R' + [string](Get-Date).Ticks; $script:PrepPhase = 'rev'
        if ($cmdN -eq 'shots' -and ($nx -split ':')[1] -eq '0') { $script:RevShotN = 0; try { & $signFront (& $signUnity $waovProj) } catch { } }
        @{ id = $script:PrepId; cmd = $cmdN; step = [string](($nx -split ':') + '0')[1]; name = [string]$script:SendPick.name; display = $(if ($script:SendPick.display) { [string]$script:SendPick.display } else { [string]$script:SendPick.name }); project = [string]$waovProj } | ConvertTo-Json | Set-Content (Join-Path $env:LOCALAPPDATA 'WAOV\unity-cmd.json') -Encoding UTF8
        return
      }
    }
    if ($script:PrepPhase -eq 'rev-wait') { return }
    if ($b -and $script:PrepPhase -eq 'rev') {
      $cmdN = ($script:RevCmd -split ':')[0]; $script:PrepPhase = 'rev-wait'; $script:PrepAt = (Get-Date).AddSeconds(2)
      if ($cmdN -eq 'alerts') {
        if ([string]$b.msg -notlike 'alerts *') { & $signNote "[!] review read: $($b.msg)" '#C9BE6A'; Add-Content $script:RevTxt "  alerts read failed: $($b.msg)"; $script:RevErrs = 99; return }
        $parts = @(([string]$b.msg -split ';;') | Where-Object { $_ -match '^\s*[EWI]\|' })
        # an EMPTY list right after Auto Fix means the SDK has not re-checked yet: read again (3 tries), else keep the last full read
        if (-not $parts.Count -and $script:RevEmpty -lt 3) { $script:RevEmpty++; $script:RevQ = @('prepare', 'alerts') + @($script:RevQ); $script:PrepAt = (Get-Date).AddSeconds(6); return }
        if (-not $parts.Count) { Add-Content $script:RevTxt "`r`n$($script:RevTag.ToUpper()): the SDK list stayed empty after 3 re-selects, keeping the last full read ($($script:RevErrs) errors)"; & $signNote '[!] SDK review list stayed empty, check it by eye in Unity' '#C9BE6A'; return }
        $script:RevEmpty = 0; $script:RevFull = $parts.Count
        $errs = @($parts | Where-Object { $_ -match '^\s*E\|' }); $script:RevErrs = $errs.Count
        try { $b.msg | Set-Content (Join-Path $env:LOCALAPPDATA 'WAOV\unity-alerts.txt') -Encoding UTF8 } catch { }
        Add-Content $script:RevTxt ("`r`n" + $script:RevTag.ToUpper() + " (round $($script:RevRound)): $($errs.Count) errors, $(@($parts | Where-Object { $_ -match '^\s*W\|' }).Count) warnings, $(@($parts | Where-Object { $_ -match '^\s*I\|' }).Count) infos")
        $script:RevActs = @(); $script:RevUnknown = @()
        foreach ($pp in $parts) { $f = $pp.Trim() -split '\|', 3; $tx = $f[2].Trim(); $hit = $null
          foreach ($ru in @($script:RevRules)) { if ($ru.match -and $tx -like ('*' + [string]$ru.match + '*') -and @('autofix', 'reselect', 'rebuild', 'info') -contains [string]$ru.action) { $hit = $ru; break } }
          if ($hit) { $tag = "known: $($hit.action), $($hit.note)"; if ($f[0] -eq 'E') { $script:RevActs += [string]$hit.action } } else { $tag = 'UNKNOWN: send to Chad'; if ($script:RevUnknown -notcontains $tx) { $script:RevUnknown += $tx } }
          Add-Content $script:RevTxt ("  {0} [{1}] {2}   <{3}>" -f $f[0], $f[1], $tx, $tag) }
        # 3.43 EARLY: a red item whose rule says "rebuild" is acted on from the FIRST read: the round-1 re-select becomes a rebuild
        if ($script:RevRound -eq 0 -and $script:RevActs -contains 'rebuild') { $script:RevQ = @($script:RevQ | ForEach-Object { if ($_ -eq 'prepare') { 'rebuild' } else { $_ } }); Add-Content $script:RevTxt '  -> review rule: rebuild runs now (before the first Auto Fix)' }
        & $signNote "[>] SDK review $($script:RevTag): $($errs.Count) red, $($parts.Count) items (screenshots next)" $(if ($errs.Count) { '#C9BE6A' } else { '#55FF55' })
      } elseif ($cmdN -eq 'shots') {
        if (-not $b.ok) { Add-Content $script:RevTxt "  screenshots skipped: $($b.msg)"; return }
        if ([string]$b.msg -match 'rect=(-?\d+),(-?\d+),(\d+),(\d+)') { $script:RevCap = @([int]$matches[1], [int]$matches[2], [int]$matches[3], [int]$matches[4]); $script:PrepAt = (Get-Date).AddMilliseconds(1200) }
        if ([string]$b.msg -like 'more*') { $st = [int](($script:RevCmd -split ':')[1]) + 1; $script:RevQ = @("shots:$st") + @($script:RevQ) }
      } elseif ($cmdN -eq 'prepare' -or $cmdN -eq 'rebuild') {
        if ($cmdN -eq 'rebuild') { Add-Content $script:RevTxt "`r`nREBUILD (review-rules): $([string]$b.msg)"; & $signNote "[v] review rule: scene rebuilt · $($b.msg)" '#55FF55' }
        $script:PrepAt = (Get-Date).AddSeconds(6)   # re-selecting makes the SDK re-check; give its list time to fill before Auto Fix / read
      } elseif ($cmdN -eq 'autofix') {
        $script:RevRound++; $script:RevTag = "after$($script:RevRound)"
        Add-Content $script:RevTxt ("`r`nFIX round $($script:RevRound): " + [string]$b.msg); & $signNote "[v] SDK auto fix round $($script:RevRound) · $($b.msg)" '#55FF55'
        $script:PrepAt = (Get-Date).AddSeconds(8)
      }
      return
    }
    if ($script:PrepPhase -eq 'rev-done') {
      $script:PrepTimer.Stop(); $script:PrepPhase = ''
      $dn = $(if ($script:SendPick.display) { [string]$script:SendPick.display } else { [string]$script:SendPick.name })
      if ($script:RevErrs -gt 0 -and $script:RevRound -lt 3 -and $script:RevErrs -ne 99) {
        $script:RevQ = $(if ($script:RevActs -contains 'rebuild') { @('rebuild', 'autofix', 'alerts', 'shots:0') } else { @('prepare', 'autofix', 'alerts', 'shots:0') }); $script:PrepPhase = 'rev-wait'; $script:PrepAt = (Get-Date).AddSeconds(2); $script:PrepTimer.Start(); return
      }
      if ($script:RevErrs -gt 0) {
        Add-Content $script:RevTxt "`r`nRESULT: NOT READY, $($script:RevErrs) red left after $($script:RevRound) fix rounds. Run /waov-comm --fix-the-review on this avatar."
        & $signNote "[X] SDK review: $($script:RevErrs) red left after $($script:RevRound) rounds · notes in Downloads" '#FF5555'; Write-Log 'WAOV-E82' "review: $($script:RevErrs) errors left ($($script:RevTxt))"
        if ($script:QbBtn) { $script:QbBtn.IsEnabled = $false; $script:QbBtn.Content = 'FIX THE RED REVIEW ITEMS FIRST' }; & $revSendBtn; return
      }
      Add-Content $script:RevTxt "`r`nRESULT: PASS, 0 red. Unity is in front with Build & Publish in view. Build & Publish is the user's click."
      & $signNote "[v] SDK review PASS · 0 red · Unity is in front, press Build & Publish there" '#55FF55'; Write-Log 'WAOV-I81' "review: PASS ($($script:RevTxt))"
      if ($script:RevUnknown.Count) { & $signNote "[!] $($script:RevUnknown.Count) review item(s) we have not seen before (fine to publish, but please send them so we can learn)" '#C9BE6A'; & $revSendBtn }
      $script:PrepDone = $true; & $prepPaint
      try { & $signFront (& $signUnity $waovProj) } catch { }
      return
    }
    if ($b -and $b.ok) {
      $script:PrepTimer.Stop(); $script:PrepDone = $true
      $pWait = [int]((Get-Date) - $script:PrepT0).TotalSeconds; & $timAdd 'unity-ready' $pWait
      $dn = $(if ($script:SendPick.display) { [string]$script:SendPick.display } else { [string]$b.avatar })
      & $signNote "[v] ID CHECK 4 · $dn ($($b.avatar)) prepared in Unity · $($b.msg)" '#55FF55'; Write-Log 'WAOV-I81' "prep: $($b.avatar) prepared in $pWait s ($($b.msg))"
      # 3.39: not ready yet: run the SDK review first (auto fix, then read the list). QUICK BUILD unlocks at 0 errors.
      $script:PrepDone = $false; $script:PrepPhase = 'rev-wait'; $script:PrepAt = (Get-Date).AddSeconds(10)
      $stamp = (Get-Date).ToString('yyyyMMdd-HHmm'); $dl = Join-Path $env:USERPROFILE 'Downloads'
      $script:RevDir = Join-Path $dl "waov-review-$($b.avatar)-$stamp"; $script:RevTxt = Join-Path $dl "waov-review-$($b.avatar)-$stamp.txt"
      try { New-Item -ItemType Directory -Force $script:RevDir | Out-Null; Set-Content $script:RevTxt "WAOV SDK REVIEW (throwaway, delete any time) · $dn ($($b.avatar)) · $(Get-Date) · widget $KitVersion`r`nScreenshots: $($script:RevDir)`r`nPerformance rows (triangles, materials ...) are in the screenshots only." -Encoding UTF8 } catch { }
      & $revRulesLoad; $script:RevUnknown = @(); $script:RevActs = @()
      $script:RevQ = @('alerts', 'shots:0', 'prepare', 'autofix', 'alerts', 'shots:0'); $script:RevRound = 0; $script:RevTag = 'before'; $script:RevErrs = 0; $script:RevCap = $null; $script:RevFull = 0; $script:RevEmpty = 0
      $script:PrepTimer.Start(); return
      if ($script:QbHint) { $script:QbHint.Text = $(if ($script:UpDone[2]) { 'Signed in and your avatar is ready. Press QUICK BUILD.' } else { 'Your avatar is ready. Finish the VRChat sign in, then QUICK BUILD.' }) }
      & $prepPaint
      if ($pWait -ge 60) { & $comeBack "$dn is ready in Unity" $(if ($script:UpDone[2]) { 'Come back and press QUICK BUILD.' } else { 'Finish the VRChat sign in, then press QUICK BUILD in the widget.' }) }
      return
    }
    & $prepPaint
  }
  $signPaint = {
    if (-not $script:SignBar -or -not $script:SignRowT) { return }
    $next = 100; foreach ($st in $signStages) { if (-not $script:SignStage[$st[0]]) { $next = $st[1]; break } }
    $goal = $script:SignPct
    if ($script:SignT0 -and $script:SignPct -lt 100) { $goal = [math]::Max($goal, [math]::Min($next - 2, $script:SignShown + 0.35)) }
    $script:SignShown = $script:SignShown + ($goal - $script:SignShown) * 0.35; if ($script:SignPct -ge 100) { $script:SignShown = 100 }
    $script:SignBar.Value = $script:SignShown
    $dots = '.' * (1 + ([int]((Get-Date).Millisecond / 334)))
    $cur = $true
    foreach ($st in $signStages) {
      $t = $script:SignRowT[$st[0]]; $done = [bool]$script:SignStage[$st[0]]
      if ($done) {
        if ($t.Tag -ne 'done') { $t.Tag = 'done'; $t.Text = "[v] $($st[1])%  $($st[2])"; $t.Foreground = '#55FF55'; Fade-In $t }
      } elseif ($cur -and $script:SignT0) {
        $cur = $false; $t.Text = "[>] $($st[1])%  $($st[2])$dots"; $t.Foreground = '#FFFF55'
      } else { $t.Tag = $null; $t.Text = "[ ] $($st[1])%  $($st[2])"; $t.Foreground = '#8C95A8' }
    }
  }
  $signNote = { param([string]$msg, [string]$col) $t = New-Object System.Windows.Controls.TextBlock; $t.Text = $msg; $t.Foreground = $col; $t.FontSize = 13; $t.TextWrapping = 'Wrap'; $t.Margin = '0,4,0,0'; [void]$script:SignRows.Children.Add($t); Fade-In $t }
  # 3.34: every WAOV upload runs in ONE project made for it (vpm, VRChat SDK inside). Never Item Project, so no stray avatar is picked.
  $waovProj = Join-Path (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'WAOV projects') 'WAOV Avatar Project'
  $signProject = {
    if (Test-Path -LiteralPath (Join-Path $waovProj 'Packages\vpm-manifest.json')) { return $waovProj }
    return $null
    $pp = $(if ($script:SendPick) { [string]$script:SendPick.path } else { '' })
    if ($pp -and $pp -notmatch '^[a-z]+://' -and [IO.Path]::IsPathRooted($pp) -and (Test-Path -LiteralPath ([IO.Path]::Combine($pp, 'Assets')) -PathType Container)) { return $pp }
    try { $v = @(Get-AvatarChoices | Where-Object { $_.from -eq 'VCC' })[0]; if ($v) { return [string]$v.path } } catch { }
    return $null
  }
  $signWin = { if (-not ('Waov.WinFront2' -as [type])) { Add-Type -Namespace Waov -Name WinFront2 -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetForegroundWindow(System.IntPtr h); [DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr h, int n); [DllImport("user32.dll")] public static extern bool IsIconic(System.IntPtr h); [DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, System.UIntPtr e);' } }
  $signFront = {
    param($proc)
    & $signWin
    if ($proc -and $proc.MainWindowHandle -ne [IntPtr]::Zero) {
      [void][Waov.WinFront2]::ShowWindow($proc.MainWindowHandle, 9)
      [Waov.WinFront2]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero); [Waov.WinFront2]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)   # 3.21: ALT tap so Windows lets the window come forward
      [void][Waov.WinFront2]::SetForegroundWindow($proc.MainWindowHandle)
    }
  }
  $signUnity = {
    param([string]$proj)
    $hit = Get-CimInstance Win32_Process -Filter "Name='Unity.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine -like "*$proj*" } | Select-Object -First 1
    if ($hit) { return (Get-Process -Id $hit.ProcessId -ErrorAction SilentlyContinue) }
    return $null
  }
  # 3.23 BOOT WATCH: every 5 s for up to 3 min (36 checks). Booted = the main editor window carries the "Unity 2022.3" title
  # (Unity only sets it after the project is loaded) or the helper has answered. The checks stop as soon as it is booted.
  # 3.25: sub-task lines sit indented right under the row they belong to
  $nestUnder = {
    param($line, $anchor, $panel)
    if (-not $line -or -not $anchor -or -not $panel) { return }
    if ($line.Parent) { try { $line.Parent.Children.Remove($line) } catch { } }
    $i = $panel.Children.IndexOf($anchor); if ($i -lt 0) { [void]$panel.Children.Add($line) } else { $panel.Children.Insert($i + 1, $line) }
    $line.Margin = '24,0,0,2'; $line.FontSize = 12
  }
  # 3.26: what Unity is really doing, read from the tail of its Editor.log
  $unityPhase = {
    $log = Join-Path $env:LOCALAPPDATA 'Unity\Editor\Editor.log'
    if (-not (Test-Path $log)) { return '' }
    try {
      $fs = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite'); $len = $fs.Length; $fs.Seek([math]::Max(0, $len - 16000), 'Begin') | Out-Null
      $sr = New-Object IO.StreamReader($fs); $tail = $sr.ReadToEnd(); $sr.Close(); $fs.Close()
    } catch { return '' }
    $lines = $tail -split "`n"
    for ($k = $lines.Count - 1; $k -ge 0; $k--) {
      $l = $lines[$k]
      if ($l -match 'Start importing (.+?) using') { $n = ([regex]::Matches($tail, 'Start importing')).Count; return "importing assets ($n) · $((Split-Path -Leaf $Matches[1]))" }
      if ($l -match 'ScriptCompilation|Bee|Compiling') { return 'compiling scripts' }
      if ($l -match 'Reloading assemblies|Domain Reload|ReloadAssembly') { return 'loading scripts' }
      if ($l -match 'Package Manager|Resolving packages|\[Package') { return 'resolving packages (VRChat SDK)' }
      if ($l -match 'Licensing|license') { return 'checking Unity license' }
      if ($l -match 'Opening scene|Loaded scene|LoadScene') { return 'opening the scene' }
      if ($l -match 'Refresh|Asset Pipeline|AssetDatabase') { return 'refreshing assets' }
      if ($l -match 'Initialize engine|GfxDevice|Direct3D') { return 'starting the graphics engine' }
    }
    return ''
  }
  $bootCheck = {
    if ($script:BootDone -or -not $script:SignT0) { return }
    $script:BootN++
    $pr = $script:SignProc; $title = ''
    if ($pr) { try { $pr.Refresh(); $title = [string]$pr.MainWindowTitle } catch { } }
    $helper = Test-Path (Join-Path $env:LOCALAPPDATA 'WAOV\unity-status.json')
    $booted = ($title -match 'Unity 20\d\d\.') -or $helper
    $secs = [int]((Get-Date) - $script:SignT0).TotalSeconds
    $cur = 'win'; foreach ($st in $signStages) { if (-not $script:SignStage[$st[0]]) { $cur = $st[0]; break } }
    if ($booted) {
      & $nestUnder $script:BootLine $script:SignRowT['win'] $script:SignRows
      $script:BootDone = $true; $script:SignStage.win = $true; $script:SignPct = [math]::Max($script:SignPct, 60)
      if ($script:BootLine) { $script:BootLine.Text = "[v] Unity booted in $secs s (check $($script:BootN) of 36)"; $script:BootLine.Foreground = '#55FF55' }
      Write-Log 'WAOV-I83' "boot watch: Unity booted in $secs s after $($script:BootN) checks"
      return
    }
    $ph = & $unityPhase
    $what = $(if (-not $pr -or $pr.HasExited) { 'waiting for Unity to start' } elseif ($ph) { $ph } elseif (-not $title) { 'Unity splash, loading project' } else { "loading: $title" })
    if ($script:BootLine) { & $nestUnder $script:BootLine $script:SignRowT[$cur] $script:SignRows; $script:BootLine.Text = "$what · $secs s" }
    if ($script:BootN -ge 36) {
      $script:BootDone = $true
      if ($script:BootLine) { $script:BootLine.Text = "Unity still loading after 3 min. It keeps going; click the Unity window once if it looks stuck."; $script:BootLine.Foreground = '#C9BE6A' }
      Write-Log 'WAOV-W83' 'boot watch: 3 min without boot, checks stopped'
    }
  }
  $signStart = {
    $script:SignStage = @{}; $script:SignPct = 0; $script:SignFront = $false; $script:SignNoPanel = $false; $script:SignBack = $false; $script:SignPinned = $false
    $proj = & $signProject
    if (-not $proj) { & $signNote '[X] no VRChat avatar project found · add one in Creator Companion' '#FF5555'; Write-Log 'WAOV-E73' 'sign in: no SDK project'; return }
    $exe = $null; try { $exe = Get-UnityExe } catch { }
    if (-not $exe) { & $signNote "[X] Unity $UnityVersion not found · press GO on 1 CHECKS" '#FF5555'; Write-Log 'WAOV-E74' 'sign in: Unity exe missing'; return }
    $script:SignShown = 0.0; $script:SignTick = 0; $script:SignBtn.IsEnabled = $false; $script:SignBtn.Content = 'SIGNING IN ...'
    $waov = Join-Path $env:LOCALAPPDATA 'WAOV'; New-Item -ItemType Directory -Path $waov -Force | Out-Null
    Remove-Item (Join-Path $waov 'unity-status.json') -Force -ErrorAction SilentlyContinue
    @{ project = $proj; at = (Get-Date).ToUniversalTime().ToString('o') } | ConvertTo-Json | Set-Content (Join-Path $waov 'signin-request.json') -Encoding UTF8
    try { $ed = Join-Path $proj 'Assets\Editor'; New-Item -ItemType Directory -Path $ed -Force | Out-Null; Copy-Item (Join-Path $Launcher 'unity\WAOVHelper.cs') $ed -Force; $script:SignStage.helper = $true; $script:SignPct = 10 }
    catch { Write-Log 'WAOV-E75' "sign in: helper copy failed $($_.Exception.Message)" }
    $script:SignProj = $proj; $script:SignProc = & $signUnity $proj
    & $prepStart
    if (-not $script:SignProc) { $script:SignProc = Start-Process -FilePath $exe -ArgumentList @('-projectPath', ('"' + $proj + '"')) -PassThru }
    else { & $signFront $script:SignProc; Write-Log 'WAOV-I79' 'sign in: Unity already open, focused once so it loads the helper' }   # 3.22: an open Unity only compiles new scripts when it gets focus
    Write-Log 'WAOV-I76' "sign in: Unity for $proj"
    $script:SignT0 = Get-Date; & $signPaint
    $script:BootN = 0; $script:BootDone = $false
    $script:BootLine = New-Object System.Windows.Controls.TextBlock; $script:BootLine.FontSize = 13; $script:BootLine.Foreground = '#FFFF55'; $script:BootLine.Margin = '0,4,0,0'; $script:BootLine.TextWrapping = 'Wrap'
    & $nestUnder $script:BootLine $script:SignRowT['helper'] $script:SignRows
    if (-not $script:SignTimer) { $script:SignTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:SignTimer.Interval = [TimeSpan]::FromMilliseconds(250); $script:SignTimer.Add_Tick({ try { $script:SignTick++; if ($script:SignTick % 20 -eq 1) { & $bootCheck }; if ($script:SignTick % 8 -eq 1) { & $signTick } else { & $signPaint } } catch { Write-Log 'WAOV-E78' "sign in tick: $($_.Exception.Message)" } }) }
    $script:SignTimer.Start()
  }
  $signTick = {
    $pr = $script:SignProc; if ($pr) { try { $pr.Refresh() } catch { } }
    if (-not $pr -or $pr.HasExited) { $pr = & $signUnity $script:SignProj; $script:SignProc = $pr }
    if ($pr -and -not $pr.HasExited) {
      $script:SignStage.proc = $true; $script:SignPct = [math]::Max($script:SignPct, 25)
      if (-not $script:SignPinned -and -not $script:SignFront) { $script:SignPinned = $true; try { $w.Topmost = $true } catch { } }   # 3.21: widget stays over every Unity loading window
    }
    if ($pr -and $pr.MainWindowHandle -ne [IntPtr]::Zero) {
      $script:SignStage.win = $true; $script:SignPct = [math]::Max($script:SignPct, 50)
      & $signWin; if ([Waov.WinFront2]::IsIconic($pr.MainWindowHandle)) { [void][Waov.WinFront2]::ShowWindow($pr.MainWindowHandle, 4) }   # 3.21: restore without focus so Unity keeps running the helper
      if (-not $script:SignBack) { $script:SignBack = $true; try { [void]$w.Activate() } catch { } }   # keep the widget on top while Unity loads
    }
    if ($script:CuBtn -and $script:CuBtn.IsEnabled) { $script:CuBtn.Visibility = $(if (& $unityOpen) { 'Visible' } else { 'Collapsed' }) }
    $sf = Join-Path $env:LOCALAPPDATA 'WAOV\unity-status.json'; $st = $null
    if (Test-Path $sf) { try { $st = Get-Content $sf -Raw | ConvertFrom-Json; if (([datetime]$st.at).ToUniversalTime() -lt $script:SignT0.ToUniversalTime()) { $st = $null } } catch { $st = $null } }
    if ($st) { $script:SignStage.ready = $true; $script:SignPct = [math]::Max($script:SignPct, 75) }
    if ($st -and @('panel', 'signedin') -contains [string]$st.stage) {
      $script:SignStage.panel = $true; $script:SignPct = [math]::Max($script:SignPct, 90)
      if (-not $script:SignFront) { $script:SignFront = $true; $script:SignPinned = $false; try { $w.Topmost = $false } catch { }; & $signFront $pr; Write-Log 'WAOV-I77' 'sign in: SDK login pulled to front' }
    }
    if ($st -and $st.signedIn) {
      $script:SignTimer.Stop(); $script:SignStage.signed = $true; $script:SignPct = 100; & $signPaint
      $script:UpDone[2] = $true; & $upPaint; $script:SignName = [string]$st.name
      $script:SignBtn.Content = $(if ($script:SignName) { "[v] SIGNED IN as $($script:SignName)" } else { '[v] SIGNED IN' }); $script:SignBtn.Background = '#1F6B3A'; $script:SignBtn.Foreground = '#E6E9F0'
      Write-Log 'WAOV-I78' "sign in: signed in as $($script:SignName)"
      if ($script:SignT0) { $sWait = [int]((Get-Date) - $script:SignT0).TotalSeconds; & $timAdd 'signin' $sWait; if ($sWait -ge 60) { & $comeBack 'You are signed in to VRChat' 'Come back to the widget and press QUICK BUILD.' } }
      try { [void]$w.Activate(); $w.Topmost = $true; $w.Topmost = $false } catch { }
      if ($script:QbBtn) { $script:QbBtn.Background = '#FFFF55'; $script:QbBtn.Foreground = '#0B1430' }; if ($script:QbHint) { $script:QbHint.Text = $(if ($script:PrepDone) { 'Signed in and your avatar is ready. Press QUICK BUILD.' } else { 'Signed in. Your avatar is still loading in Unity ...' }) }; & $prepPaint
      $c = & $upBtn 'CONTINUE'; $c.Add_Click({ Play-Beep; & $upShow 3 })
      return
    }
    & $signPaint
    if ($st -and [string]$st.stage -eq 'nopanel' -and -not $script:SignNoPanel) { $script:SignNoPanel = $true; & $signNote 'Open VRChat SDK > Show Control Panel in Unity yourself.' '#C9BE6A' }
    if (((Get-Date) - $script:SignT0).TotalMinutes -ge 10) {
      $script:SignTimer.Stop(); $script:SignPinned = $false; try { $w.Topmost = $false } catch { }
      & $signNote "Unity is taking long. Open it yourself: VRChat SDK > Show Control Panel, sign in, then press I'M SIGNED IN." '#C9BE6A'
      $m = & $upBtn "I'M SIGNED IN"; $m.Add_Click({ Play-Beep; $script:UpDone[2] = $true; & $upShow 3 })
      Write-Log 'WAOV-W76' 'sign in: 10 min, fell back to manual'
    }
  }
  # ---------- 3.28 LOCK & PREPARE: 7 s in the tile. Closes Unity, unzips the picked avatar if needed, then locks the pick ----------
  $showLock = {
    if ($script:LockRow -and $script:LockRow.Parent) { $script:LockRow.Parent.Children.Remove($script:LockRow) }
    $row = New-Object System.Windows.Controls.StackPanel; $row.Margin = '0,8,0,0'; $script:LockRow = $row
    $t = New-Object System.Windows.Controls.TextBlock; $t.Text = "Picked: $($script:SendPick.name)"; $t.Foreground = '#E6E9F0'; $t.FontSize = 14; [void]$row.Children.Add($t)
    $lb = New-Object System.Windows.Controls.Button; $lb.Content = 'LOCK & PREPARE'; $lb.Style = $w.FindResource('Px'); $lb.FontSize = 14; $lb.Padding = '0,6'; $lb.Margin = '0,4,0,0'; $lb.Background = '#FFFF55'; $script:LockBtn = $lb
    $lb.Add_Click({ Play-Beep; try { & $lockStart } catch { Write-Log 'WAOV-E88' "lock: $($_.Exception.Message)"; $script:LockLine.Text = "[X] could not prepare: $($_.Exception.Message)"; $script:LockLine.Foreground = '#FF5555' } })
    [void]$row.Children.Add($lb)
    $ll = New-Object System.Windows.Controls.TextBlock; $ll.FontSize = 12; $ll.Foreground = '#8C95A8'; $ll.Margin = '24,2,0,0'; $ll.TextWrapping = 'Wrap'; $ll.Text = 'Closes Unity, checks the avatar zip is unpacked, then locks your pick (about 7 s).'; $script:LockLine = $ll
    [void]$row.Children.Add($ll)
    $g.UpBody.Children.Insert(0, $row)
  }
  $lockStart = {
    $script:LockBtn.IsEnabled = $false; $script:LockBtn.Content = 'PREPARING ... 7'; $script:LockT0 = Get-Date; $script:LockOk = $true; $script:LockMsg = @()
    $p = $script:SendPick; $local = $p -and ([string]$p.path) -notmatch '^[a-z]+://' -and (Test-Path -LiteralPath ([string]$p.path))
    # step 1: close Unity (same reset as NEW RUN), shown on its own sub-line
    $script:ResetLine = New-Object System.Windows.Controls.TextBlock; $script:ResetLine.Foreground = '#FFFF55'; & $nestUnder $script:ResetLine $script:LockLine $script:LockRow
    & $unityReset { }
    # step 2: zip check for the picked avatar
    if (-not $local) { $script:LockOk = $false; $script:LockMsg += "[X] $($p.name) is not downloaded yet. Run SYNC ALL on the DOWNLOAD tab, then pick it again." }
    elseif (-not (Test-Path -LiteralPath (Join-Path ([string]$p.path) 'unpacked.json'))) {
      $zip = Get-ChildItem -LiteralPath ([string]$p.path) -Filter '*.zip' -File -ErrorAction SilentlyContinue | Select-Object -First 1
      if ($zip) { & $unpackInto $zip.FullName ([string]$p.path) ([string]$p.name) ([string]$p.kind); $script:LockMsg += "[v] unzipped $($zip.Name)"; Write-Log 'WAOV-I88' "lock: unzipped $($zip.Name)" }
      else { $script:LockOk = $false; $script:LockMsg += "[X] no zip found for $($p.name). Run LOCAL SYNC on the DOWNLOAD tab." }
    } else { $script:LockMsg += "[v] $($p.name) already unpacked" }
    $script:LockProjProc = $null
    if ($script:LockOk -and -not (Test-Path -LiteralPath (Join-Path $waovProj 'Packages\vpm-manifest.json'))) {
      $vpm = Join-Path $env:USERPROFILE '.dotnet\tools\vpm.exe'
      if (-not (Test-Path $vpm) -and -not $DryRun) { $script:LockOk = $false; $script:LockMsg += '[X] the WAOV upload project needs vpm. Press INSTALL on the VRChat Avatar SDK row in 1 CHECKS, then LOCK again.' }
      else {
        New-Item -ItemType Directory -Path (Split-Path $waovProj -Parent) -Force | Out-Null
        $script:LockMsg += '[>] making the WAOV Avatar Project (about 1 minute, once)'
        $f = $vpm; $a = @('new', '"WAOV Avatar Project"', 'Avatar', '-p', ('"' + (Split-Path $waovProj -Parent) + '"'))
        if ($DryRun) { $f = 'cmd.exe'; $a = @('/c', 'timeout /t 2 >nul') }
        $script:LockProjProc = Start-Process -FilePath $f -ArgumentList $a -PassThru -WindowStyle Hidden; $script:LockProjT0 = Get-Date
        Write-Log 'WAOV-I19' 'lock: making WAOV Avatar Project'
      }
    }
    if (-not $script:LockTimer) { $script:LockTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:LockTimer.Interval = [TimeSpan]::FromSeconds(1)
      $script:LockTimer.Add_Tick({ try {
        if ($script:LockProjProc -and -not $script:LockProjProc.HasExited) { $script:LockT0 = Get-Date; $script:LockLine.Text = ($script:LockMsg -join ' · ') + " · $([int]((Get-Date) - $script:LockProjT0).TotalSeconds) s"; return }
        $left = 7 - [int]((Get-Date) - $script:LockT0).TotalSeconds
        if ($left -gt 0) { $script:LockBtn.Content = "PREPARING ... $left"; $script:LockLine.Text = ($script:LockMsg -join ' · ') + " · $left s"; return }
        $script:LockTimer.Stop()
        if (& $unityOpen) { $script:LockOk = $false; $script:LockMsg += '[X] Unity is still open (a save prompt?). Close it, then LOCK again.' } else { $script:LockMsg += '[v] Unity closed' }
        $script:LockLine.Text = ($script:LockMsg -join "`n")
        # 3.34: copy the picked avatar into the upload project (Assets\WAOV\<code>), so Unity builds THAT avatar
        if ($script:LockOk) {
          try {
            if (-not (Test-Path -LiteralPath (Join-Path $waovProj 'Packages\vpm-manifest.json')) -and -not $DryRun) { throw 'the WAOV Avatar Project could not be made' }
            $src = Join-Path ([string]$script:SendPick.path) 'asset'; $dst = Join-Path $waovProj ('Assets\WAOV\' + [string]$script:SendPick.name)
            New-Item -ItemType Directory -Path $dst -Force | Out-Null
            Copy-Item -Path (Join-Path $src '*') -Destination $dst -Recurse -Force
            # 3.40 (--fix-the-review, PLUGGED): build scripts that ship in a zip (unity\*.cs) are NOT copied into Unity. One stray editor
            # script outside an Editor folder is a compile error, and a compile error blocks the helper AND Build & Publish.
            $csOut = @(Get-ChildItem -LiteralPath $dst -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '*.cs' -or $_.Name -like '*.cs.meta' }); $csOut | Remove-Item -Force -ErrorAction SilentlyContinue
            if ($csOut.Count) { $script:LockMsg += "[v] $(@($csOut | Where-Object { $_.Extension -eq '.cs' }).Count) build script(s) left out (Unity compile safety)" }
            $dn = $(if ($script:SendPick.display) { [string]$script:SendPick.display } else { [string]$script:SendPick.name })
            $nSrc = @(Get-ChildItem -LiteralPath $src -Recurse -File | Where-Object { $_.Extension -ne '.cs' }).Count; $nDst = @(Get-ChildItem -LiteralPath $dst -Recurse -File | Where-Object { $_.Extension -ne '.meta' -and $_.Name -ne 'waov-pick.json' }).Count
            if ($nDst -lt $nSrc) { throw "ID CHECK 1 failed: $nDst of $nSrc files of $dn landed" }
            @{ code = [string]$script:SendPick.name; display = $dn; at = (Get-Date).ToString('s') } | ConvertTo-Json | Set-Content (Join-Path $dst 'waov-pick.json') -Encoding UTF8
            $th = Join-Path $dst 'thumbnail.png'
            if (-not (Test-Path $th)) { Add-Type -AssemblyName System.Drawing; $bm = New-Object System.Drawing.Bitmap 1200, 900; $gx = [System.Drawing.Graphics]::FromImage($bm); $gx.Clear([System.Drawing.Color]::Black); $gx.Dispose(); $bm.Save($th, [System.Drawing.Imaging.ImageFormat]::Png); $bm.Dispose(); $script:LockMsg += '[v] black thumbnail made (this zip had none)' }
            else { $script:LockMsg += '[v] thumbnail ready' }
            $script:LockedCode = [string]$script:SendPick.name
            $script:LockMsg += "[v] ID CHECK 1 · $dn ($($script:SendPick.name)) copied, $nSrc of $nSrc files"; Write-Log 'WAOV-I89' "lock: id check 1 ok, copied $($script:SendPick.name) into $dst"
          } catch { $script:LockOk = $false; $script:LockMsg += "[X] could not copy the avatar into the upload project: $($_.Exception.Message)"; Write-Log 'WAOV-E88' "lock copy: $($_.Exception.Message)" }
          $script:LockLine.Text = ($script:LockMsg -join "`n")
        }
        if ($script:LockOk) {
          $script:UpDone[1] = $true; & $upPaint; $script:LockBtn.Content = "[v] C · CONFIRMED · $($script:SendPick.name) · package ready, Unity closed"; $script:LockBtn.Background = '#1F6B3A'; $script:LockBtn.Foreground = '#E6E9F0'; $script:LockLine.Foreground = '#55FF55'
          Write-Log 'WAOV-I89' "lock: $($script:SendPick.name) locked"
          $nx = New-Object System.Windows.Controls.Button; $nx.Content = 'NEXT: SIGN IN'; $nx.Style = $w.FindResource('Px'); $nx.FontSize = 14; $nx.Padding = '0,6'; $nx.Margin = '0,6,0,0'; $nx.Add_Click({ Play-Beep; & $upShow 2 }); [void]$script:LockRow.Children.Add($nx)
        } else { $script:LockBtn.IsEnabled = $true; $script:LockBtn.Content = 'LOCK & PREPARE'; $script:LockLine.Foreground = '#FF5555' }
      } catch { Write-Log 'WAOV-E88' "lock tick: $($_.Exception.Message)" } }) }
    $script:LockTimer.Start()
  }
  # ---------- 3.24 FRESH SLATE: one shared reset script, run-once lock, NEW RUN ----------
  $runFile = Join-Path $env:LOCALAPPDATA 'WAOV\run-state.json'
  $script:RunDone = $false; try { if (Test-Path $runFile) { $script:RunDone = [bool](Get-Content $runFile -Raw | ConvertFrom-Json).done } } catch { }
  $unityOpen = { [bool](Get-Process -Name 'Unity' -ErrorAction SilentlyContinue) }
  # asks every Unity editor to close, waits up to 10 s, then hard-stops what is left (Unity.exe + Unity Hub only)
  # 3.26: the reset runs as visible steps: list Unity, ask each to close, wait (max 10 s), force what is left, close Hub, verify
  $unityReset = {
    param([scriptblock]$after)
    $script:ResetAfter = $after; $script:ResetT0 = Get-Date; $script:ResetPhase = 'ask'; $script:ResetSeen = 0; $script:ResetForced = 0
    $say = { param([string]$t, [string]$c) if ($script:ResetLine) { $script:ResetLine.Text = $t; if ($c) { $script:ResetLine.Foreground = $c } } }
    $u = @(Get-Process -Name 'Unity' -ErrorAction SilentlyContinue); $script:ResetSeen = $u.Count
    $names = ($u | ForEach-Object { $t = [string]$_.MainWindowTitle; if ($t) { ($t -split ' - ')[0] } else { "pid $($_.Id)" } }) -join ', '
    foreach ($p in $u) { try { [void]$p.CloseMainWindow() } catch { } }
    & $say $(if ($u.Count) { "10% · asking $($u.Count) Unity to close: $names" } else { '10% · no Unity open' }) '#FFFF55'
    Write-Log 'WAOV-I84' "reset: asked $($u.Count) Unity to close ($names)"
    if (-not $script:ResetTimer) { $script:ResetTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:ResetTimer.Interval = [TimeSpan]::FromSeconds(1)
      $script:ResetTimer.Add_Tick({ try {
        $rs = [int]((Get-Date) - $script:ResetT0).TotalSeconds
        $left = @(Get-Process -Name 'Unity' -ErrorAction SilentlyContinue)
        if ($script:ResetPhase -eq 'ask') {
          if (-not $left.Count) { $script:ResetPhase = 'hub' }
          elseif ($rs -lt 10) { if ($script:ResetLine) { $script:ResetLine.Text = "$(10 + $rs * 4)% · waiting for Unity to close · $($left.Count) still open · $rs s (a save prompt counts as open)" } }
          else {
            $script:ResetForced = $left.Count; $left | Stop-Process -Force -ErrorAction SilentlyContinue
            if ($script:ResetLine) { $script:ResetLine.Text = "60% · force-closing $($left.Count) Unity that did not answer" }
            Write-Log 'WAOV-I87' "reset: force-closed $($left.Count) Unity"; $script:ResetPhase = 'hub'; return
          }
        }
        if ($script:ResetPhase -eq 'hub') {
          $hub = @(Get-Process -Name 'Unity Hub' -ErrorAction SilentlyContinue); $hub | Stop-Process -Force -ErrorAction SilentlyContinue
          if ($script:ResetLine) { $script:ResetLine.Text = "80% · Unity Hub closed ($($hub.Count)) · checking nothing is left" }
          $script:ResetPhase = 'verify'; return
        }
        if ($script:ResetPhase -eq 'verify') {
          $script:ResetTimer.Stop()
          Remove-Item (Join-Path $env:LOCALAPPDATA 'WAOV\signin-request.json'), (Join-Path $env:LOCALAPPDATA 'WAOV\unity-cmd.json'), (Join-Path $env:LOCALAPPDATA 'WAOV\unity-build.json') -Force -ErrorAction SilentlyContinue
          if ($left.Count) { if ($script:ResetLine) { $script:ResetLine.Text = "[X] $($left.Count) Unity still running after reset · close it from the taskbar"; $script:ResetLine.Foreground = '#FF5555' } }
          else { if ($script:ResetLine) { $script:ResetLine.Text = "[v] 100% · fresh slate · closed $($script:ResetSeen) Unity ($($script:ResetForced) forced) in $rs s"; $script:ResetLine.Foreground = '#55FF55' } }
          Write-Log 'WAOV-I85' "reset: done in $rs s, seen $($script:ResetSeen), forced $($script:ResetForced), left $($left.Count)"
          if ($script:ResetAfter) { & $script:ResetAfter }
        } } catch { Write-Log 'WAOV-E85' "reset tick: $($_.Exception.Message)" } }) }
    $script:ResetTimer.Start()
  }
  $setRunDone = {
    param([bool]$done, [string]$result)
    $script:RunDone = $done; $script:RunResult = $result
    try { @{ done = $done; result = $result; at = (Get-Date).ToString('s') } | ConvertTo-Json | Set-Content $runFile -Encoding UTF8 } catch { }
    foreach ($st in @($g.UpPrep, $g.UpSign, $g.UpFinal, $g.UpSee)) { $st.IsEnabled = -not $done }
  }
  # after one run the only thing to press is NEW RUN
  $showNewRun = {
    $g.UpHead.Text = 'RUN FINISHED'; $g.UpTabs.Visibility = 'Collapsed'; $g.UpBody.Children.Clear()
    foreach ($st in @($g.UpPrep, $g.UpSign, $g.UpFinal, $g.UpSee)) { $st.IsEnabled = $false }
    $r = [string]$script:RunResult; if (-not $r) { try { $r = [string](Get-Content $runFile -Raw | ConvertFrom-Json).result } catch { } }
    if ($r) { & $upText $r '#E6E9F0' 15 }
    & $upText 'One run per fresh slate. NEW RUN closes Unity and starts again from PREPARE.' '#8C95A8' 13
    $nb = & $upBtn 'RESET AND LAUNCH ANOTHER'; $nb.Add_Click({ param($s) Play-Beep; $s.IsEnabled = $false; $s.Content = 'RESETTING ...'
      $script:ResetLine = New-Object System.Windows.Controls.TextBlock; $script:ResetLine.Foreground = '#FFFF55'; & $nestUnder $script:ResetLine $s $g.UpBody
      & $unityReset { $script:SendPick = $null; $script:LockedCode = ''; $script:PrepDone = $false; if ($script:PrepTimer) { $script:PrepTimer.Stop() }; foreach ($k in 1..4) { $script:UpDone[$k] = $false }; $script:SignProc = $null; $script:SignT0 = $null
        & $setRunDone $false ''; Write-Log 'WAOV-I86' 'new run: fresh slate'; & $upShow 1 } })
  }
  # 3.27: the QUICK BUILD row lives in the SIGN IN tile from the start: QUICK BUILD (left) + CLOSE UNITY (small, right)
  $drawBuildRow = {
    $row = New-Object System.Windows.Controls.DockPanel; $row.Margin = '0,10,0,0'; $script:QbRow = $row
    $cu = New-Object System.Windows.Controls.Button; $cu.Content = 'CLOSE UNITY'; $cu.Style = $w.FindResource('Px'); $cu.FontSize = 12; $cu.Padding = '8,3'; $cu.Margin = '6,0,0,0'; $cu.VerticalAlignment = 'Center'
    $cu.Visibility = $(if (& $unityOpen) { 'Visible' } else { 'Collapsed' }); $script:CuBtn = $cu
    $cu.Add_Click({ param($x) Play-Beep
      if ([string]$x.Tag -eq 'reset-launch') { if ($script:QbTimer) { $script:QbTimer.Stop() }; if ($script:PrepTimer) { $script:PrepTimer.Stop() }; & $setRunDone $true ''; & $showNewRun
        $nb2 = $null; foreach ($c in $g.UpBody.Children) { if ($c -is [System.Windows.Controls.Button] -and [string]$c.Content -eq 'RESET AND LAUNCH ANOTHER') { $nb2 = $c } }
        if ($nb2) { $nb2.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }; return }
      $x.IsEnabled = $false; $x.Content = 'CLOSING ...'
      $script:ResetLine = New-Object System.Windows.Controls.TextBlock; $script:ResetLine.Foreground = '#FFFF55'; & $nestUnder $script:ResetLine $script:QbRow $g.UpBody
      & $unityReset { $script:SignProc = $null; $script:SignT0 = $null; $script:CuBtn.Visibility = 'Collapsed'; $script:CuBtn.IsEnabled = $true; $script:CuBtn.Content = 'CLOSE UNITY' } })
    [System.Windows.Controls.DockPanel]::SetDock($cu, 'Right'); [void]$row.Children.Add($cu)
    $qb = New-Object System.Windows.Controls.Button; $qb.Content = 'QUICK BUILD'; $qb.Style = $w.FindResource('Px'); $qb.FontSize = 14; $qb.Padding = '0,6'; $script:QbBtn = $qb
    $qb.Add_Click({ Play-Beep; try { & $quickBuild } catch { Write-Log 'WAOV-E80' "quick build: $($_.Exception.Message)"; & $signNote "[X] quick build could not start: $($_.Exception.Message)" '#FF5555' } })
    [void]$row.Children.Add($qb); [void]$g.UpBody.Children.Add($row)
    $hint = New-Object System.Windows.Controls.TextBlock; $hint.FontSize = 12; $hint.Foreground = '#8C95A8'; $hint.Margin = '0,2,0,0'; $script:QbHint = $hint
    $hint.Text = $(if (-not $script:UpDone[1]) { 'PREPARE first, then QUICK BUILD.' } elseif ($script:PrepDone -and $script:UpDone[2]) { 'Signed in and your avatar is ready. Press QUICK BUILD.' } else { 'START UNITY + SIGN IN first: your avatar loads in Unity while you sign in. Then QUICK BUILD.' })
    [void]$g.UpBody.Children.Add($hint)
  }
  # ---------- 3.22 QUICK BUILD: the helper selects the avatar and opens the SDK; YOU click Build & Publish (never scripted) ----------
  $quickBuild = {
    if (-not $script:UpDone[1]) { & $signNote 'Prepare first: pick your avatar in PREPARE.' '#C9BE6A'; return }
    if (-not $script:SignProj) { $script:SignProj = & $signProject }
    $ours = & $signUnity $script:SignProj
    if (-not $ours -and -not (& $unityOpen)) { if ($script:QbHint) { $script:QbHint.Text = 'Unity is not open. Press START UNITY + SIGN IN first.'; $script:QbHint.Foreground = '#C9BE6A' }; return }
    if (-not $ours -and (& $unityOpen)) { if ($script:CuBtn) { $script:CuBtn.Visibility = 'Visible' }; if ($script:QbHint) { $script:QbHint.Text = 'Another Unity is open. Press CLOSE UNITY on the right for a fresh slate.'; $script:QbHint.Foreground = '#C9BE6A' }; return }
    if ($false) {
      $script:QbCloseShown = $true
      & $signNote 'Another Unity is open. Close it for a fresh slate? (unsaved Unity changes are lost)' '#C9BE6A'
      $cb = New-Object System.Windows.Controls.Button; $cb.Content = 'CLOSE UNITY?'; $cb.Style = $w.FindResource('Px'); $cb.FontSize = 12; $cb.Padding = '8,3'; $cb.HorizontalAlignment = 'Right'; $cb.Margin = '0,4,0,4'
      $cb.Add_Click({ param($x) Play-Beep; $x.IsEnabled = $false; $x.Content = 'CLOSING ...'
        $script:ResetLine = New-Object System.Windows.Controls.TextBlock; $script:ResetLine.Foreground = '#FFFF55'; & $nestUnder $script:ResetLine $x $g.UpBody; & $unityReset { & $signNote '[v] Unity closed. Press START UNITY + SIGN IN to start a fresh Unity.' '#55FF55' } })
      [void]$g.UpBody.Children.Add($cb); return
    }
    $stamp = Join-Path $waovProj ('Assets\WAOV\' + [string]$script:SendPick.name + '\waov-pick.json')
    if ([string]$script:SendPick.name -ne [string]$script:LockedCode -or -not (Test-Path -LiteralPath $stamp)) {
      & $signNote "[X] ID CHECK 2 · the picked avatar ($($script:SendPick.name)) is not the one LOCK copied ($($script:LockedCode)). Go back to PREPARE and LOCK it again." '#FF5555'
      Write-Log 'WAOV-E82' "quick build: id check 2 failed, pick $($script:SendPick.name) locked $($script:LockedCode)"; return
    }
    & $signNote "[v] ID CHECK 2 · sending $($script:SendPick.name) to Unity" '#55FF55'
    $waov = Join-Path $env:LOCALAPPDATA 'WAOV'; $script:QbId = [string](Get-Date).Ticks; $script:QbStage = 'sent'; $script:QbT0 = Get-Date; $script:QbWrongSeen = ''
    Remove-Item (Join-Path $waov 'unity-build.json') -Force -ErrorAction SilentlyContinue
    @{ id = $script:QbId; cmd = 'build-ready'; name = [string]$script:SendPick.name; display = $(if ($script:SendPick.display) { [string]$script:SendPick.display } else { [string]$script:SendPick.name }); project = [string]$waovProj; at = (Get-Date).ToUniversalTime().ToString('o') } | ConvertTo-Json | Set-Content (Join-Path $waov 'unity-cmd.json') -Encoding UTF8
    $script:QbBtn.IsEnabled = $false; $script:QbBtn.Content = 'QUICK BUILD ...'
    # 3.38: once QUICK BUILD is clicked, CLOSE UNITY goes away; the row offers one RESET AND LAUNCH ANOTHER (same reset as NEW RUN)
    if ($script:CuBtn) { $script:CuBtn.Content = 'RESET AND LAUNCH ANOTHER'; $script:CuBtn.Visibility = 'Visible'; $script:CuBtn.FontSize = 12
      $script:CuBtn.Tag = 'reset-launch' }
    $script:QbLine = New-Object System.Windows.Controls.TextBlock; $script:QbLine.FontSize = 13; $script:QbLine.Foreground = '#FFFF55'; $script:QbLine.Margin = '0,4,0,0'; $script:QbLine.Text = '[>] QUICK BUILD 10% · asking Unity to get the avatar ready'
    & $nestUnder $script:QbLine $script:QbRow $g.UpBody
    Write-Log 'WAOV-I80' 'quick build: build-ready sent'
    if (-not $script:QbTimer) { $script:QbTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:QbTimer.Interval = [TimeSpan]::FromSeconds(1); $script:QbTimer.Add_Tick({ try { & $qbTick } catch { Write-Log 'WAOV-E81' "quick build tick: $($_.Exception.Message)" } }) }
    $script:QbTimer.Start()
  }
  $qbTick = {
    $qs = [int]((Get-Date) - $script:QbT0).TotalSeconds
    if ($script:QbLine) {
      $qbEst = & $timEst 'unity-ready'
      $pc = switch ($script:QbStage) { 'sent' { [math]::Min(95, 5 + [int](90 * $qs / [math]::Max(1, $qbEst))) } 'slow' { [math]::Min(95, 5 + [int](90 * $qs / [math]::Max(1, $qbEst))) } 'ready' { [math]::Min(95, 70 + [int]($qs / 20)) } default { 100 } }
      $ph = & $unityPhase
      $what = switch ($script:QbStage) { 'sent' { $(if ($ph) { "Unity is $ph ($qs s)" } else { "waiting for Unity to answer ($qs s)" }) } 'slow' { "Unity still busy ($qs s)" } 'ready' { "waiting for your Build & Publish ($qs s)" } default { 'done' } }
      if ($script:QbStage -in @('sent', 'slow')) { $what = "$what · $(& $timLeft $qs $qbEst)" }
      $script:QbLine.Text = "$pc% · $what"
    }
    $pr = & $signUnity $script:SignProj; if ($pr) { & $signWin; if ([Waov.WinFront2]::IsIconic($pr.MainWindowHandle)) { [void][Waov.WinFront2]::ShowWindow($pr.MainWindowHandle, 4) } }
    $bf = Join-Path $env:LOCALAPPDATA 'WAOV\unity-build.json'; $b = $null
    if (Test-Path $bf) { try { $b = Get-Content $bf -Raw | ConvertFrom-Json; if ([string]$b.id -ne $script:QbId) { $b = $null } } catch { $b = $null } }
    if ($b -and -not $b.ok) {
      $script:QbTimer.Stop(); & $signNote "[X] $($b.msg)" '#FF5555'; $script:QbBtn.IsEnabled = $true; $script:QbBtn.Content = 'QUICK BUILD'
      Write-Log 'WAOV-E82' "quick build: $($b.msg)"
      & $setRunDone $true "[X] Last run stopped: $($b.msg)"
      $nr = & $upBtn 'RESET AND LAUNCH ANOTHER'; $nr.Add_Click({ Play-Beep; & $showNewRun }); return
    }
    if ($b -and $b.ok -and -not $b.uploaded -and $script:QbStage -in @('sent', 'slow') -and [string]$b.avatar -ne [string]$script:SendPick.name) {
      # 3.35: another Unity (an older helper) answered. Do not stop: wait for the WAOV project's own answer.
      if ($script:QbWrongSeen -ne [string]$b.at) { $script:QbWrongSeen = [string]$b.at
        & $signNote "ID CHECK 3 · another Unity answered ('$($b.avatar)'), not yours. Waiting for $($script:SendPick.name) ..." '#C9BE6A'
        Write-Log 'WAOV-I82' "quick build: ignored answer from another Unity ($($b.avatar))" }
      return
    }
    if ($b -and $b.ok -and -not $b.uploaded -and $script:QbStage -in @('sent', 'slow')) {
      & $signNote "[v] ID CHECK 3 · Unity has $($b.avatar) selected, the one you picked" '#55FF55'
      $qWait = [int]((Get-Date) - $script:QbT0).TotalSeconds; & $timAdd 'unity-ready' $qWait
      $cbName = $(if ($script:SendPick.display) { [string]$script:SendPick.display } else { [string]$b.avatar })
      if ($qWait -ge 60) { & $comeBack "$cbName is ready in Unity" 'Come back and click Build & Publish in Unity. The widget waits and catches the upload.' }
      $script:QbStage = 'ready'; $script:UpDone[3] = $true; & $upPaint
      $dn = $(if ($script:SendPick -and $script:SendPick.display) { [string]$script:SendPick.display } else { [string]$b.avatar })
      & $signNote "[v] $dn loaded in Unity · $($b.msg) · VRChat SDK open" '#55FF55'
      & $signNote 'Now click Build & Publish in Unity. The widget waits here and catches the upload.' '#FFFF55'
      $script:QbBtn.Content = '[v] READY · CLICK BUILD & PUBLISH IN UNITY'
      Write-Log 'WAOV-I81' "quick build: $($b.avatar) ready, user clicks Build & Publish"
      & $signFront $pr
    }
    if ($b -and $b.ok -and $b.uploaded) {
      $script:QbTimer.Stop(); $script:QbStage = 'uploaded'; $script:UpDone[4] = $true; & $upPaint
      $url = "https://vrchat.com/home/avatar/$($b.avtr)"; $script:QbUrl = $url
      if ($script:SendPick -and $script:SendPick.path) { $script:VrcCache[[string]$script:SendPick.path] = $true }
      & $signNote "[v] UPLOADED · $($b.avatar) · $($b.avtr)" '#55FF55'
      if ($script:QbLine) { $script:QbLine.Text = '[v] 100% · uploaded'; $script:QbLine.Foreground = '#55FF55' }
      $script:QbBtn.Content = '[v] UPLOADED'; $script:QbBtn.Background = '#1F6B3A'; $script:QbBtn.Foreground = '#E6E9F0'
      $o = & $upBtn 'SEE IT ON VRCHAT'; $o.Tag = $url; $o.Add_Click({ param($s) Play-Beep; & $openChrome ([string]$s.Tag) })
      Write-Log 'WAOV-I82' "quick build: uploaded $($b.avtr)"
      if ([string]$b.avatar -eq [string]$script:SendPick.name) { & $signNote "[v] ID CHECK 5 · the upload came from $($b.avatar), the one you picked" '#55FF55' } else { & $signNote "[X] ID CHECK 5 · the upload came from '$($b.avatar)', not '$($script:SendPick.name)'" '#FF5555' }
      try { $uf = Join-Path $env:LOCALAPPDATA 'WAOV\uploads.json'; $ul = @(); if (Test-Path $uf) { $ul = @(Get-Content $uf -Raw | ConvertFrom-Json) }
        $ul += [pscustomobject]@{ code = [string]$script:SendPick.name; display = [string]$script:SendPick.display; avtr = [string]$b.avtr; at = (Get-Date).ToString('s') }; ConvertTo-Json @($ul) | Set-Content $uf -Encoding UTF8 } catch { }
      $upName = $(if ($script:SendPick -and $script:SendPick.display) { [string]$script:SendPick.display } else { [string]$b.avatar })
      if (((Get-Date) - $script:QbT0).TotalSeconds -ge 60) { & $comeBack "$upName is live on VRChat" 'Come back to see it and start a NEW RUN.' }
      & $setRunDone $true "[v] Last run: $($b.avatar) uploaded · $($b.avtr)"
      $nr = & $upBtn 'RESET AND LAUNCH ANOTHER'; $nr.Add_Click({ Play-Beep; & $showNewRun })
      try { [void]$w.Activate(); $w.Topmost = $true; $w.Topmost = $false } catch { }
      return
    }
    if (((Get-Date) - $script:QbT0).TotalMinutes -ge 30) { $script:QbTimer.Stop(); & $signNote 'No upload seen in 30 min. Press QUICK BUILD again when you are ready.' '#C9BE6A'; $script:QbBtn.IsEnabled = $true; $script:QbBtn.Content = 'QUICK BUILD' }
    elseif (-not $b -and ((Get-Date) - $script:QbT0).TotalSeconds -ge 120 -and $script:QbStage -eq 'sent') { $script:QbStage = 'slow'; & $signNote 'Unity has not answered yet. Click the Unity window once so it refreshes.' '#C9BE6A' }
  }
  $upShow = {
    param([int]$step)
    if ($script:RunDone) { & $showNewRun; return }
    for ($k = 1; $k -lt $step; $k++) { if (-not $script:UpDone[$k]) { $step = $k; break } }   # never skip an unfinished step
    $script:UpStep = $step; $g.UpTabs.Visibility = $(if ($step -eq 1) { 'Visible' } else { 'Collapsed' }); & $upPaint
    $p = $script:SendPick
    switch ($step) {
      1 { $g.UpHead.Text = 'PICK WHAT TO UPLOAD'; $g.UpTabs.Visibility = 'Collapsed'; $g.UpBody.Children.Clear(); $script:UpChecks = @(); & $buildLibraryGrid $g.UpBody $true }
      2 {
        $g.UpHead.Text = 'SIGN IN TO VRCHAT'; $g.UpBody.Children.Clear()
        & $upText "Uploading: $($p.name)" '#E6E9F0' 15
        & $upText 'You sign in yourself inside the VRChat SDK. We never see or keep your password.' '#8C95A8' 13
        $b = & $upBtn 'START UNITY + SIGN IN'; $script:SignBtn = $b; $b.Add_Click({ param($s) Play-Beep; try { & $signStart } catch { Write-Log 'WAOV-E77' "sign in start: $($_.Exception.Message)"; & $signNote "[X] sign in could not start: $($_.Exception.Message)" '#FF5555'; $script:SignBtn.IsEnabled = $true; $script:SignBtn.Content = 'SIGN IN HERE' } })
        $script:SignBar = New-Object System.Windows.Controls.ProgressBar; $script:SignBar.Height = 14; $script:SignBar.Maximum = 100; $script:SignBar.Value = 0
        $script:SignBar.Foreground = '#FFFF55'; $script:SignBar.Background = '#2A2F3A'; $script:SignBar.BorderThickness = [System.Windows.Thickness]0; $script:SignBar.Margin = '0,4,0,6'
        [void]$g.UpBody.Children.Add($script:SignBar)
        $script:SignRows = New-Object System.Windows.Controls.StackPanel; $script:SignRowT = @{}; $script:SignShown = 0.0
        foreach ($st in $signStages) { $t = New-Object System.Windows.Controls.TextBlock; $t.FontSize = 13; $t.Foreground = '#8C95A8'; $t.Margin = '0,1,0,1'; $script:SignRowT[$st[0]] = $t; [void]$script:SignRows.Children.Add($t) }
        [void]$g.UpBody.Children.Add($script:SignRows)
        & $signPaint
        & $drawBuildRow
        try {
          $sf = Join-Path $env:LOCALAPPDATA 'WAOV/unity-status.json'
          if ((Test-Path $sf) -and (& $unityOpen)) { $st0 = Get-Content $sf -Raw | ConvertFrom-Json
            if ($st0.signedIn) { $script:UpDone[2] = $true; & $upPaint; $script:SignBtn.Content = $(if ($st0.name) { "[v] SIGNED IN as $($st0.name)" } else { '[v] SIGNED IN' }); $script:SignBtn.Background = '#1F6B3A'; $script:SignBtn.Foreground = '#E6E9F0'; $script:SignBtn.IsEnabled = $false
              $script:SignBar.Visibility = 'Collapsed'; $script:SignRows.Visibility = 'Collapsed'; $script:QbBtn.Background = '#FFFF55'; $script:QbBtn.Foreground = '#0B1430'; $script:QbHint.Text = 'Signed in. Press QUICK BUILD.' } }
        } catch { }
      }
      3 {
        $g.UpHead.Text = 'FINAL CHECK'; $g.UpBody.Children.Clear()
        $rows = @(
          @('Unity 2022.3', [bool]$script:ToolState['Unity'], 'press GO on 1 CHECKS'),
          @('Creator Companion', [bool]$script:ToolState['CreatorCompanion'], 'press GO on 1 CHECKS'),
          @('VRChat SDK project', [bool](Test-SdkProject), 'add a project in Creator Companion'),
          @("$($p.name) unpacked", [bool]($p -and ([string]$p.path) -notmatch '^[a-z]+://' -and (Test-Path -LiteralPath ([IO.Path]::Combine([string]$p.path, 'unpacked.json')))), 'run LOCAL SYNC on the DOWNLOAD page'))
        $all = $true
        foreach ($r in $rows) { if ($r[1]) { & $upText "[v] $($r[0])" '#55FF55' 15 } else { $all = $false; & $upText "[X] $($r[0]) · $($r[2])" '#FF5555' 15 } }
        if ($p.kind -ne 'item') { $up = & $vrcUploaded ([string]$p.path) $p.kind; & $upText $(if ($up) { 'VRChat: already uploaded once, this updates it' } else { 'VRChat: first upload' }) '#C9BE6A' 13 }
        if ($all) {
          $b = & $upBtn 'OPEN UNITY'
          $b.Add_Click({ Play-Beep; $h = Get-HubExe; if ($h) { Start-Process $h } else { Start-Process 'https://unity.com/download' }; Write-Log 'WAOV-I64' "upload: Unity opened for $($script:SendPick.name)"; $script:UpDone[3] = $true; & $upShow 4 })
          & $upText 'In Unity: Builder tab, then Build and Publish yourself.' '#8C95A8' 13
        } else { & $upText 'Fix the red rows, then come back.' '#FF5555' 13 }
      }
      4 {
        $g.UpHead.Text = 'SEE IT ON VRCHAT'; $g.UpBody.Children.Clear()
        $label = @{ avi = 'MY AVATARS'; world = 'MY WORLDS'; item = 'MY ITEMS' }[[string]$p.kind]
        & $upText "After Build and Publish, $($p.name) shows on your VRChat page." '#E6E9F0' 15
        $b = & $upBtn "OPEN $label"; $b.Tag = $vrcPage[[string]$p.kind]
        $b.Add_Click({ param($s) Play-Beep; & $openChrome ([string]$s.Tag); $script:VrcCache.Remove([string]$script:SendPick.path); $script:UpDone[4] = $true; & $upPaint; Write-Log 'WAOV-I72' "upload: opened $($s.Tag)" })
      }
    }
  }
  $g.U1.Add_Click({ Play-Beep; $script:UpSlider = 1; & $upList }); $g.U2.Add_Click({ Play-Beep; $script:UpSlider = 2; & $upList }); $g.U3.Add_Click({ Play-Beep; $script:UpSlider = 3; & $upList })
  $g.UpPrep.Add_Click({ Play-Beep; & $upShow 1 }); $g.UpSign.Add_Click({ Play-Beep; & $upShow 2 })
  $g.UpFinal.Add_Click({ Play-Beep; & $upShow 3 }); $g.UpSee.Add_Click({ Play-Beep; & $upShow 4 })

  $g.Upload.Add_Click({
    Play-Beep
    if (-not $script:UpArmed) {
      $script:UpArmed = $true
      $sdk = Test-SdkProject
      $lines = @(
        $(if ($script:ToolState['Unity']) { '[v] Unity' } else { '[X] Unity' }),
        $(if ($script:ToolState['CreatorCompanion']) { '[v] VCC' } else { '[X] VCC' }),
        $(if ($sdk) { '[v] SDK project' } else { '[X] SDK project' }))
      $g.UpCheck.Text = ($lines -join "`n")
      $g.Upload.Content = 'UPLOAD 2/2'
      Write-Log 'WAOV-I62' 'upload click 1: readiness shown, buyer signs in to VRChat themselves'
      return
    }
    $script:UpArmed = $false; $g.Upload.Content = 'UPLOAD 1/2'
    Write-Log 'WAOV-I64' 'upload click 2: opening Unity Hub, buyer signs in and publishes themselves'
    $h = Get-HubExe; if ($h) { Start-Process $h } else { Start-Process 'https://unity.com/download' }
  })
  $g.FindDrive.Add_Click({ Play-Beep; Start-Process $(if ($DriveLink -match '^https://drive\.google\.com/') { $DriveLink } else { 'https://drive.google.com/drive/search?q=AVI-' }); Write-Log 'WAOV-I65' 'search drive opened in the browser' })
  $g.UpGo.Add_Click({ Play-Beep; & $go 4 })
  $g.OpenHub.Add_Click({ Play-Beep; $h = Get-HubExe; if ($h) { Start-Process $h } else { Start-Process 'https://unity.com/download' } })
  $g.OpenVrc.Add_Click({ Play-Beep; Start-Process 'https://vrchat.com/home/avatars' })

  $blink = New-Object System.Windows.Threading.DispatcherTimer; $blink.Interval = [TimeSpan]::FromMilliseconds(500)
  $blink.Add_Tick({ if ($g.Cursor.Opacity -gt 0) { $g.Cursor.Opacity = 0 } else { $g.Cursor.Opacity = 1 } }); $blink.Start()

  if (-not $script:ToolState.Count) { [void](Step-Check) }
  & $render1
  & $typeIn $g.Slide1
  $w.Add_ContentRendered({ Fade-In $g.Root })
  if ($AutoGo) { $w.Add_ContentRendered({ $g.Go.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }) }
  if ($SnapDir) {
    $script:snap = New-Object System.Windows.Threading.DispatcherTimer; $script:snap.Interval = [TimeSpan]::FromSeconds(2.6)
    $script:snapStep = 0
    $script:Acts = @(
      { Save-Snap $w $(if ($AutoGo) { 'menu-1-installing.png' } else { 'menu-1-checks.png' }) },
      { Save-Snap $w 'menu-1-done.png'; & $go 2; & $syncNow
        if ($TestLink) { $g.LinkBox.Text = $TestLink; & $startFetch $TestLink $false '' } },
      { $g.Sync.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) },
      { Save-Snap $w 'menu-2-downloads.png'; if ($g.Upload.IsEnabled) { $g.Upload.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) } },
      { Save-Snap $w 'menu-2-uptile.png'; if ($script:HasMap) { & $go 3; if ($script:AviChoices.Count) { $g.AviList.SelectedIndex = 0 }; if ($script:ItemChoices.Count) { $g.ItemList.SelectedIndex = 0 } } else { & $go 4 } },
      { if ($script:HasMap) { Save-Snap $w 'menu-3-map.png'; $script:MapSel.avi = @(& $listAssets 'avi')[0]; $script:MapSel.item = @(& $listAssets 'item')[0]; & $showMode 'map' } },
      { if ($script:HasMap) { Save-Snap $w 'menu-3-mapgo.png'; & $showMode 'mine' } },
      { if ($script:HasMap) { Save-Snap $w 'menu-3-mine.png' }; & $go 4 },
      { Save-Snap $w 'menu-4-prepare.png'; $pk = @(& $listAssets 'avi')[0]; if ($pk) { $script:SendPick = [pscustomobject]@{ name = $pk.name; path = $pk.path; when = $pk.when; kind = 'avi' }; $script:UpDone[1] = $true }; & $upShow 2 },
      { Save-Snap $w 'menu-4-signin.png'; $script:UpDone[2] = $true; & $upShow 3 },
      { Save-Snap $w 'menu-4-check.png'; $script:UpDone[3] = $true; & $upShow 4 },
      { Save-Snap $w 'menu-4-vrchat.png'; $script:snap.Stop(); $w.Close() }
    )
    $script:snap.Add_Tick({
      if ($script:snapStep -ge 1 -and $script:QTimer2 -and $script:QTimer2.IsEnabled) { return }                     # wait for the install queue
      if ($script:snapStep -ge 2 -and $script:FetchProc -and -not $script:FetchFinished) { return }                   # wait for the Drive run
      if (($script:AviTimer -and $script:AviTimer.IsEnabled) -or ($script:SyncTimer -and $script:SyncTimer.IsEnabled)) { return }                                                 # wait for the avatar tiles
      & $script:Acts[$script:snapStep]; $script:snapStep++
    })
    $script:snap.Start()
  }
  # 3.20: a stray error inside any click or timer is logged and swallowed, it never closes the widget
  $w.Dispatcher.Add_UnhandledException({ param($sd, $ev) try { Write-Log 'WAOV-E79' "kept open after: $($ev.Exception.Message)" } catch { }; $ev.Handled = $true })
  [void]$w.ShowDialog()
}

if ($Menu) { Show-Menu; return }

# ---------- loading window (install) ----------
$lx = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
  Title="We Are One Voice" Width="1100" Height="614" WindowStyle="None" ResizeMode="NoResize" WindowStartupLocation="CenterScreen"
  Background="#000000" TextOptions.TextRenderingMode="Aliased" TextOptions.TextFormattingMode="Display" FontFamily="Consolas">
  <Grid x:Name="Root" Opacity="0">
    <Image x:Name="Base" Stretch="Fill" RenderOptions.BitmapScalingMode="NearestNeighbor"/>
    <Canvas x:Name="Band" Height="106" VerticalAlignment="Bottom" ClipToBounds="True">
      <Rectangle Canvas.Left="40" Canvas.Top="58" Width="760" Height="26" Stroke="#FFFFFF" StrokeThickness="3"/>
      <StackPanel x:Name="Blocks" Orientation="Horizontal" Canvas.Left="46" Canvas.Top="64"/>
      <Image x:Name="Trail" Canvas.Top="14" Height="28" Stretch="Fill" RenderOptions.BitmapScalingMode="NearestNeighbor"/>
      <Image x:Name="Cat" Canvas.Top="4" Width="64" Height="44" RenderOptions.BitmapScalingMode="NearestNeighbor"/>
      <TextBlock x:Name="Loading" Text="L O A D I N G" Canvas.Left="830" Canvas.Top="56" FontSize="24" FontWeight="Bold" Foreground="#FFFF55"/>
      <TextBlock x:Name="Status" Canvas.Left="46" Canvas.Top="88" FontSize="11" Foreground="#AAAAAA"/>
      <Button x:Name="Mute" Canvas.Left="990" Canvas.Top="8" Content="MUTE" Style="{DynamicResource Px}" FontSize="12" Padding="8,3"/>
      <TextBlock x:Name="LStamp" Canvas.Left="992" Canvas.Top="62" FontSize="16" FontWeight="Bold" Foreground="#55FFFF"/>
    </Canvas>
  </Grid>
</Window>
'@
$lw = New-Xaml $lx
$lw.Resources.MergedDictionaries.Add((New-Xaml $Styles))
try { $lw.Icon = Img 'waov.ico' } catch { }
$L = @{}; foreach ($n in 'Root','Base','Band','Blocks','Trail','Cat','Loading','Status','Mute','LStamp') { $L[$n] = $lw.FindName($n) }
$L.LStamp.Text = "v$KitVersion"
$L.Base.Source = Img 'base.png'
$L.Trail.Source = Img 'trail.png'
$catFrames = @(0..3 | ForEach-Object { Img "cat-$_.png" })
$L.Cat.Source = $catFrames[0]
$L.Mute.Add_Click({
  $script:Muted = -not $script:Muted
  if ($script:Muted) { $L.Mute.Content = 'SOUND'; if ($script:Music) { $script:Music.Stop() } } else { $L.Mute.Content = 'MUTE'; if ($script:Music) { $script:Music.PlayLooping() } }
})

Write-Log 'WAOV-I01' "launcher started, kit $KitVersion, from $Here"
$Steps = @(
  @{ Name = 'checking the installed version'; Do = { Step-Version } },
  @{ Name = 'making your WAOV assets folders'; Do = { Step-Folders } },
  @{ Name = 'copying your asset zip'; Do = { Step-ZipCopy } },
  @{ Name = 'installing the launcher'; Do = { Step-Kit } },
  @{ Name = 'checking tools, VRChat SDK and pairing'; Do = { Step-Check -Verify } }
)
$script:stepIx = 0; $script:progress = 0.0; $script:frame = 0; $script:failed = $false
$blockCount = 30

$anim = New-Object System.Windows.Threading.DispatcherTimer
$anim.Interval = [TimeSpan]::FromMilliseconds(90)
$anim.Add_Tick({
  # target progress follows the real steps; the bar eases toward it
  $target = [math]::Min(1.0, ($script:stepIx / $Steps.Count))
  # 3.13: once every check is done the bar sprints to the end instead of crawling
  $stepUp = $(if ($script:stepIx -ge $Steps.Count) { 0.09 } else { 0.015 })
  # 3.19: eased glide instead of fixed steps, so the cat slows softly as it reaches each check
  if ($script:progress -lt $target) { $script:progress = [math]::Min($target, $script:progress + [math]::Max($stepUp * 0.4, ($target - $script:progress) * 0.22)) }
  $want = [int][math]::Floor($script:progress * $blockCount)
  $colors = '#FF5555','#FFFF55','#55FF55','#55FFFF','#5555FF','#FF55FF'
  while ($L.Blocks.Children.Count -lt $want) {
    $r = New-Object System.Windows.Shapes.Rectangle; $r.Width = 21; $r.Height = 14; $r.Margin = '0,0,4,0'
    $r.Fill = $colors[$L.Blocks.Children.Count % $colors.Count]; $r.Opacity = 0; [void]$L.Blocks.Children.Add($r)
    # 3.19: each block pops in with a quick fade
    $fa = New-Object System.Windows.Media.Animation.DoubleAnimation(0, 1, [TimeSpan]::FromMilliseconds(220)); $r.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $fa)
  }
  # 3.19: a soft shimmer runs along the filled blocks
  $nb = $L.Blocks.Children.Count; if ($nb -gt 0) { $sh = $script:frame % [math]::Max($nb, 1); for ($k = 0; $k -lt $nb; $k++) { $L.Blocks.Children[$k].Height = $(if ($k -eq $sh) { 16 } else { 14 }) } }
  $x = 40 + $script:progress * 700
  [System.Windows.Controls.Canvas]::SetLeft($L.Cat, $x)
  $tw = [math]::Min(160, [math]::Max(0, $x - 40)); $L.Trail.Width = $tw; [System.Windows.Controls.Canvas]::SetLeft($L.Trail, $x - $tw + 6)
  $script:frame++
  $L.Cat.Source = $catFrames[$script:frame % 4]
  # 3.19: the cat bobs 2 px and the trail breathes, slight motion only
  [System.Windows.Controls.Canvas]::SetTop($L.Cat, 4 + 2 * [math]::Sin($script:frame * 0.7))
  $L.Trail.Opacity = 0.8 + 0.2 * [math]::Sin($script:frame * 0.45)
  if ($script:frame % 6 -eq 0) { if ($L.Loading.Opacity -gt 0) { $L.Loading.Opacity = 0 } else { $L.Loading.Opacity = 1 } }
  if ($script:stepIx -ge $Steps.Count -and $script:progress -ge 1.0) {
    $anim.Stop()
    if ($SnapDir) { Save-Snap $lw 'loading.png' }
    $done = New-Object System.Windows.Threading.DispatcherTimer; $done.Interval = [TimeSpan]::FromMilliseconds(150)
    $done.Add_Tick({ param($s, $e) $s.Stop(); $lw.Close() }); $done.Start()
  }
})

$work = New-Object System.Windows.Threading.DispatcherTimer
$work.Interval = [TimeSpan]::FromMilliseconds(300)
$work.Add_Tick({
  if ($script:stepIx -ge $Steps.Count) { $work.Stop(); return }
  $st = $Steps[$script:stepIx]
  $L.Status.Text = $st.Name + '...'
  try { $msg = & $st.Do; $L.Status.Text = [string]$msg }
  catch { $script:failed = $true; $L.Status.Text = 'problem: ' + $_.Exception.Message; Write-Log 'WAOV-E01' ($st.Name + ': ' + $_.Exception.Message) }
  $script:stepIx++
})

$lw.Add_ContentRendered({
  # opens black, fades in over 2 seconds; nothing moves or plays until the fade is done
  Fade-In $L.Root
  $startT = New-Object System.Windows.Threading.DispatcherTimer; $startT.Interval = [TimeSpan]::FromSeconds(1.6)
  $startT.Add_Tick({ param($s, $e) $s.Stop()
    # 3.8: the start music plays on the FIRST run only; after that it is off by default (SOUND button still turns it on)
    $musicFlag = Join-Path $AppRoot 'music-played.flag'
    if (-not $script:Muted -and $script:Music -and -not $SnapDir -and -not (Test-Path $musicFlag)) {
      try { $script:Music.PlayLooping() } catch { }
      try { New-Item -ItemType Directory -Path $AppRoot -Force | Out-Null; Set-Content -Path $musicFlag -Value (Get-Date).ToString('s') } catch { }
    }
    $anim.Start(); $work.Start() })
  $startT.Start()
})
[void]$lw.ShowDialog()
if ($script:Music) { try { $script:Music.Stop() } catch { } }
Show-Menu
