# Reads real pages through a real browser with web.ps1. For GitHub's test PC: it needs the network, and the browser installed.
param([Parameter(Mandatory)][string]$Browser)
$ErrorActionPreference = 'Stop'
$env:STRUO_HOME = Join-Path ([IO.Path]::GetTempPath()) ('struo-browser-' + [guid]::NewGuid().ToString('N'))
$web = Join-Path (Split-Path -Parent $PSScriptRoot) 'web.ps1'
New-Item -ItemType Directory -Force (Join-Path $env:STRUO_HOME 'web') | Out-Null
$settings = @{ browser = $Browser }
if ($env:HAMAM_PATH) { $settings.hamamPath = $env:HAMAM_PATH }
$settings | ConvertTo-Json | Set-Content (Join-Path $env:STRUO_HOME 'web\settings.json')
$fail = 0
function Read-Web([string]$what, [scriptblock]$good) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $o = & pwsh -NoProfile -File $web @args | Out-String   # through a pipe: a browser that held on to it would make this wait
    $ok = & $good $o $LASTEXITCODE
    if (-not $ok) { $script:fail++ }
    Write-Host ('{0}  {1}: {2:N1} s, {3} characters, exit {4}' -f $(if ($ok) { 'ok   ' } else { 'FAIL ' }), $what, $sw.Elapsed.TotalSeconds, $o.Length, $LASTEXITCODE)
    if (-not $ok) { Write-Host $o.Substring(0, [math]::Min(1200, $o.Length)) }
}
Read-Web 'first page, with the start' { param($o, $c) $c -eq 0 -and $o -like '*Struo 0.1.2*' } -Url 'https://github.com/Erlbon/Spoke-Struo/releases'
Read-Web 'find on a long page' { param($o, $c) $c -eq 0 -and $o -like '*DateTimeOffset*time(s)*' } -Url 'https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/convertfrom-json' -Find DateTimeOffset
Read-Web 'a page that fills in late, with & in the address' { param($o, $c) $c -eq 0 -and $o -like '*PowerShell.Utility*' } -Url 'https://learn.microsoft.com/en-us/search/?terms=ConvertFrom-Json%20DateKind&category=Reference' -Find 'PowerShell.Utility'
Read-Web 'the next page, short' { param($o, $c) $c -eq 0 -and $o -like '*World War II*' } -Url 'https://www.archives.gov/research/military/ww2'
Read-Web 'loc.gov: the text, or a stop' { param($o, $c) ($c -eq 3 -and $o -like 'NEEDS YOU*') -or ($c -eq 0 -and $o -like '*Midway*') } -Url 'https://www.loc.gov/search/?q=battle+of+midway'
Read-Web 'loc.gov again' { param($o, $c) $o -like 'REFUSED*' -or $c -eq 0 } -Url 'https://www.loc.gov/search/?q=midway'
. (Join-Path (Split-Path -Parent $web) 'common.ps1'); . (Join-Path (Split-Path -Parent $web) 'adapters\claude-code.ps1'); . (Join-Path (Split-Path -Parent $web) 'web-common.ps1')
# Showing the page to a person: it must be on the screen.
$null = & $WebBrowsers[$Browser].Open 'https://example.com/'
$null = & $WebBrowsers[$Browser].Show
Start-Sleep -Seconds 3
$windows = @(Get-Process | Where-Object { $_.MainWindowHandle -ne 0 -and $_.ProcessName -match 'Hamam|msedge' } | ForEach-Object { $_.ProcessName + ': ' + $_.MainWindowTitle })
if ($windows.Count) { Write-Host ('ok     shown: ' + ($windows -join '; ')) } else { $fail++; Write-Host 'FAIL   no window is shown' }
if ((& $WebBrowsers[$Browser].Read).text -notlike '*Example Domain*' -and (& $WebBrowsers[$Browser].Read).title -notlike '*Example*') { $fail++; Write-Host 'FAIL   the shown page cannot be read' }
$null = & $WebBrowsers[$Browser].Stop
Start-Sleep -Seconds 2
if (Get-Process HamamBrowser -ErrorAction SilentlyContinue) { $fail++; Write-Host 'FAIL   the browser still runs' } else { Write-Host 'ok     ended' }
exit $fail
