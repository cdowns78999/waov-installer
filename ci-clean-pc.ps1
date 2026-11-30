<#
  ci-clean-pc.ps1  -  runs inside the GitHub Action clean-pc-test.yml on a fresh Windows runner (2026-11-29).
  Opens the real menu with -AutoGo (GO pressed by itself, NO -DryRun, so winget really installs), saves the snaps,
  then reads the log: every tool row must end green (I10-I15 or I14 verified). Unity is SOFT: red only warns.
  Prints PASS or FAIL per row and exits 1 on any hard FAIL. Plain ASCII only (PowerShell 5.1).
#>
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$out = Join-Path $here 'ci-out'
$app = Join-Path $out 'app'; $docs = Join-Path $out 'docs'; $snaps = Join-Path $out 'snaps'
New-Item -ItemType Directory -Path $app, $docs, $snaps -Force | Out-Null
$kit = Join-Path $here 'launcher\Miles Installer and Updater.ps1'
& "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -STA -File $kit -Menu -AutoGo -NoUpdateCheck -NoSystem -SnapDir $snaps -AppRoot $app -DocsRoot $docs
$log = Get-ChildItem $app -Recurse -Filter *.log | Select-Object -First 1
if (-not $log) { Write-Host 'FAIL  no launcher log was written'; exit 1 }
$lines = Get-Content $log.FullName
$rows = @(
  @{ Label = 'VRChat Creator Companion'; Ok = 'WAOV-I10'; Soft = $false },
  @{ Label = 'Unity Hub';                Ok = 'WAOV-I11'; Soft = $false },
  @{ Label = 'Unity 2022.3.22f1';        Ok = 'WAOV-I12'; Soft = $true },
  @{ Label = 'Blender';                  Ok = 'WAOV-I13'; Soft = $false },
  @{ Label = 'Python 3.12 + gdown';      Ok = 'WAOV-I15'; Soft = $false }
)
$hard = 0
foreach ($r in $rows) {
  $green = $lines | Where-Object { ($_ -match $r.Ok) -or ($_ -match 'WAOV-I14' -and $_ -match [regex]::Escape($r.Label)) }
  if ($green) { Write-Host ("PASS  " + $r.Label) }
  elseif ($r.Soft) { Write-Host ("WARN  " + $r.Label + " (soft row, too big for a runner)") }
  else { Write-Host ("FAIL  " + $r.Label); $hard++ }
}
Write-Host '--- launcher log ---'; $lines | ForEach-Object { Write-Host $_ }
if ($hard) { Write-Host "FAIL  $hard row(s) did not turn green"; exit 1 }
Write-Host 'PASS  every hard row turned green'
