# Renders a text/log file as a terminal-style PNG for docs and posts.
#   ./scripts/screenshot.ps1 -In docs/evidence/03-replication.txt -Title "Cross-region replication" -Out docs/screenshots/03-replication.png
param(
    [Parameter(Mandatory)] [string] $In,
    [Parameter(Mandatory)] [string] $Title,
    [Parameter(Mandatory)] [string] $Out,
    [int] $Width = 1280
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Web

$lines = Get-Content -LiteralPath $In -Encoding UTF8
$body = ($lines | ForEach-Object {
    $l = [System.Web.HttpUtility]::HtmlEncode($_)
    if ($_ -match '^\s*(==|#)') { "<span class='h'>$l</span>" }
    elseif ($_ -match '\b(ERROR|FAIL|FAILED|DOWN|NOT SEEN)\b|HTTP/\S+ [45]\d\d|\s000\s') { "<span class='bad'>$l</span>" }
    elseif ($_ -match 'HTTP/\S+ 2\d\d|"status":"UP"|Apply complete') { "<span class='ok'>$l</span>" }
    else { $l }
}) -join "`n"

$titleHtml = [System.Web.HttpUtility]::HtmlEncode($Title)
$html = @"
<!DOCTYPE html><html><head><meta charset="utf-8"><style>
  body { margin:0; background:#0d1117; font-family: Consolas, 'Cascadia Mono', monospace; }
  .win { margin:24px; border-radius:10px; overflow:hidden; border:1px solid #30363d; }
  .bar { background:#161b22; padding:10px 14px; color:#c9d1d9; font: 600 15px 'Segoe UI', sans-serif; display:flex; gap:8px; align-items:center; }
  .dot { width:12px; height:12px; border-radius:50%; display:inline-block; }
  pre { margin:0; padding:16px 18px; color:#c9d1d9; font-size:15px; line-height:1.45; white-space:pre-wrap; word-break:break-all; background:#0d1117; }
  .h { color:#79c0ff; font-weight:bold; } .ok { color:#3fb950; } .bad { color:#f85149; }
</style></head><body><div class="win">
<div class="bar"><span class="dot" style="background:#ff5f56"></span><span class="dot" style="background:#ffbd2e"></span><span class="dot" style="background:#27c93f"></span>&nbsp;$titleHtml</div>
<pre>$body</pre></div></body></html>
"@

$tmp = Join-Path $env:TEMP ("shot-" + [guid]::NewGuid() + ".html")
[System.IO.File]::WriteAllText($tmp, $html, [System.Text.UTF8Encoding]::new($false))

# Rough height: wrapped lines * line height + chrome.
$charsPerLine = [math]::Floor(($Width - 90) / 8.3)
$rows = ($lines | ForEach-Object { [math]::Max(1, [math]::Ceiling($_.Length / $charsPerLine)) } | Measure-Object -Sum).Sum
$height = [int](120 + $rows * 22)

$browser = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
             "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
$outFull = [System.IO.Path]::GetFullPath((Join-Path (Get-Location) $Out))
New-Item -ItemType Directory -Force (Split-Path $outFull) | Out-Null
$profileDir = Join-Path $env:TEMP ("shot-profile-" + [guid]::NewGuid())
Start-Process -FilePath $browser -Wait -WindowStyle Hidden -ArgumentList @(
    '--headless=new', '--disable-gpu', '--hide-scrollbars', '--no-first-run', '--disable-extensions',
    '--force-device-scale-factor=2', "--user-data-dir=`"$profileDir`"",
    "--window-size=$Width,$height", "--screenshot=`"$outFull`"", "file:///$($tmp -replace '\\','/')")
Remove-Item $tmp
Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
if (-not (Test-Path $outFull)) { throw "Screenshot was not written: $outFull" }
"saved $Out"
