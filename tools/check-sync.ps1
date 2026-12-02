# check-sync.ps1 - WAOV DOWNLOAD ALL proof. Real checks only, prints a % and PASS or FAIL.
# For every zip in the WAOV Drive folder: is it filed, unpacked, listed and pictured on this PC?
# Read only: it never downloads, moves or deletes anything.
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$assets = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'WAOV assets'
$link = (Get-Content (Join-Path $repo 'launcher\drive.json') -Raw | ConvertFrom-Json).AvatarsLink
$folders = @{ AVI = 'WAOV avatars'; ITE = 'WAOV items'; WOR = 'WAOV worlds' }
$rx = '^(AVI|ITE|WOR)-\d{5}-\d{8}-\d{4}'

# 1. what the Drive folder holds (gdown list only, skip_download)
$py = @'
import sys, re, gdown, os
m = re.search(r'/folders/([-\w]{10,})', sys.argv[1])
for f in gdown.download_folder(id=m.group(1), output=os.devnull, quiet=True, use_cookies=False, skip_download=True) or []:
    p = getattr(f, 'path', None) or getattr(f, 'local_path', '') or str(f)
    if p.lower().endswith('.zip'): print(os.path.basename(p))
'@
$names = @(python -c $py $link 2>$null | Where-Object { $_ } | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_) -replace '\s*\(\d+\)$', '' } | Where-Object { $_ -match $rx } | Sort-Object -Unique)

$rows = @(); $pass = 0; $total = 0
$check = { param([string]$item, [string]$what, [bool]$ok) $script:total++; if ($ok) { $script:pass++ }; $script:rows += [pscustomobject]@{ Item = $item; Check = $what; Result = $(if ($ok) { 'PASS' } else { 'FAIL' }) } }

& $check 'Drive' 'folder lists WAOV zips' ($names.Count -gt 0)
foreach ($n in $names) {
  $d = Join-Path (Join-Path $assets $folders[$n.Substring(0, 3)]) $n
  $u = Join-Path $d 'unpacked.json'
  $j = $null; if (Test-Path -LiteralPath $u) { try { $j = Get-Content -LiteralPath $u -Raw | ConvertFrom-Json } catch { } }
  $zip = Join-Path $d "$n.zip"
  & $check $n 'filed in the right folder' (Test-Path -LiteralPath $d)
  & $check $n 'zip kept' (Test-Path -LiteralPath $zip)
  & $check $n 'unpacked.json readable' ([bool]$j)
  & $check $n 'asset folder has files' ([bool](Get-ChildItem -LiteralPath (Join-Path $d 'asset') -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1))
  & $check $n 'zip matches its sha256' ($j -and (Test-Path -LiteralPath $zip) -and ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -eq ([string]$j.sha256).ToUpper()))
  & $check $n 'feature image' (Test-Path -LiteralPath (Join-Path $d 'feature.png'))
}

$rows | Format-Table -AutoSize
$pct = if ($total) { [math]::Round(100 * $pass / $total) } else { 0 }
Write-Host ("{0} items on Drive · {1}/{2} checks · {3}%" -f $names.Count, $pass, $total, $pct)
if ($pct -eq 100) { Write-Host 'PASS' -ForegroundColor Green; exit 0 } else { Write-Host 'FAIL' -ForegroundColor Red; exit 1 }
