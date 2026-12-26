# What an AI tool would get back, and how long it waits, for the same pages through Hamam, Playwright CLI and a plain request.
# No AI runs here. Characters / 4 is a rough count of tokens.
param([string]$Tool)
$ErrorActionPreference = 'Continue'
$out = (New-Item -ItemType Directory -Force out).FullName
$rows = [Collections.Generic.List[object]]::new()
$tasks = @(
    @{ id = 'wikipedia'; url = 'https://en.wikipedia.org/wiki/Battle_of_Midway'; want = 'Nagumo' }
    @{ id = 'ms-search'; url = 'https://learn.microsoft.com/en-us/search/?terms=ConvertFrom-Json%20DateKind'; want = 'PowerShell.Utility' }
    @{ id = 'ms-doc'; url = 'https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/convertfrom-json'; want = 'DateTimeOffset' }
    @{ id = 'github-releases'; url = 'https://github.com/Erlbon/Spoke-Struo/releases'; want = '9c6c2e1' }
    @{ id = 'archives'; url = 'https://www.archives.gov/research/military/ww2'; want = 'Research Room' }
    @{ id = 'loc-search'; url = 'https://www.loc.gov/search/?q=battle+of+midway'; want = 'June 4th' }
)
function Test-Check([string]$t) { $t -match 'Just a moment|verify you are human|Verifying you are|security verification|Enable JavaScript and cookies|captcha' }
function Add-Row($tool, $task, $what, [Diagnostics.Stopwatch]$sw, [string]$text, $want) {
    $rows.Add([pscustomobject]@{ tool = $tool; task = $task; what = $what; seconds = [math]::Round($sw.Elapsed.TotalSeconds, 2); chars = $text.Length; found = [bool]($want -and $text.Contains($want)); check = [bool](Test-Check $text) })
    [IO.File]::WriteAllText("$out\$tool-$task-$what.txt", $text)
}

# ---- Hamam
if ($Tool -eq 'hamam') {
$zip = "$env:RUNNER_TEMP\hamam.zip"; $dir = "$env:RUNNER_TEMP\hamam"
Invoke-WebRequest 'https://github.com/ecfc2015/hamam-browser-dev-docs/releases/download/v1.1.2/HamamBrowser_v1.1.2_Windows_x64.zip' -OutFile $zip
$hash = (Get-FileHash $zip).Hash; "Hamam hash $hash"
if ($hash -ne '0CB3265B7F822094CE6A5E58DACC5DB4416AF0780E0C2F0E63C093E231B3723F') { 'Hamam: the hash is not the published one' }
Expand-Archive $zip $dir
Get-ChildItem $dir -Recurse -File | Select-Object Name, Length
$exe = (Get-ChildItem $dir -Recurse -Filter *.exe | Select-Object -First 1).FullName
Get-AuthenticodeSignature $exe | Select-Object Status, StatusMessage | Format-List
$h = @{ Authorization = 'Bearer bench' }; $base = 'http://127.0.0.1:9229'
function Hamam([string]$method, [string]$path, $body) {
    try {
        $p = @{ Uri = "$base$path"; Method = $method; Headers = $h; TimeoutSec = 60; SkipHttpErrorCheck = $true }
        if ($body) { $p.Body = ($body | ConvertTo-Json); $p.ContentType = 'application/json' }
        $c = (Invoke-WebRequest @p).Content
        if ($c -is [string]) { $c } else { [Text.Encoding]::UTF8.GetString($c) }
    } catch { "ERROR $_" }
}
$sw = [Diagnostics.Stopwatch]::StartNew()
$p = Start-Process $exe -ArgumentList '--mcp', '--api-port=9229', '--api-token=bench', '--headless', '--profile=bench' -PassThru
do { Start-Sleep -Milliseconds 100; $s = Hamam GET '/api/status' } while ($s -like 'ERROR*' -and $sw.Elapsed.TotalSeconds -lt 60)
Add-Row hamam start status $sw $s 'version'
$s
foreach ($t in $tasks) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $all = Hamam POST '/api/navigate' @{ url = $t.url; include_markdown = $true }
    if (-not $all.Contains($t.want)) { Start-Sleep 3; $all += Hamam GET '/api/markdown' }
    Add-Row hamam $t.id answer $sw $all $t.want
    $sw = [Diagnostics.Stopwatch]::StartNew()
    Add-Row hamam $t.id controls $sw (Hamam GET '/api/dom-map') ''
}
$sw = [Diagnostics.Stopwatch]::StartNew()
Add-Row hamam loc-search pause-for-human $sw (Hamam POST '/api/pause-for-human' @{ reason = 'Please finish the check' }) ''
# search in a form
$sw = [Diagnostics.Stopwatch]::StartNew()
$a = Hamam POST '/api/navigate' @{ url = 'https://en.wikipedia.org/wiki/Main_Page' }
$b = Hamam POST '/api/type' @{ selector = 'input[name=search]'; text = 'Battle of Midway'; submit = $true }
Start-Sleep 3
$c = Hamam GET '/api/markdown'
Add-Row hamam form-search total $sw ($a + $b + $c) 'Nagumo'
$mem = (Get-CimInstance Win32_Process | Where-Object { $_.ProcessId -eq $p.Id -or $_.CommandLine -like '*hamam*' } | Measure-Object WorkingSetSize -Sum).Sum
"Hamam memory MB: $([math]::Round($mem/1MB))"
$p | Stop-Process -Force -ErrorAction SilentlyContinue

}
# ---- Playwright CLI, with the Edge that Windows has
if ($Tool -eq 'playwright') {
npm install -g @playwright/cli@0.1.27 2>&1 | Select-Object -Last 1
function Pw { (& playwright-cli @args 2>&1 | Out-String) }
$sw = [Diagnostics.Stopwatch]::StartNew()
$o = Pw open about:blank --browser=msedge
Add-Row playwright start open $sw $o ''
$o
foreach ($t in $tasks) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $nav = Pw goto $t.url
    $f = Pw find $t.want --max-results=3
    if ($f -notmatch 'Found \d+ match') { Start-Sleep 3; $f += Pw find $t.want --max-results=3 }
    Add-Row playwright $t.id answer $sw ($nav + $f) ''
    $rows[$rows.Count - 1].found = $f -match 'Found \d+ match'
    $sw = [Diagnostics.Stopwatch]::StartNew()
    Add-Row playwright $t.id page-text $sw (Pw --raw eval "() => (document.querySelector('main') || document.body).innerText") $t.want
    $sw = [Diagnostics.Stopwatch]::StartNew()
    Add-Row playwright $t.id whole-tree $sw (Pw snapshot) $t.want
}
$sw = [Diagnostics.Stopwatch]::StartNew()
$a = Pw goto https://en.wikipedia.org/wiki/Main_Page
$b = Pw fill 'input[name=search] >> nth=0' 'Battle of Midway' --submit
$c = Pw find Nagumo --max-results=3
Add-Row playwright form-search total $sw ($a + $b + $c) 'Nagumo'
Pw close | Out-Null
}

$rows | Export-Csv "$out\results.csv" -NoTypeInformation
$rows | Format-Table -AutoSize | Out-String -Width 160
