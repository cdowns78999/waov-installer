<#
  rethumb-zip.ps1 (2026-12-02, widget 3.44): swap ONLY thumbnail.png inside {CODE}-asset.zip of an existing outer {CODE}.zip.
  Every other file stays byte for byte. Used for existing Drive avatars that would not pass a full re-pack.
    powershell -File rethumb-zip.ps1 -Zip <outer.zip> -Thumb <new thumbnail.png> -Out <new outer.zip>
#>
param([Parameter(Mandatory)][string]$Zip, [Parameter(Mandatory)][string]$Thumb, [Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
Copy-Item $Zip $Out -Force
$outer = [IO.Compression.ZipFile]::Open($Out, 'Update')
try {
  $ae = @($outer.Entries | Where-Object { $_.FullName -match '-asset\.zip$' })[0]
  if (-not $ae) { throw 'no {CODE}-asset.zip inside' }
  $ms = New-Object IO.MemoryStream; $s = $ae.Open(); $s.CopyTo($ms); $s.Dispose()
  $inner = New-Object IO.Compression.ZipArchive($ms, [IO.Compression.ZipArchiveMode]::Update, $true)
  @($inner.Entries | Where-Object { $_.FullName -eq 'thumbnail.png' }) | ForEach-Object { $_.Delete() }
  $ne = $inner.CreateEntry('thumbnail.png'); $w = $ne.Open(); $b = [IO.File]::ReadAllBytes($Thumb); $w.Write($b, 0, $b.Length); $w.Dispose(); $inner.Dispose()
  $name = $ae.FullName; $ae.Delete(); $n2 = $outer.CreateEntry($name, [IO.Compression.CompressionLevel]::Optimal); $w2 = $n2.Open(); $ms.Position = 0; $ms.CopyTo($w2); $w2.Dispose()
} finally { $outer.Dispose() }
# read back
$o = [IO.Compression.ZipFile]::OpenRead($Out); $ae = @($o.Entries | Where-Object { $_.FullName -match '-asset\.zip$' })[0]; $ms = New-Object IO.MemoryStream; $s = $ae.Open(); $s.CopyTo($ms); $s.Dispose()
$i = New-Object IO.Compression.ZipArchive($ms); $t = @($i.Entries | Where-Object { $_.FullName -eq 'thumbnail.png' })[0]
"rethumbed $Out : outer $($o.Entries.Count) entries, inner $($i.Entries.Count), thumbnail $($t.Length) bytes"; $i.Dispose(); $o.Dispose()
