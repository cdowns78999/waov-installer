# One-time uninstaller, red X. Works for every version: it does not depend on the launcher, it only knows where the app lives.
# Wipes the app from this PC: install folder (with the private Chrome profile and saved data), shortcuts, link keys and the
# Apps list entry. The person's own documents folder is removed only if they tick the box.
#   -Product Amelia|WAOV   which app (the exe is built with it fixed)
#   -DryRun                list what would be removed, remove nothing
#   -Yes                   no window (tests); -KeepDocs / -WipeDocs pick the documents choice
#   -TestRoot <dir>        tests only: every path is moved under this folder
param([ValidateSet("Amelia", "WAOV")][string]$Product = "Amelia", [switch]$DryRun, [switch]$Yes, [switch]$WipeDocs, [string]$TestRoot = "", [switch]$FromTemp, [string]$Snap = "")
$ErrorActionPreference = "Continue"

# ---------- what each app put on the PC ----------
function P($p) { if ($TestRoot) { return (Join-Path $TestRoot ($p -replace '^[A-Za-z]:\\', '')) } $p }
$LA = $env:LOCALAPPDATA; $Desk = [Environment]::GetFolderPath("Desktop"); $Progs = [Environment]::GetFolderPath("Programs"); $Docs = [Environment]::GetFolderPath("MyDocuments")
if ($Product -eq "Amelia") {
  $Title = "Amelia Job Search"
  $Folders = @("$LA\AmeliaJobSearch", "$LA\AmeliaJobStation")
  $Files = @("$Desk\Amelia Job Search.lnk", "$Progs\Amelia Job Search.lnk")
  $Keys = @("HKCU:\Software\Classes\ameliajobs", "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\AmeliaJobSearch")
  $DocsDir = "$Docs\Resume"; $DocsLabel = "Also delete my Resume folder (Documents\Resume)"
  $ProcMatch = "AmeliaJobSearch"
} else {
  $Title = "We Are One Voice"
  $Folders = @("$LA\WAOV")
  $Files = @("$Desk\We Are One Voice.lnk", "$Progs\We Are One Voice.lnk", "$env:TEMP\waov-uninstall.log")
  $Keys = @("HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\WAOV")
  $DocsDir = "$Docs\WAOV assets"; $DocsLabel = "Also delete my WAOV assets folder (Documents\WAOV assets)"
  $ProcMatch = "\\WAOV\\"
}
$Folders = $Folders | ForEach-Object { P $_ }; $Files = $Files | ForEach-Object { P $_ }; $DocsDir = P $DocsDir
if ($TestRoot) { $Keys = @() }   # tests never touch the real registry

