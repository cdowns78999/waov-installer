<#
  pack-zip.ps1  -  builds the outer {NAME}.zip for an m- run (2026-11-09).
    powershell -NoProfile -ExecutionPolicy Bypass -File pack-zip.ps1 -Name AVI-01300-11092026-1430 -AssetFolder <folder with the asset files> -OutDir <folder>
  Layout (install.txt section 1):  Miles Installer and Updater.exe, {NAME}-asset.zip, README.txt, launcher\, backup\, uninstall\
  Refuses to pack when the name breaks naming.txt or the kit .exe is missing (the zip would be BLOCKED).
  2.0: -Feature <image> puts feature.png inside {NAME}-asset.zip (the launcher shows it after the Drive download). Without one,
  an existing feature*.png / render*.png in the asset folder is used, else the launcher draws a card (WAOV-W63 warning here).
#>
param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$AssetFolder, [Parameter(Mandatory)][string]$OutDir, [string]$ReadmeTop = '', [string]$Feature = '')
$ErrorActionPreference = 'Stop'
$K = $PSScriptRoot
if ($Name -notmatch '^(AVI|ITE|WOR)-0[12][123]00-\d{8}-\d{4}$') { throw "name $Name does not match naming.txt" }
$exe = Join-Path $K 'Miles Installer and Updater.exe'
if (-not (Test-Path $exe)) { throw 'kit .exe missing: run build-kit.ps1 first (zip BLOCKED)' }
$unexe = Join-Path $K 'uninstall\Uninstall We Are One Voice.exe'
if (-not (Test-Path $unexe)) { throw 'uninstaller missing: uninstall\Uninstall We Are One Voice.exe (zip BLOCKED)' }