# ---------- run from a temp copy so the install folder can be removed (exe and ps1 both) ----------
$self = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
if (-not ($self -match '\\Uninstall[^\\]*\.exe$')) { $self = $PSCommandPath }
if (-not $FromTemp -and -not $DryRun -and $self) {
  $inside = $Folders | Where-Object { $self -like "$_*" }
  if ($inside) {
    $tmp = Join-Path $env:TEMP ("uninstall-" + [guid]::NewGuid().ToString("N") + [IO.Path]::GetExtension($self)); Copy-Item $self $tmp
    $a = @("-Product", $Product, "-FromTemp"); if ($Yes) { $a += "-Yes" }; if ($WipeDocs) { $a += "-WipeDocs" }
    if ($tmp -like "*.ps1") { Start-Process powershell -ArgumentList (@("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$tmp`"") + $a) } else { Start-Process $tmp -ArgumentList $a }
    exit
  }
}

function Plan { $o = @(); foreach ($f in $Folders) { if (Test-Path $f) { $o += "folder  $f" } }; foreach ($f in $Files) { if (Test-Path $f) { $o += "file    $f" } }
  foreach ($k in $Keys) { if (Test-Path $k) { $o += "key     $k" } }; $o }
if ($DryRun) { "WOULD REMOVE ($Title):"; Plan; "documents folder (only if ticked): $DocsDir"; exit 0 }

# ---------- classic 1999 uninstall screens (grey dialog, Yes/No, status list, progress bar, OK) ----------
function Wipe-All([scriptblock]$Tick) {
  $script:done = @()
  Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine -match $ProcMatch -and $_.CommandLine -notmatch 'Uninstall' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  & $Tick "Closing $Title..." $null; Start-Sleep -Milliseconds 800
  $targets = @($Folders) + @($Files); if ($WipeDocs) { $targets += $DocsDir }
  foreach ($t in $targets) {
    if (-not (Test-Path -LiteralPath $t)) { continue }
    & $Tick "Removing $t" $null
    for ($i = 0; $i -lt 3 -and (Test-Path -LiteralPath $t); $i++) { Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction SilentlyContinue; if (Test-Path -LiteralPath $t) { Start-Sleep -Milliseconds 700 } }
    if (-not (Test-Path -LiteralPath $t)) { $script:done += $t; & $Tick $null $t }
  }
  foreach ($k in $Keys) { if (Test-Path $k) { & $Tick "Removing registry entry $k" $null; Remove-Item $k -Recurse -Force -ErrorAction SilentlyContinue; if (-not (Test-Path $k)) { $script:done += $k; & $Tick $null $k } } }
  return @($targets + $Keys | Where-Object { Test-Path $_ })
}

if ($Yes) { $left = Wipe-All { param($a, $b) }; $r = if ($left.Count) { "FAIL" } else { "PASS" }; "$r removed=$($script:done.Count) left=$($left.Count)"; $left | ForEach-Object { "LEFT $_" }; exit $(if ($left.Count) { 1 } else { 0 }) }

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$grey = [Drawing.Color]::FromArgb(192, 192, 192); $ui = New-Object Drawing.Font("Microsoft Sans Serif", 8.25); $bold = New-Object Drawing.Font("Microsoft Sans Serif", 8.25, [Drawing.FontStyle]::Bold)
$ico = Join-Path (Split-Path $self) "uninstall.ico"
function New-Dlg($text, $w, $h) { $d = New-Object Windows.Forms.Form; $d.Text = $text; $d.ClientSize = New-Object Drawing.Size($w, $h); $d.StartPosition = "CenterScreen"; $d.FormBorderStyle = "FixedDialog"; $d.MaximizeBox = $false; $d.MinimizeBox = $false; $d.BackColor = $grey; $d.Font = $ui; if (Test-Path $ico) { $d.Icon = New-Object Drawing.Icon($ico) }; $d }
function New-Btn($text, $x, $y) { $b = New-Object Windows.Forms.Button; $b.Text = $text; $b.SetBounds($x, $y, 75, 23); $b.FlatStyle = "Standard"; $b.BackColor = $grey; $b.UseVisualStyleBackColor = $false; $b }

# screen 1: confirm
$d1 = New-Dlg "Confirm File Deletion" 400 150
$pic = New-Object Windows.Forms.PictureBox; $pic.SetBounds(14, 16, 32, 32); $pic.Image = [Drawing.SystemIcons]::Question.ToBitmap()
$q = New-Object Windows.Forms.Label; $q.Text = "Are you sure you want to completely remove '$Title' and all of its components?"; $q.SetBounds(58, 16, 330, 36)
$cb = New-Object Windows.Forms.CheckBox; $cb.Text = $DocsLabel; $cb.SetBounds(58, 60, 330, 20); $cb.Checked = $false
$y = New-Btn "&Yes" 120 108; $y.DialogResult = "Yes"; $n = New-Btn "&No" 205 108; $n.DialogResult = "No"
$d1.Controls.AddRange(@($pic, $q, $cb, $y, $n)); $d1.AcceptButton = $y; $d1.CancelButton = $n
if ($Snap) { $d1.Show(); [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 300; [Windows.Forms.Application]::DoEvents(); $bm = New-Object Drawing.Bitmap($d1.Width, $d1.Height); $d1.DrawToBitmap($bm, (New-Object Drawing.Rectangle(0, 0, $d1.Width, $d1.Height))); $bm.Save("$Snap-1.png"); $d1.Hide(); $cb.Checked = $false } elseif ($d1.ShowDialog() -ne "Yes") { exit 1 }
$WipeDocs = $cb.Checked

# screen 2: Remove Programs From Your Computer (status list + progress)
$d2 = New-Dlg "Remove Programs From Your Computer" 440 300
$h1 = New-Object Windows.Forms.Label; $h1.Text = "The Uninstall Wizard will remove the software '$Title' from your computer. Please wait while each of the following components is removed..."; $h1.SetBounds(12, 10, 416, 32)
$g = New-Object Windows.Forms.GroupBox; $g.Text = ""; $g.SetBounds(12, 46, 416, 150)
$rows = @("Shared program files", "Standard program files", "Folder items", "Program folders", "Program directories", "Registry entries")
$marks = @(); $i = 0; foreach ($r in $rows) { $m = New-Object Windows.Forms.Label; $m.SetBounds(16, 16 + $i * 21, 20, 18); $m.Font = $bold; $lab = New-Object Windows.Forms.Label; $lab.Text = $r; $lab.SetBounds(40, 16 + $i * 21, 360, 18); $g.Controls.AddRange(@($m, $lab)); $marks += $m; $i++ }
$st = New-Object Windows.Forms.Label; $st.SetBounds(12, 204, 416, 16); $st.AutoEllipsis = $true
$pb = New-Object Windows.Forms.ProgressBar; $pb.SetBounds(12, 224, 416, 18); $pb.Style = "Continuous"; $pb.Maximum = 100
$ok = New-Btn "OK" 353 260; $ok.Enabled = $false; $ok.DialogResult = "OK"
$d2.Controls.AddRange(@($h1, $g, $st, $pb, $ok)); $d2.AcceptButton = $ok
$total = [Math]::Max(1, (Plan).Count + 1); $step = 0
$Tick = { param($say, $gone) if ($say) { $st.Text = $say }; if ($gone) { $script:step++ }; $pb.Value = [Math]::Min(100, [int](($script:step / $total) * 100))
  $k = [Math]::Min($rows.Count - 1, [int](($pb.Value / 100) * $rows.Count)); for ($j = 0; $j -lt $k; $j++) { $marks[$j].Text = "✓" }; [Windows.Forms.Application]::DoEvents() }
$d2.Add_Shown({
  $left = Wipe-All $Tick
  $pb.Value = 100
  if ($left.Count) { $st.Text = "Some items could not be removed. Close any open window and run this again."; for ($j = 0; $j -lt $rows.Count - 1; $j++) { $marks[$j].Text = "✓" }; $marks[$rows.Count - 1].Text = "X" }
  else { foreach ($m in $marks) { $m.Text = "✓" }; $st.Text = "Uninstall successfully completed." }
  $ok.Enabled = $true; $ok.Focus()
  if ($Snap) { $bm = New-Object Drawing.Bitmap($d2.Width, $d2.Height); $d2.DrawToBitmap($bm, (New-Object Drawing.Rectangle(0, 0, $d2.Width, $d2.Height))); $bm.Save("$Snap-2.png"); $d2.Close() }
})
[void]$d2.ShowDialog()