$stage = Join-Path $env:TEMP "waov-pack-$Name"
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Path $stage | Out-Null
if ($Feature) {
  if (-not (Test-Path $Feature)) { throw "feature image not found: $Feature" }
  Copy-Item $Feature (Join-Path $AssetFolder 'feature.png') -Force
}
if (-not (Get-ChildItem $AssetFolder -Recurse -Include 'feature*.png', 'render*.png', 'feature*.jpg' -ErrorAction SilentlyContinue)) {
  Write-Warning 'WAOV-W63: no feature image in the asset folder, the launcher will draw a generated card (use -Feature <image>)'
}
# 2026-12-02: every asset ships a VRChat thumbnail (black 1200x900 kit-assets\thumbnail.png) unless it has its own thumbnail.png
# 3.44 PER-AVATAR THUMBNAIL: no thumbnail.png, or still the global black square -> render THIS avatar in Blender
# (tools\thumb-render.py, 1200x900, head to toe). Black square only if Blender is missing or the render fails.
$thumb = Join-Path $AssetFolder 'thumbnail.png'; $blackHash = (Get-FileHash (Join-Path $K 'kit-assets\thumbnail.png')).Hash
if (-not (Test-Path $thumb) -or (Get-FileHash $thumb).Hash -eq $blackHash) {
  $bl = @(Get-ChildItem 'C:\Program Files\Blender Foundation' -Recurse -Filter 'blender.exe' -ErrorAction SilentlyContinue | Sort-Object FullName -Descending)[0]
  $pcf = @(Get-ChildItem $AssetFolder -Recurse -Filter '*.fbx' -ErrorAction SilentlyContinue | Sort-Object { $_.FullName -match '(?i)quest' })[0]
  if ($bl -and $pcf) { & $bl.FullName -b --factory-startup -noaudio -P (Join-Path $K 'tools\thumb-render.py') -- $pcf.FullName $thumb 2>&1 | Out-Null }
  if ((Test-Path $thumb) -and (Get-FileHash $thumb).Hash -ne $blackHash) { "thumbnail rendered from $($pcf.Name)" }
  else { Copy-Item (Join-Path $K 'kit-assets\thumbnail.png') $thumb -Force; Write-Warning 'WAOV-W67: thumbnail render failed (Blender missing?), black square used' }
}
# 2026-12-02 (--fix-the-review, PLUGGED): a rigged fbx (has a Hips bone) must carry real LeftShoulder + RightShoulder bones,
# named exactly like Unity HumanBodyBones, or the VRChat SDK review shows "Spine hierarchy missing elements: Shoulders"
foreach ($fb in @(Get-ChildItem $AssetFolder -Recurse -Filter '*.fbx' -ErrorAction SilentlyContinue)) {
  $tx = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($fb.FullName))
  if ($tx.Contains('Hips') -and -not ($tx.Contains('LeftShoulder') -and $tx.Contains('RightShoulder'))) { throw "check failed: $($fb.Name) is rigged but has no LeftShoulder/RightShoulder bone (see sdk-review-notes.txt)" }
}
# 2026-12-02 BUDGET (--fix-the-review): measure every rigged fbx in Blender and hold it to waov-comm\avatar-budget.txt.
# PC: > 70k triangles or > 16 material slots = Poor -> fail. Quest: > 15k triangles or > 2 slots = Poor -> fail (Quest hides Poor by default).
# A rigged avatar with no Quest fbx fails. Thigh angle < 165 or height outside 1.5-1.9 m = warning.
$blender = @(Get-ChildItem 'C:\Program Files\Blender Foundation' -Recurse -Filter 'blender.exe' -ErrorAction SilentlyContinue | Sort-Object FullName -Descending)[0]
$rigged = @(Get-ChildItem $AssetFolder -Recurse -Filter '*.fbx' -ErrorAction SilentlyContinue | Where-Object { [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($_.FullName)).Contains('Hips') })
if ($rigged.Count) {
  if (-not @($rigged | Where-Object { $_.FullName -match '(?i)quest' }).Count) { throw 'check failed: rigged avatar has no Quest fbx (avatar-budget.txt: QUEST file required)' }
  if (-not $blender) { Write-Warning 'WAOV-W64: Blender not found, budget not measured (avatar-budget.txt)' } else {
    foreach ($fb in $rigged) {
      $line = & $blender.FullName -b --factory-startup -noaudio -P (Join-Path $K 'tools\measure-avatar.py') -- $fb.FullName 2>&1 | Where-Object { "$_" -like 'RESULT *' } | Select-Object -First 1
      if (-not $line) { Write-Warning "WAOV-W64: could not measure $($fb.Name)"; continue }
      $m = ("$line".Substring(7)) | ConvertFrom-Json; $q = $fb.FullName -match '(?i)quest'
      $capT = $(if ($q) { 15000 } else { 70000 }); $capM = $(if ($q) { 2 } else { 16 })
      "budget $($fb.Name): $($m.tris) tris, $($m.material_slots) material slots, height $($m.height_m) m, thighs $($m.thigh_angle.Left)"
      if ($m.tris -gt $capT -or $m.material_slots -gt $capM) { throw "check failed: $($fb.Name) over budget ($($m.tris) tris / cap $capT, $($m.material_slots) material slots / cap $capM), see avatar-budget.txt" }
      if ($m.thigh_angle.Left -and [double]$m.thigh_angle.Left -lt 165) { Write-Warning "WAOV-W65: $($fb.Name) thigh angle $($m.thigh_angle.Left) (aim 170+, legs straight down)" }
      if ($m.height_m -lt 1.5 -or $m.height_m -gt 1.9) { Write-Warning "WAOV-W66: $($fb.Name) height $($m.height_m) m (aim 1.5-1.9)" }
    }
  }
}
Compress-Archive -Path (Join-Path $AssetFolder '*') -DestinationPath (Join-Path $stage "$Name-asset.zip")
Copy-Item $exe $stage
Copy-Item (Join-Path $K 'launcher') (Join-Path $stage 'launcher') -Recurse
Remove-Item (Join-Path $stage 'launcher\contact-sheet.png') -ErrorAction SilentlyContinue
Get-ChildItem (Join-Path $stage 'launcher') -Recurse -File | Where-Object { $_.Name -match '\.bak-|\.last-save$' } | Remove-Item -Force   # 2026-12-01: no backup copies in shipped zips
Get-ChildItem (Join-Path $stage 'launcher') -Recurse -Directory -Filter '__pycache__' | Remove-Item -Recurse -Force
Copy-Item (Join-Path $K 'backup') (Join-Path $stage 'backup') -Recurse
# 2026-11-30: one-time red X uninstaller, tucked in its own folder (exe + icon only)
New-Item -ItemType Directory -Path (Join-Path $stage 'uninstall') | Out-Null
Copy-Item $unexe, (Join-Path $K 'uninstall\uninstall.ico') (Join-Path $stage 'uninstall')
(($ReadmeTop, '', (Get-Content (Join-Path $K 'README-LAUNCHER.txt') -Raw)) -join "`r`n") | Set-Content (Join-Path $stage 'README.txt') -Encoding UTF8

New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$zip = Join-Path $OutDir "$Name.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip
Remove-Item $stage -Recurse -Force

# check: list it
Add-Type -AssemblyName System.IO.Compression.FileSystem
$z = [IO.Compression.ZipFile]::OpenRead($zip)
$names = $z.Entries.FullName; $z.Dispose()
foreach ($must in @('Miles Installer and Updater.exe', "$Name-asset.zip", 'README.txt', 'launcher/waov.ico', 'backup/Miles Installer and Updater.bat', 'uninstall/Uninstall We Are One Voice.exe')) {
  if (-not ($names -contains $must -or $names -contains ($must -replace '/', '\'))) { throw "check failed: $must missing from the zip" }
}
$z = [IO.Compression.ZipFile]::OpenRead($zip); $ae = $z.Entries | Where-Object { $_.FullName -eq "$Name-asset.zip" }; $ms = New-Object IO.MemoryStream; $st = $ae.Open(); $st.CopyTo($ms); $st.Close(); $z.Dispose()
$iz = New-Object IO.Compression.ZipArchive($ms); $hasThumb = [bool]($iz.Entries | Where-Object { $_.FullName -eq 'thumbnail.png' }); $iz.Dispose()
if (-not $hasThumb) { throw 'check failed: thumbnail.png missing from the asset zip' }
"packed $zip  ($([math]::Round((Get-Item $zip).Length / 1MB, 2)) MB, $($names.Count) entries, thumbnail.png inside the asset zip)"
