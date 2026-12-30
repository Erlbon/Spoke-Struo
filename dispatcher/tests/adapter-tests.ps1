# Tests for the Claude Code adapter (card 2753A) and the Allow gate (card 2754B's start). Run: pwsh -NoProfile -File adapter-tests.ps1
# Exit code = number of failed checks. No real prompt is run and no quota is spent: a stand-in program plays "claude".
# Needs PowerShell 7.5 or newer, on Windows.
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$src = Split-Path -Parent $here
. (Join-Path $src 'adapters\claude-code.ps1')
. (Join-Path $src 'adapters\agy.ps1')
. (Join-Path $src 'quota-limit.ps1')

$script:fail = 0
$script:count = 0
function Check([bool]$ok, [string]$what) {
    $script:count++
    if ($ok) { Write-Host ('ok    ' + $what) } else { $script:fail++; Write-Host ('FAIL  ' + $what) }
}

$tmp = Join-Path ([IO.Path]::GetTempPath()) ('struo-tests-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
$utf8 = New-Object Text.UTF8Encoding($false)
$inv = [Globalization.CultureInfo]::InvariantCulture
$ae = [string][char]0xE6; $oe = [string][char]0xF8; $aa = [string][char]0xE5   # the letters ae, o-slash and a-ring

try {
    # ---------------------------------------------------------------- the command line
    $c = Get-ClaudeCodeCommand
    Check ($c.command -eq 'claude') 'command is claude'
    Check ((@($c.args) -join ' ') -eq '-p --output-format json') 'default arguments: print mode, JSON output, no prompt'
    $c = Get-ClaudeCodeCommand -Model 'haiku' -MaxTurns 3 -PermissionMode 'acceptEdits' -AllowedTools 'Read', 'Grep' -MaxBudgetUsd 0.5
    $s = @($c.args) -join ' '
    Check ($s -like '*--model haiku*' -and $s -like '*--max-turns 3*' -and $s -like '*--permission-mode acceptEdits*') 'options reach the command line'
    Check ($s -like '*--allowedTools Read,Grep*' -and $s -like '*--max-budget-usd 0.5*') 'tools and budget reach the command line'

    # ---------------------------------------------------------------- the answer
    $ok = '{"type":"result","subtype":"success","is_error":false,"duration_ms":1234,"num_turns":2,"result":"Done.","session_id":"abc-123","total_cost_usd":0.0123}'
    $r = Read-ClaudeCodeResult -Text $ok
    Check ($r.ok -and -not $r.isError -and $r.text -eq 'Done.' -and $r.sessionId -eq 'abc-123' -and $r.numTurns -eq 2) 'a normal answer is read'
    $err = '{"type":"result","subtype":"error_max_turns","is_error":true,"result":"","session_id":"x"}'
    $r = Read-ClaudeCodeResult -Text $err
    Check ($r.ok -and $r.isError -and $r.subtype -eq 'error_max_turns') 'an error answer is flagged'
    $list = '[{"type":"system","subtype":"init"},{"type":"result","is_error":false,"result":"From a list."}]'
    $r = Read-ClaudeCodeResult -Text $list
    Check ($r.ok -and $r.text -eq 'From a list.') 'a list of events gives its result event'
    Check (-not (Read-ClaudeCodeResult -Text 'not json at all').ok) 'garbage is not an answer'
    Check (-not (Read-ClaudeCodeResult -Text '').ok) 'no output is not an answer'
    Check (-not (Read-ClaudeCodeResult -Text '{"hello":1}').ok) 'JSON without a result field is not an answer'

    # ---------------------------------------------------------------- the quota feed
    $five = 1797036000; $seven = 1797544800
    $json = '{"model":{"id":"x"},"rate_limits":{"five_hour":{"used_percentage":45,"resets_at":' + $five + '},"seven_day":{"used_percentage":27.5,"resets_at":' + $seven + '}}}'
    $now = [datetimeoffset]::FromUnixTimeSeconds($five - 3600)
    $q = ConvertFrom-ClaudeStatusLine -Json $json -Plan 'Max' -Now $now
    Check ($q.label -eq 'Claude Code CLI (Max)' -and $q.source -eq 'claude-code-cli') 'label carries the plan'
    Check ($q.fiveHour.usedPercent -eq 45 -and $q.sevenDay.usedPercent -eq 27.5) 'percentages are kept'
    Check (([datetimeoffset]::Parse($q.fiveHour.resetsAt, $inv)).ToUnixTimeSeconds() -eq $five) 'reset time round-trips through the text form'
    Check ((ConvertFrom-ClaudeStatusLine -Json $json -Now $now).label -eq 'Claude Code CLI') 'no plan: the label has none'
    Check ($null -eq (ConvertFrom-ClaudeStatusLine -Json '{"model":{}}')) 'JSON without rate_limits gives nothing'
    Check ($null -eq (ConvertFrom-ClaudeStatusLine -Json 'garbage')) 'garbage gives nothing'
    $one = ConvertFrom-ClaudeStatusLine -Json '{"rate_limits":{"five_hour":{"used_percentage":10,"resets_at":1797036000}}}' -Now $now
    Check ($one.fiveHour.usedPercent -eq 10 -and $null -eq $one.sevenDay) 'one window alone is fine'

    $none = ConvertFrom-ClaudeStatusLine -Json '{"rate_limits":{"five_hour":{"used_percentage":null,"resets_at":1797036000},"seven_day":{"used_percentage":27}}}' -Now $now
    Check ($null -eq $none.fiveHour -and $none.sevenDay.usedPercent -eq 27) 'an empty percentage is unknown, not 0'

    $qpath = Join-Path $tmp 'quota\claude-code-cli.json'
    # Times written in another time zone than this PC's (PowerShell 7 drops the zone when it reads a date from JSON by itself).
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $qpath) | Out-Null
    [IO.File]::WriteAllText($qpath, '{"schema":1,"writtenAt":"2026-12-12T00:00:00+05:30","fiveHour":{"usedPercent":45,"resetsAt":"2026-12-12T01:40:00+05:30"}}', $utf8)
    $z = Get-ClaudeQuota -Path $qpath -Now ([datetimeoffset]::Parse('2026-12-11T19:00:00Z', $inv))
    Check ($z.ageSeconds -eq 1800 -and -not $z.fiveHour.resetPassed -and [datetimeoffset]::Parse($z.fiveHour.resetsAt, $inv) -eq [datetimeoffset]::Parse('2026-12-11T20:10:00Z', $inv)) 'the time zone of a time in the quota file is kept'
    Remove-Item -LiteralPath $qpath -Force
    $u = Get-ClaudeQuota -Path $qpath -Now $now
    Check ($u.state -eq 'unknown' -and $null -eq $u.fiveHour) 'no file: unknown, no number'
    Write-ClaudeQuotaFile -Quota $q -Path $qpath
    Check (-not (Test-Path -LiteralPath ($qpath + '.tmp'))) 'no temporary file is left'
    $g = Get-ClaudeQuota -Path $qpath -Now ($now.AddSeconds(90))
    Check ($g.state -eq 'ok' -and $g.fiveHour.usedPercent -eq 45 -and $g.ageSeconds -eq 90) 'a fresh file shows its numbers and its age'
    Check ($g.label -eq 'Claude Code CLI (Max)' -and $g.plan -eq 'Max') 'label and plan come back'
    $after = [datetimeoffset]::FromUnixTimeSeconds($five + 60)
    $g = Get-ClaudeQuota -Path $qpath -Now $after
    Check ($g.fiveHour.resetPassed -and $null -eq $g.fiveHour.usedPercent) 'a window that has reset shows no old number'
    Check ((-not $g.sevenDay.resetPassed) -and $g.sevenDay.usedPercent -eq 27.5) 'the other window is still good'
    [IO.File]::WriteAllText($qpath, '{ broken', $utf8)
    Check ((Get-ClaudeQuota -Path $qpath -Now $now).state -eq 'unknown') 'a broken file is unknown'
    [IO.File]::WriteAllText($qpath, '{"schema":99}', $utf8)
    Check ((Get-ClaudeQuota -Path $qpath -Now $now).state -eq 'unknown') 'an unknown format is unknown'

    # ---------------------------------------------------------------- agy: command line, input, answer, quota (shapes read from agy 1.5.30)
    $c = Get-AgyCommand
    Check ($c.command -eq 'agy' -and (@($c.args) -join ' ') -eq '--input-format stream-json --output-format stream-json') 'agy: default arguments read the prompt from stdin and print JSON events'
    $s = @((Get-AgyCommand -Model 'claude-sonnet-5-5-low' -Mode 'plan').args) -join ' '
    Check ($s -like '*--model claude-sonnet-5-5-low*' -and $s -like '*--mode plan*') 'agy: model and mode reach the command line'
    $s = @((Get-AgyCommand -Mode 'plan' -ApproveEverything).args) -join ' '
    Check ($s -like '*--dangerously-skip-permissions*' -and $s -notlike '*--mode*') 'agy: approve everything replaces the mode'

    $agyPrompt = 'Hei ' + $ae + $oe + $aa + ' "quoted"' + "`n" + 'second line'
    $in = ConvertTo-AgyInput $agyPrompt
    $ev = $in.TrimEnd() | ConvertFrom-Json
    Check ($in.EndsWith("`n") -and $ev.event -eq 'user' -and $ev.message.content -eq $agyPrompt) 'agy: the prompt goes in as one JSON line and comes back unchanged'

    $agyOk = '{"event":"init","conversation_id":"c1","init":{"cwd":"x"}}' + "`n" + '{"event":"step_update","step_update":{"step_index":1}}' + "`n" +
        '{"event":"result","result":{"conversation_id":"c1","status":"SUCCESS","response":"ok\n","duration_seconds":2.5,"num_turns":1,"usage":{"total_tokens":10}}}' + "`n"
    $r = Read-AgyResult -Text $agyOk
    Check ($r.ok -and -not $r.isError -and $r.text -eq "ok`n" -and $r.sessionId -eq 'c1' -and $r.numTurns -eq 1 -and $r.durationMs -eq 2500 -and $r.subtype -eq 'SUCCESS') 'agy: a normal answer is read from the result event'
    $agyBad = '{"event":"result","result":{"conversation_id":"","status":"ERROR","response":"","error":"model x is not recognized\nAvailable models: y","num_turns":0}}'
    $r = Read-AgyResult -Text $agyBad
    Check ($r.ok -and $r.isError -and $r.subtype -eq 'ERROR: model x is not recognized') 'agy: an ERROR status is flagged, with the first line of its error'
    Check (-not (Read-AgyResult -Text '{"event":"init","conversation_id":"c1"}').ok) 'agy: output without a result event is not an answer'
    Check (-not (Read-AgyResult -Text '').ok) 'agy: no output is not an answer'

    $usage = '{"conversation_id":"","status":"SUCCESS","response":"","command":{"name":"usage","data":{"groups":[' +
        '{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","window":"weekly","remaining_fraction":0.16,"reset_time":"2099-12-19T19:02:42Z"},{"id":"gemini-5h","window":"5h","remaining_fraction":0.55,"reset_time":"2099-12-13T19:41:18Z"}]},' +
        '{"name":"Claude and GPT models","buckets":[{"id":"3p-weekly","window":"weekly","remaining_fraction":0.5,"reset_time":"2099-12-20T10:52:34Z"},{"id":"3p-5h","window":"5h","remaining_fraction":1}]}]}}}'
    $uq = ConvertFrom-AgyUsage -Json $usage
    $gem = $uq | Where-Object { $_.source -eq 'agy-gemini' }
    $cla = $uq | Where-Object { $_.source -eq 'agy-claude' }
    Check ($uq.Count -eq 2 -and $gem.sevenDay.usedPercent -eq 84 -and $gem.fiveHour.usedPercent -eq 45) 'agy quota: what is left becomes what is used'
    Check (([datetimeoffset]::Parse($gem.fiveHour.resetsAt, $inv)).UtcDateTime -eq [datetime]::Parse('2099-12-13T19:41:18Z').ToUniversalTime()) 'agy quota: the reset time is kept'
    Check ($cla.fiveHour.usedPercent -eq 0 -and $null -eq $cla.fiveHour.resetsAt -and $cla.sevenDay.usedPercent -eq 50) 'agy quota: a window with no reset time is kept without one'
    $badReset = $usage.Replace('2099-12-13T19:41:18Z', 'not a time')
    $bq = ConvertFrom-AgyUsage -Json $badReset
    Check ($null -eq ($bq | Where-Object { $_.source -eq 'agy-gemini' }).fiveHour.resetsAt -and ($bq | Where-Object { $_.source -eq 'agy-gemini' }).fiveHour.usedPercent -eq 45) 'agy quota: an unreadable reset time is kept as none, not an error'
    Check ($null -eq (ConvertFrom-AgyUsage -Json 'garbage') -and $null -eq (ConvertFrom-AgyUsage -Json '{"command":{"data":{"groups":[]}}}')) 'agy quota: garbage or no groups gives nothing'

    # A stand-in agy on the path: prints the usage JSON and counts its calls. LOCALAPPDATA points at an empty folder so a real agy is never found.
    $fakeBin = Join-Path $tmp 'fakeagy'
    New-Item -ItemType Directory -Force -Path $fakeBin | Out-Null
    [IO.File]::WriteAllText((Join-Path $fakeBin 'usage.json'), $usage, $utf8)
    [IO.File]::WriteAllText((Join-Path $fakeBin 'agy.cmd'), "@echo off`r`necho x>> `"%~dp0calls.txt`"`r`ntype `"%~dp0usage.json`"`r`n", [Text.Encoding]::ASCII)
    $oldPath0 = $env:PATH; $oldLocal0 = $env:LOCALAPPDATA; $oldHome0 = $env:STRUO_HOME
    try {
        $env:STRUO_HOME = Join-Path $tmp 'agyhome'
        $env:LOCALAPPDATA = Join-Path $tmp 'nolocal'
        $env:PATH = $oldPath0
        Check ($null -eq (Get-AgyPath)) 'agy: not installed = no path'
        New-Item -ItemType Directory -Force -Path (Join-Path $env:LOCALAPPDATA 'agy\bin') | Out-Null
        [IO.File]::WriteAllText((Join-Path $env:LOCALAPPDATA 'agy\bin\agy.exe'), '', $utf8)
        Check ((Get-AgyPath) -like '*agy\bin\agy.exe') 'agy: found in its install folder when the PATH has not been updated'
        Remove-Item -LiteralPath (Join-Path $env:LOCALAPPDATA 'agy') -Recurse -Force
        $env:PATH = $fakeBin + ';' + $oldPath0
        Check ((Update-AgyQuota) -eq $true) 'agy quota: the files are written from agy usage --json'
        $g1 = Get-ClaudeQuota -Path (Get-QuotaFilePath 'agy-gemini')
        $g2 = Get-ClaudeQuota -Path (Get-QuotaFilePath 'agy-claude')
        Check ($g1.state -eq 'ok' -and $g1.sevenDay.usedPercent -eq 84 -and $g2.state -eq 'ok' -and $g2.label -like '*Claude*') 'agy quota: both files read back as quota'
        $null = Update-AgyQuota
        Check (@(Get-Content -LiteralPath (Join-Path $fakeBin 'calls.txt')).Count -eq 1) 'agy quota: asked again within 5 minutes it does not call agy again'
    } finally {
        $env:PATH = $oldPath0; $env:LOCALAPPDATA = $oldLocal0
        if ($null -eq $oldHome0) { Remove-Item Env:\STRUO_HOME -ErrorAction SilentlyContinue } else { $env:STRUO_HOME = $oldHome0 }
    }

    # ---------------------------------------------------------------- the status-line script, as Claude Code runs it
    $psExe = (Get-Process -Id $PID).Path
    $ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $home1 = Join-Path $tmp 'home1'
    $oldHome = $env:STRUO_HOME; $oldPath = $env:PATH
    try {
        $env:STRUO_HOME = $home1
        $env:PATH = Split-Path -Parent $psExe      # no claude on the path: the plan lookup finds nothing
        $stdin = '{"rate_limits":{"five_hour":{"used_percentage":12,"resets_at":4102444800},"seven_day":{"used_percentage":34,"resets_at":4102444800}}}'
        $null = $stdin | & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $src 'adapters\claude-statusline.ps1')
        Check ($LASTEXITCODE -eq 0) 'status-line script exits 0'
        $g = Get-ClaudeQuota
        Check ($g.state -eq 'ok' -and $g.fiveHour.usedPercent -eq 12 -and $g.sevenDay.usedPercent -eq 34) 'status-line script writes the quota file'
        Check ($g.label -eq 'Claude Code CLI') 'no plan found: no plan in the label'

        # Roda's quota strip and an older status-line setting: the script also works in Windows PowerShell 5.1.
        Remove-Item -LiteralPath (Get-ClaudeQuotaPath) -Force
        $null = $stdin | & $ps51 -NoProfile -ExecutionPolicy Bypass -File (Join-Path $src 'adapters\claude-statusline.ps1')
        Check ((Get-ClaudeQuota).sevenDay.usedPercent -eq 34) 'status-line script also works in Windows PowerShell 5.1'
        [IO.File]::WriteAllText((Get-ClaudeQuotaPath), '{ broken', $utf8)
        $null = $stdin | & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $src 'adapters\claude-statusline.ps1')
        Check ((Get-ClaudeQuota).fiveHour.usedPercent -eq 12) 'status-line script writes a damaged quota file anew'

        # A plan checked less than a day ago is kept without asking claude again.
        $keep = ConvertFrom-ClaudeStatusLine -Json $stdin -Plan 'Max'
        $keep['planCheckedAt'] = [datetimeoffset]::Now.ToString('yyyy-MM-ddTHH:mm:sszzz', $inv)
        Write-ClaudeQuotaFile -Quota $keep
        $null = $stdin | & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $src 'adapters\claude-statusline.ps1')
        Check ((Get-ClaudeQuota).label -eq 'Claude Code CLI (Max)') 'a recently checked plan is kept'

        Remove-Item -LiteralPath (Get-ClaudeQuotaPath) -Force
        $null = 'garbage' | & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $src 'adapters\claude-statusline.ps1')
        Check ($LASTEXITCODE -eq 0 -and -not (Test-Path -LiteralPath (Get-ClaudeQuotaPath))) 'garbage on stdin: exit 0 and no file'
    } finally {
        $env:PATH = $oldPath
        if ($null -eq $oldHome) { Remove-Item Env:\STRUO_HOME -ErrorAction SilentlyContinue } else { $env:STRUO_HOME = $oldHome }
    }

    # ---------------------------------------------------------------- the dispatcher, with a stand-in for claude
    # $scripts = a copy of the scripts; $root = the data folder they use (the dispatcher folder under STRUO_HOME).
    $scripts = Join-Path $tmp 'scripts'
    New-Item -ItemType Directory -Force -Path $scripts, (Join-Path $scripts 'adapters') | Out-Null
    foreach ($f in 'common.ps1', 'quota-limit.ps1', 'dispatcher.ps1', 'runjob.ps1', 'enqueue-claude.ps1', 'allow-job.ps1', 'cancel-job.ps1', 'web.ps1', 'web-common.ps1') { Copy-Item -LiteralPath (Join-Path $src $f) -Destination $scripts }
    Copy-Item -LiteralPath (Join-Path $src 'browsers') -Destination $scripts -Recurse
    foreach ($f in 'claude-code.ps1', 'agy.ps1') { Copy-Item -LiteralPath (Join-Path $src ('adapters\' + $f)) -Destination (Join-Path $scripts 'adapters') }
    $env:STRUO_HOME = Join-Path $tmp 'home'
    $root = Join-Path $env:STRUO_HOME 'dispatcher'
    New-Item -ItemType Directory -Force -Path $root | Out-Null

    # The stand-in: reads the prompt from standard input as UTF-8 and prints a result JSON that repeats it.
    $fake = Join-Path $scripts 'fake-claude.ps1'
    $fakeText = @'
$in = [Console]::OpenStandardInput()
$ms = New-Object IO.MemoryStream
$in.CopyTo($ms)
$prompt = [Text.Encoding]::UTF8.GetString($ms.ToArray())
$o = [ordered]@{ type = 'result'; subtype = 'success'; is_error = $false; result = ('you said: ' + $prompt); session_id = 'fake-1'; total_cost_usd = 0; num_turns = 1; duration_ms = 5 }
$bytes = (New-Object Text.UTF8Encoding($false)).GetBytes(($o | ConvertTo-Json -Compress))
$out = [Console]::OpenStandardOutput()
$out.Write($bytes, 0, $bytes.Length)
$out.Flush()
'@
    [IO.File]::WriteAllText($fake, $fakeText, $utf8)

    function Run-Tick { & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'dispatcher.ps1') | Out-Null }
    function Wait-Done([string]$id, [int]$seconds = 60) {
        $p = Join-Path $root ('done\' + $id + '.json')
        $end = (Get-Date).AddSeconds($seconds)
        while ((Get-Date) -lt $end) { if (Test-Path -LiteralPath $p) { return $true }; Start-Sleep -Milliseconds 500 }
        return $false
    }

    # enqueue-claude makes a job that waits for Allow; the tick must leave it alone.
    $id1 = & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'enqueue-claude.ps1') -Name gate -Prompt 'hello'
    $q1 = Join-Path $root ('queue\' + $id1 + '.json')
    $j1 = [IO.File]::ReadAllText($q1) | ConvertFrom-Json
    Check ($j1.agent -eq 'claude-code' -and $j1.needsAllow -eq $true -and -not $j1.allowedAt -and $j1.action.stdin -eq 'hello') 'enqueue-claude: a Claude Code job that needs Allow, prompt in stdin'
    Check (($j1.action.args -join ' ') -eq '-p --output-format json') 'enqueue-claude: the adapter built the command line'
    Run-Tick
    Check ((Test-Path -LiteralPath $q1) -and -not (Test-Path -LiteralPath (Join-Path $root ('running\' + $id1 + '.json')))) 'a job waiting for Allow is not started by a tick'

    # A plain script job (no Allow) still starts by itself.
    $id2 = '20260101-000000-plain'
    $plain = [ordered]@{ id = $id2; agent = 'script'; createdAt = 'x'; condition = $null; action = [ordered]@{ command = 'powershell.exe'; args = @('-NoProfile', '-Command', 'exit 0'); workdir = $null } }
    [IO.File]::WriteAllText((Join-Path $root ('queue\' + $id2 + '.json')), ($plain | ConvertTo-Json -Depth 6), $utf8)
    Run-Tick
    Check (Wait-Done $id2) 'a script job without Allow starts and ends'
    Check ((Test-Path -LiteralPath $q1)) 'the gated job is still waiting after that tick'

    # An allowed Claude Code job (command swapped for the stand-in) runs, with a prompt holding non-ASCII letters.
    $prompt = 'Hei ' + $ae + $oe + $aa + ' "quoted" text'
    $id3 = '20260101-000001-claude'
    $cj = [ordered]@{ id = $id3; agent = 'claude-code'; createdAt = 'x'; needsAllow = $true; allowedAt = $null; condition = $null
        action = [ordered]@{ command = 'powershell.exe'; args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $fake); workdir = $null; stdin = $prompt } }
    [IO.File]::WriteAllText((Join-Path $root ('queue\' + $id3 + '.json')), ($cj | ConvertTo-Json -Depth 6), $utf8)
    Run-Tick
    Check (-not (Test-Path -LiteralPath (Join-Path $root ('done\' + $id3 + '.json')))) 'the Claude Code job does not start before Allow'
    $out = & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'allow-job.ps1') -Id $id3
    Check (($out -join ' ') -like '*allowed*') 'allow-job says it is allowed'
    Run-Tick
    Check (Wait-Done $id3) 'after Allow the Claude Code job starts and ends'
    $d = [IO.File]::ReadAllText((Join-Path $root ('done\' + $id3 + '.json'))) | ConvertFrom-Json
    Check ($d.state -eq 'done' -and $d.result.sessionId -eq 'fake-1') 'the done record has state done and the session id'
    Check ($d.result.folder -eq (Join-Path $env:STRUO_HOME ('work\' + $id3)) -and (Test-Path -LiteralPath $d.result.folder -PathType Container)) 'an AI job without a work folder runs in one of its own, and the done record says which'
    $answer = [IO.File]::ReadAllText((Join-Path $root ('logs\' + $id3 + '.result.txt')), [Text.Encoding]::UTF8)
    Check ($answer -eq ('you said: ' + $prompt)) 'the prompt arrived intact (non-ASCII letters and quotes) and the answer was saved'
    Check (-not (Test-Path -LiteralPath (Join-Path $root ('logs\' + $id3 + '.in.txt')))) 'the prompt file is removed after the run'
    Check (-not (Test-Path -LiteralPath (Join-Path $scripts 'queue'))) 'nothing is made next to the scripts: the data folder is under STRUO_HOME'

    # Cancel: a queued job moves to done as cancelled and is never started; a started or unknown job is refused.
    $out = & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'cancel-job.ps1') -Id $id1
    Check (($out -join ' ') -like '*cancelled*' -and -not (Test-Path -LiteralPath $q1)) 'cancel-job takes the gated job out of the queue'
    $cd = [IO.File]::ReadAllText((Join-Path $root ('done\' + $id1 + '.json'))) | ConvertFrom-Json
    Check ($cd.state -eq 'cancelled' -and $cd.endedAt -and $cd.action.stdin -eq 'hello') 'the cancelled job is in done with state cancelled and its prompt kept'
    $refused = $false
    try { & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'cancel-job.ps1') -Id $id3 2>$null | Out-Null; $refused = ($LASTEXITCODE -ne 0) } catch { $refused = $true }
    Check $refused 'cancel-job refuses a job that is not in the queue'

    # enqueue.ps1 stores letters outside ASCII intact (card 3707).
    Copy-Item -LiteralPath (Join-Path $src 'enqueue.ps1') -Destination $scripts -Force
    $wd = 'C:/Users/Bj' + $oe + 'rn/proj'
    $ePath = & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'enqueue.ps1') -Name letters -Command cmd.exe -WorkDir $wd -FileExists 'C:/x/a.txt'
    $ej = [IO.File]::ReadAllText([string]$ePath) | ConvertFrom-Json
    Check ($ej.action.workdir -eq $wd -and $ej.condition.type -eq 'fileExists' -and $ej.agent -eq 'script' -and -not $ej.needsAllow) 'enqueue: a work folder with non-ASCII letters is stored intact, and the condition and script agent are as before'

    # ---------------------------------------------------------------- quota limits (card 2752B)
    # A quota file as the status line writes it: percents, how old it is, and when each window resets.
    function Write-QuotaFile([double]$five, [double]$week, [int]$ageSeconds, [int]$fiveResetInMinutes = 120) {
        $dir = Join-Path $env:STRUO_HOME 'quota'
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        $n = [datetimeoffset]::Now
        $q = [ordered]@{ schema = 1; source = 'claude-code-cli'; label = 'Claude Code CLI'; plan = 'max'
            writtenAt = $n.AddSeconds(-$ageSeconds).ToString('o')
            fiveHour = [ordered]@{ usedPercent = $five; resetsAt = $n.AddMinutes($fiveResetInMinutes).ToString('o') }
            sevenDay = [ordered]@{ usedPercent = $week; resetsAt = $n.AddDays(3).ToString('o') } }
        [IO.File]::WriteAllText((Join-Path $dir 'claude-code-cli.json'), ($q | ConvertTo-Json -Depth 5), $utf8)
    }
    function Get-Q { return (Get-ClaudeQuota) }
    $lim80 = [pscustomobject]@{ source = 'claude-code-cli'; fiveHourMaxPercent = 80 }

    # Test-QuotaLimit by itself
    Remove-Item -LiteralPath (Join-Path $env:STRUO_HOME 'quota') -Recurse -Force -ErrorAction SilentlyContinue
    $t = Test-QuotaLimit -Limit $lim80 -Quota (Get-Q)
    Check (-not $t.ok -and $t.hold.reason -eq 'unknown') 'limit: no quota file = unknown = held'
    Write-QuotaFile 40 10 60
    $t = Test-QuotaLimit -Limit $lim80 -Quota (Get-Q)
    Check ($t.ok -and $null -eq $t.hold) 'limit: 40% is under 80%: may start'
    Write-QuotaFile 80 10 60
    Check ((Test-QuotaLimit -Limit $lim80 -Quota (Get-Q)).ok) 'limit: exactly 80% is not above 80%: may start'
    Write-QuotaFile 81 10 60
    $t = Test-QuotaLimit -Limit $lim80 -Quota (Get-Q)
    Check (-not $t.ok -and $t.hold.reason -eq 'over' -and $t.hold.window -eq 'fiveHour' -and $t.hold.used -eq 81 -and $t.hold.max -eq 80) 'limit: 81% is above 80%: held, with the numbers'
    Write-QuotaFile 10 95 60
    $t = Test-QuotaLimit -Limit ([pscustomobject]@{ weekMaxPercent = 90 }) -Quota (Get-Q)
    Check (-not $t.ok -and $t.hold.window -eq 'week' -and $t.hold.used -eq 95) 'limit: the weekly limit is checked on its own'
    Check ((Test-QuotaLimit -Limit ([pscustomobject]@{ fiveHourMaxPercent = 80; weekMaxPercent = 99 }) -Quota (Get-Q)).ok) 'limit: both limits met: may start'
    Write-QuotaFile 10 10 4000
    $t = Test-QuotaLimit -Limit $lim80 -Quota (Get-Q)
    Check (-not $t.ok -and $t.hold.reason -eq 'stale') 'limit: a reading older than an hour is stale = held, whatever it says'
    Write-QuotaFile 10 10 60 -fiveResetInMinutes -5
    $t = Test-QuotaLimit -Limit $lim80 -Quota (Get-Q)
    Check (-not $t.ok -and $t.hold.reason -eq 'unknown') 'limit: a window that has reset since the file was written has no number = held'

    # wait for the reset: the time is taken from a fresh reading, kept, then the job starts when it comes
    $wl = [pscustomobject]@{ waitForFiveHourReset = $true }
    Write-QuotaFile 90 10 60 -fiveResetInMinutes 45
    $t = Test-QuotaLimit -Limit $wl -Quota (Get-Q)
    Check (-not $t.ok -and $t.hold.reason -eq 'reset' -and $t.resetAt) 'wait for reset: held until the window resets, and the time is kept'
    $kept = $t.resetAt
    $t = Test-QuotaLimit -Limit $wl -Quota (Get-Q) -ResetAt $kept
    Check (-not $t.ok -and $t.hold.reason -eq 'reset') 'wait for reset: still held before the kept time'
    $past = [datetimeoffset]::Now.AddMinutes(-1).ToString('o')
    Remove-Item -LiteralPath (Join-Path $env:STRUO_HOME 'quota') -Recurse -Force
    $t = Test-QuotaLimit -Limit $wl -Quota (Get-Q) -ResetAt $past
    Check ($t.ok) 'wait for reset: after the kept time the job may start, with no quota reading needed'
    $t = Test-QuotaLimit -Limit $wl -Quota (Get-Q)
    Check (-not $t.ok -and $t.hold.reason -eq 'unknown' -and -not $t.resetAt) 'wait for reset: no reading and no kept time = held, no time invented'

    # The dispatcher: a limited script job is held with the reason in its file, then starts when the limit is met
    $idL = '20261212-120000-limited'
    $lj = [ordered]@{ id = $idL; agent = 'script'; createdAt = 'x'; condition = $null; quotaLimit = [ordered]@{ source = 'claude-code-cli'; fiveHourMaxPercent = 80 }
        action = [ordered]@{ command = 'powershell.exe'; args = @('-NoProfile', '-Command', 'exit 0'); workdir = $null } }
    $lpath = Join-Path $root ('queue\' + $idL + '.json')
    [IO.File]::WriteAllText($lpath, ($lj | ConvertTo-Json -Depth 6), $utf8)
    Run-Tick
    $h = [IO.File]::ReadAllText($lpath) | ConvertFrom-Json
    Check ((Test-Path -LiteralPath $lpath) -and $h.quotaHold.reason -eq 'unknown') 'dispatcher: a limited job with no quota reading is held, and says so in its file'
    $hb = Get-Content -LiteralPath (Join-Path $root 'heartbeat.txt')
    Check ($hb[2] -like 'quota: unknown*') 'dispatcher: the heartbeat says the quota is unknown'
    Write-QuotaFile 95 10 30
    Run-Tick
    $h = [IO.File]::ReadAllText($lpath) | ConvertFrom-Json
    Check ($h.quotaHold.reason -eq 'over' -and $h.quotaHold.used -eq 95 -and $h.quotaHold.max -eq 80) 'dispatcher: at 95% the job is held as over the limit'
    $hb = Get-Content -LiteralPath (Join-Path $root 'heartbeat.txt')
    Check ($hb[2] -like 'quota: 5h 95%, week 10%*') 'dispatcher: the heartbeat carries the quota numbers'
    Write-QuotaFile 40 10 30
    Run-Tick
    Check (Wait-Done $idL) 'dispatcher: at 40% the limited job starts and ends'
    $dd = [IO.File]::ReadAllText((Join-Path $root ('done\' + $idL + '.json'))) | ConvertFrom-Json
    Check ($dd.state -eq 'done' -and -not $dd.quotaHold) 'dispatcher: the finished job carries no hold'

    # A job without a limit is not touched by the quota at all
    Remove-Item -LiteralPath (Join-Path $env:STRUO_HOME 'quota') -Recurse -Force -ErrorAction SilentlyContinue
    $idN = '20261212-120100-nolimit'
    $nj = [ordered]@{ id = $idN; agent = 'script'; createdAt = 'x'; condition = $null; action = [ordered]@{ command = 'powershell.exe'; args = @('-NoProfile', '-Command', 'exit 0'); workdir = $null } }
    [IO.File]::WriteAllText((Join-Path $root ('queue\' + $idN + '.json')), ($nj | ConvertTo-Json -Depth 6), $utf8)
    Run-Tick
    Check (Wait-Done $idN) 'dispatcher: a job without a limit starts even with no quota reading'

    # enqueue-claude.ps1 writes the limit into the job
    Copy-Item -LiteralPath (Join-Path $src 'enqueue-claude.ps1') -Destination $scripts -Force
    $idE = & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'enqueue-claude.ps1') -Name lim -Prompt 'hi' -MaxFiveHourPercent 70 -MaxWeekPercent 90
    $ej = [IO.File]::ReadAllText((Join-Path $root ('queue\' + $idE + '.json'))) | ConvertFrom-Json
    Check ($ej.quotaLimit.fiveHourMaxPercent -eq 70 -and $ej.quotaLimit.weekMaxPercent -eq 90 -and $ej.quotaLimit.source -eq 'claude-code-cli') 'enqueue-claude: the limits are written into the job'
    $idW = & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'enqueue-claude.ps1') -Name wait -Prompt 'hi' -WaitForFiveHourReset
    $wj = [IO.File]::ReadAllText((Join-Path $root ('queue\' + $idW + '.json'))) | ConvertFrom-Json
    Check ($wj.quotaLimit.waitForFiveHourReset -eq $true -and -not $wj.quotaLimit.PSObject.Properties['fiveHourMaxPercent']) 'enqueue-claude: -WaitForFiveHourReset is written into the job'
    $idP = & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'enqueue-claude.ps1') -Name plain -Prompt 'hi'
    $pj = [IO.File]::ReadAllText((Join-Path $root ('queue\' + $idP + '.json'))) | ConvertFrom-Json
    Check (-not $pj.PSObject.Properties['quotaLimit']) 'enqueue-claude: no limit given = no quotaLimit in the job'
    $bothFailed = $false
    try { & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'enqueue-claude.ps1') -Name bad -Prompt 'hi' -WaitForFiveHourReset -MaxFiveHourPercent 50 2>$null | Out-Null; $bothFailed = ($LASTEXITCODE -ne 0) } catch { $bothFailed = $true }
    Check $bothFailed 'enqueue-claude: the reset wait and a 5-hour percent cannot be combined'

    # ---------------------------------------------------------------- finishing the dispatcher (13 Dec 2026, cards 2982B, 2983A)
    . (Join-Path $src 'common.ps1')
    function New-ScriptJob([string]$id, [string]$cmdLine, $limit) {
        $j = [ordered]@{ id = $id; agent = 'script'; createdAt = 'x'; condition = $null; action = [ordered]@{ command = 'powershell.exe'; args = @('-NoProfile', '-Command', $cmdLine); workdir = $null } }
        if ($null -ne $limit) { $j.timeLimitMinutes = $limit }
        [IO.File]::WriteAllText((Join-Path $root ('queue\' + $id + '.json')), ($j | ConvertTo-Json -Depth 6), $utf8)
    }

    # An unreadable job file is moved aside and the good job behind it still starts.
    $bad = Join-Path $root 'queue\20260102-000000-a-broken.json'
    [IO.File]::WriteAllText($bad, '{ this is not json', $utf8)
    (Get-Item -LiteralPath $bad).LastWriteTime = (Get-Date).AddDays(-40)
    $fresh = Join-Path $root 'queue\20260102-000001-fresh-broken.json'
    [IO.File]::WriteAllText($fresh, '{ half writ', $utf8)
    $idG = '20260102-000002-good'
    New-ScriptJob $idG 'exit 0' $null
    Run-Tick
    Check (Wait-Done $idG) 'unreadable file: the good job behind it starts'
    $bj = [IO.File]::ReadAllText((Join-Path $root 'done\20260102-000000-a-broken.json')) | ConvertFrom-Json
    Check ($bj.state -eq 'failed' -and $bj.note -eq 'unreadable job file' -and -not (Test-Path -LiteralPath $bad)) 'unreadable file: moved to done as failed, out of the queue'
    Run-Tick
    Check (Test-Path -LiteralPath (Join-Path $root 'done\20260102-000000-a-broken.unreadable.txt')) 'unreadable file: its text is kept, also when the file was more than 30 days old'
    Check ((Test-Path -LiteralPath $fresh) -and -not (Test-Path -LiteralPath (Join-Path $root 'done\20260102-000001-fresh-broken.json'))) 'unreadable file: one written a moment ago is left alone (it may be mid-write)'
    Remove-Item -LiteralPath $fresh -Force

    # The time limit: a job that runs too long is stopped and marked failed; a job within its limit is not touched.
    $idT = '20260102-000003-toolong'
    New-ScriptJob $idT 'Start-Sleep -Seconds 60' 0.05
    Run-Tick
    Check (Wait-Done $idT 30) 'time limit: a job over its limit ends within seconds, not after its full run'
    $tj = [IO.File]::ReadAllText((Join-Path $root ('done\' + $idT + '.json'))) | ConvertFrom-Json
    Check ($tj.state -eq 'failed' -and $tj.note -like 'stopped after*') 'time limit: marked failed with the reason'
    $idQ = '20260102-000004-inlimit'
    New-ScriptJob $idQ 'exit 0' 5
    Run-Tick
    Check (Wait-Done $idQ) 'time limit: a job that ends inside its limit is done'
    $qj = [IO.File]::ReadAllText((Join-Path $root ('done\' + $idQ + '.json'))) | ConvertFrom-Json
    Check ($qj.state -eq 'done') 'time limit: ... with state done'
    Check ((Get-JobTimeLimitMinutes ([pscustomobject]@{ agent = 'claude-code' })) -eq 120) 'time limit: a Claude Code job with none gets 120 minutes'
    Check ((Get-JobTimeLimitMinutes ([pscustomobject]@{ agent = 'script' })) -eq 0) 'time limit: a script with none is never stopped'
    Check ((Get-JobTimeLimitMinutes ([pscustomobject]@{ agent = 'claude-code'; timeLimitMinutes = 0 })) -eq 0) 'time limit: 0 on a Claude Code job means never'

    # A helper whose own parent has ended is stopped too. $PID in the file is the helper's number.
    $idO = '20260102-000005-helper'
    $pidFile = Join-Path $tmp 'helper.txt'
    New-ScriptJob $idO ("Start-Process powershell.exe -WindowStyle Hidden -ArgumentList '-NoProfile -Command Start-Process powershell.exe -WindowStyle Hidden -ArgumentList ''-NoProfile -Command Set-Content -LiteralPath $pidFile -Value `$PID; Start-Sleep 90'''; Start-Sleep 90") 0.25
    Run-Tick
    Check (Wait-Done $idO 45) 'time limit: a job with a helper program ends'
    $helper = if (Test-Path -LiteralPath $pidFile) { [int](Get-Content -LiteralPath $pidFile) }
    Check ($helper -and -not (Get-Process -Id $helper -ErrorAction SilentlyContinue)) 'time limit: a helper program that was left alone by its parent is stopped too'

    # A time limit that cannot be read: the program is not started at all.
    $idU = '20260102-000006-badlimit'
    New-ScriptJob $idU ("Set-Content -LiteralPath '" + (Join-Path $tmp 'started.txt') + "' -Value x") 'soon'
    Run-Tick
    Check ((Wait-Done $idU) -and (Read-Job (Join-Path $root ('done\' + $idU + '.json'))).state -eq 'failed' -and -not (Test-Path -LiteralPath (Join-Path $tmp 'started.txt'))) 'time limit: one that cannot be read fails the job before it starts'

    # Start-Process reads [ ] in a folder as a pattern.
    foreach ($n in 'Proj1', 'Proj[1]') { $null = [IO.Directory]::CreateDirectory((Join-Path $tmp $n)) }
    $idB = '20260102-000007-brackets'
    $bjob = [ordered]@{ id = $idB; agent = 'script'; createdAt = 'x'; condition = $null; action = [ordered]@{ command = 'cmd.exe'; args = @('/c', 'echo x>here.txt'); workdir = (Join-Path $tmp 'Proj[1]') } }
    Write-Job $bjob (Join-Path $root ('queue\' + $idB + '.json'))
    Run-Tick
    Check ((Wait-Done $idB) -and [IO.File]::Exists((Join-Path $tmp 'Proj[1]\here.txt')) -and -not [IO.File]::Exists((Join-Path $tmp 'Proj1\here.txt'))) 'a work folder with [ ] in its name is that folder, not the one that the pattern matches'

    # An AI that leaves a program running, which holds on to its output: the answer is still read.
    $idH = '20260102-000008-held'
    $holder = Join-Path $tmp 'holder.ps1'
    [IO.File]::WriteAllText($holder, '$i = [Diagnostics.ProcessStartInfo]::new("powershell.exe", "-NoProfile -Command Start-Sleep 90"); $i.UseShellExecute = $false; $p = [Diagnostics.Process]::Start($i)' + "`n" +
        "Set-Content -LiteralPath '$pidFile' -Value `$p.Id`n" + '''{"type":"result","is_error":false,"result":"Kept.","session_id":"h"}''', $utf8)
    $hjob = [ordered]@{ id = $idH; agent = 'claude-code'; createdAt = 'x'; needsAllow = $true; allowedAt = 'x'; condition = $null; action = [ordered]@{ command = 'powershell.exe'; args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $holder); workdir = $null } }
    Write-Job $hjob (Join-Path $root ('queue\' + $idH + '.json'))
    Run-Tick
    $ended = Wait-Done $idH
    $helper = Get-Process -Id ([int](Get-Content -LiteralPath $pidFile)) -ErrorAction SilentlyContinue
    Check ($ended -and $helper -and (Read-Job (Join-Path $root ('done\' + $idH + '.json'))).state -eq 'done' -and [IO.File]::ReadAllText((Join-Path $root ('logs\' + $idH + '.result.txt'))) -eq 'Kept.') 'the answer is read while a program that the AI left running holds its file'
    if ($helper) { $helper | Stop-Process -Force }

    # A job file that another program has open is busy, not damaged, also when it is old.
    $idY = '20260102-000009-busy'
    New-ScriptJob $idY 'exit 0' $null
    $yPath = Join-Path $root ('queue\' + $idY + '.json')
    (Get-Item -LiteralPath $yPath).LastWriteTime = (Get-Date).AddMinutes(-5)
    $open = [IO.File]::Open($yPath, 'Open', 'Read', 'Delete')   # it can be moved, but not read
    try { Run-Tick } finally { $open.Dispose() }
    Check (Test-Path -LiteralPath $yPath) 'a job file that is busy stays in the queue'
    $open = [IO.File]::Open($yPath, 'Open', 'Read', 'None')
    $release = Start-ThreadJob { Start-Sleep -Milliseconds 300; ($using:open).Dispose() }
    $updated = try { Update-Job $yPath @{ note = 'x' } } catch { $false }
    Check ($updated -and (Read-Job $yPath).note -eq 'x') 'a job file that is busy for a moment is still written'
    $release | Wait-Job | Remove-Job
    Run-Tick
    Check ((Wait-Done $idY) -and (Read-Job (Join-Path $root ('done\' + $idY + '.json'))).state -eq 'done') 'a job file that was busy starts at the next tick'

    $idL = & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'enqueue-claude.ps1') -Name tl -Prompt 'hi' -TimeLimitMinutes 45
    $lj = [IO.File]::ReadAllText((Join-Path $root ('queue\' + $idL + '.json'))) | ConvertFrom-Json
    Check ($lj.timeLimitMinutes -eq 45) 'enqueue-claude: -TimeLimitMinutes is written into the job'

    # agy jobs: a stand-in plays agy (reads the JSON line on stdin, prints stream-json events); the fake agy.cmd from above answers usage.
    Copy-Item -LiteralPath (Join-Path $src 'enqueue-agy.ps1') -Destination $scripts -Force
    $fakeAgy = Join-Path $scripts 'fake-agy.ps1'
    $fakeAgyText = @'
$in = [Console]::OpenStandardInput()
$ms = New-Object IO.MemoryStream
$in.CopyTo($ms)
$line = [Text.Encoding]::UTF8.GetString($ms.ToArray()).Trim()
$content = ($line | ConvertFrom-Json).message.content
$o = @{ event = 'result'; result = @{ conversation_id = 'agy-fake-1'; status = 'SUCCESS'; response = ('you said: ' + $content); duration_seconds = 0.5; num_turns = 1 } }
$bytes = (New-Object Text.UTF8Encoding($false)).GetBytes(($o | ConvertTo-Json -Compress -Depth 5) + "`n")
$out = [Console]::OpenStandardOutput()
$out.Write($bytes, 0, $bytes.Length)
$out.Flush()
'@
    [IO.File]::WriteAllText($fakeAgy, $fakeAgyText, $utf8)
    function New-AgyJob([string]$id, $quotaLimit) {
        $j = [ordered]@{ id = $id; agent = 'agy'; createdAt = 'x'; needsAllow = $true; allowedAt = '2026-01-03 00:00:00'; condition = $null
            action = [ordered]@{ command = 'powershell.exe'; args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $fakeAgy); workdir = $null; stdin = $agyPrompt } }
        if ($quotaLimit) { $j.quotaLimit = $quotaLimit }
        [IO.File]::WriteAllText((Join-Path $root ('queue\' + $id + '.json')), ($j | ConvertTo-Json -Depth 6), $utf8)
    }
    $oldPath1 = $env:PATH; $oldLocal1 = $env:LOCALAPPDATA
    try {
        $env:PATH = $fakeBin + ';' + $oldPath1
        $env:LOCALAPPDATA = Join-Path $tmp 'nolocal'
        $idA = '20260103-000000-agy'
        New-AgyJob $idA $null
        Run-Tick
        Check (Wait-Done $idA) 'agy: a job runs through the tick and ends'
        $aj = [IO.File]::ReadAllText((Join-Path $root ('done\' + $idA + '.json'))) | ConvertFrom-Json
        Check ($aj.state -eq 'done' -and $aj.result.sessionId -eq 'agy-fake-1' -and $aj.result.subtype -eq 'SUCCESS') 'agy: the done record has state done, the conversation id and the status'
        $ans = [IO.File]::ReadAllText((Join-Path $root ('logs\' + $idA + '.result.txt')), [Text.Encoding]::UTF8)
        Check ($ans -eq ('you said: ' + $agyPrompt)) 'agy: the prompt reached agy as a JSON line and the answer file holds the reply (quotes, newline and non-ASCII letters intact)'

        # A job limited by agy's quota: held while the Gemini 5-hour limit is above its maximum, started when it is below.
        $fresh1 = ConvertFrom-AgyUsage -Json $usage
        $q95 = $fresh1 | Where-Object { $_.source -eq 'agy-gemini' }
        $q95.fiveHour.usedPercent = 95
        Write-ClaudeQuotaFile -Quota $q95 -Path (Get-QuotaFilePath 'agy-gemini')
        $idH = '20260103-000001-agyheld'
        New-AgyJob $idH ([ordered]@{ source = 'agy-gemini'; fiveHourMaxPercent = 80 })
        Run-Tick
        Start-Sleep -Seconds 3
        $hj = [IO.File]::ReadAllText((Join-Path $root ('queue\' + $idH + '.json'))) | ConvertFrom-Json
        Check ((-not (Test-Path -LiteralPath (Join-Path $root ('running\' + $idH + '.json')))) -and $hj.quotaHold.reason -eq 'over') 'agy: a job over its limit on the agy quota is held, with the reason'
        $q95.fiveHour.usedPercent = 10
        Write-ClaudeQuotaFile -Quota $q95 -Path (Get-QuotaFilePath 'agy-gemini')
        Run-Tick
        Check (Wait-Done $idH) 'agy: when the quota is under the limit the job starts'
    } finally {
        $env:PATH = $oldPath1; $env:LOCALAPPDATA = $oldLocal1
    }

    $idQ1 = & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'enqueue-agy.ps1') -Name eq -Prompt 'hi' -Mode plan -Model claude-sonnet-5-5-low -QuotaGroup Claude -MaxWeekPercent 90 -TimeLimitMinutes 30
    $ej = [IO.File]::ReadAllText((Join-Path $root ('queue\' + $idQ1 + '.json'))) | ConvertFrom-Json
    Check ($ej.agent -eq 'agy' -and $ej.needsAllow -eq $true -and $ej.action.stdin -eq 'hi' -and $ej.timeLimitMinutes -eq 30) 'enqueue-agy: an agy job that needs Allow, the prompt in stdin as plain text'
    Check ((($ej.action.args -join ' ') -like '*--mode plan*') -and (($ej.action.args -join ' ') -like '*--model claude-sonnet-5-5-low*')) 'enqueue-agy: mode and model are in the command line'
    $idB = & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'enqueue-claude.ps1') -Name web -Prompt 'hi' -AllowWeb
    Check ((Read-Job (Join-Path $root ('queue\' + $idB + '.json'))).allowWeb -eq $true -and -not $ej.PSObject.Properties['allowWeb']) 'enqueue: -AllowWeb is written into the job, and only when it is asked for'
    Check ($ej.quotaLimit.source -eq 'agy-claude' -and $ej.quotaLimit.weekMaxPercent -eq 90) 'enqueue-agy: the limit reads the quota group that was asked for'
    Check ((Get-JobTimeLimitMinutes ([pscustomobject]@{ agent = 'agy' })) -eq 120) 'time limit: an agy job with none gets 120 minutes'

    # ---------------------------------------------------------------- one bad job, and jobs that end in an unusual way
    function Read-Done([string]$id) { return (Read-Job (Join-Path $root ('done\' + $id + '.json'))) }
    function Add-RawJob([string]$folder, $j) { [IO.File]::WriteAllText((Join-Path $root ($folder + '\' + $j.id + '.json')), ($j | ConvertTo-Json -Depth 6), $utf8) }
    $exit0 = [ordered]@{ command = 'powershell.exe'; args = @('-NoProfile', '-Command', 'exit 0'); workdir = $null }

    # An AI job whose file does not say needsAllow waits for Allow all the same.
    $idX = '20260104-000000-noflag'
    Add-RawJob 'queue' ([ordered]@{ id = $idX; agent = 'claude-code'; createdAt = 'x'; condition = $null; action = $exit0 })
    $rawPath = & (Join-Path $scripts 'enqueue.ps1') -Name 'my claude' -Command claude -JobArgs '-p'
    $rj = Read-Job ([string]$rawPath)
    Check ($rj.needsAllow -eq $true -and $rj.id -like '*-my-claude') 'enqueue: a claude command needs Allow, and the name becomes one that Roda can show'
    Run-Tick
    Check ((Read-Job (Join-Path $root ('queue\' + $idX + '.json'))).needsAllow -eq $true) 'an AI job without needsAllow is not started, and its file now says that it waits'
    & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'cancel-job.ps1') -Id $idX | Out-Null
    & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'cancel-job.ps1') -Id $rj.id | Out-Null

    # A start condition or a usage limit that cannot be read ends that job, not the queue.
    Add-RawJob 'queue' ([ordered]@{ id = '20260104-000001-badtime'; agent = 'script'; createdAt = 'x'; condition = @{ type = 'after'; at = 'soon' }; action = $exit0 })
    Add-RawJob 'queue' ([ordered]@{ id = '20260104-000002-badlimit'; agent = 'script'; createdAt = 'x'; condition = $null; quotaLimit = @{ waitForFiveHourReset = $true }; quotaResetAt = 'soon'; action = $exit0 })
    [IO.File]::WriteAllText((Join-Path $root 'queue\20260104-000003-empty.json'), '', $utf8)
    (Get-Item -LiteralPath (Join-Path $root 'queue\20260104-000003-empty.json')).LastWriteTime = (Get-Date).AddMinutes(-5)
    New-ScriptJob '20260104-000004-behind' 'exit 0' $null
    Run-Tick
    Check (Wait-Done '20260104-000004-behind') 'bad jobs: the good job behind them starts'
    Check ((Read-Done '20260104-000001-badtime').state -eq 'failed' -and (Read-Done '20260104-000001-badtime').note -like '*start condition*') 'bad jobs: an unreadable start time is failed, with the reason'
    Check ((Read-Done '20260104-000002-badlimit').state -eq 'failed') 'bad jobs: an unreadable reset time is failed'
    Check ((Read-Done '20260104-000003-empty').note -eq 'unreadable job file') 'bad jobs: an empty file is moved aside'

    # Running jobs: a result that is there is never replaced by "lost"; a process number that another program has now is not the runner.
    $longAgo = Get-Stamp ((Get-Date).AddDays(-1))
    Add-RawJob 'running' ([ordered]@{ id = 'run-finished'; agent = 'script'; startedAt = $longAgo; runnerPid = 999999; action = $exit0 })
    Add-RawJob 'done' ([ordered]@{ id = 'run-finished'; agent = 'script'; state = 'done'; endedAt = (Get-Stamp); action = $exit0 })
    Add-RawJob 'running' ([ordered]@{ id = 'run-reused'; agent = 'script'; startedAt = $longAgo; runnerPid = $PID; action = $exit0 })
    Run-Tick
    Check ((Read-Done 'run-finished').state -eq 'done' -and -not (Test-Path -LiteralPath (Join-Path $root 'running\run-finished.json'))) 'running: a finished job stays done when its running file was left behind'
    Check ((Test-Path -LiteralPath (Join-Path $root 'done\run-reused.json')) -and (Read-Done 'run-reused').state -eq 'lost') 'running: another PowerShell with the same process number is not taken for the runner'
    Add-RawJob 'running' ([ordered]@{ id = 'run-alive'; agent = 'script'; startedAt = (Get-Stamp); runnerPid = $PID; action = $exit0 })
    Add-RawJob 'running' ([ordered]@{ id = 'run-starting'; agent = 'script'; startedAt = (Get-Stamp); action = $exit0 })
    Run-Tick
    Check ((Test-Path -LiteralPath (Join-Path $root 'running\run-alive.json')) -and (Test-Path -LiteralPath (Join-Path $root 'running\run-starting.json'))) 'running: a live runner, and one that is only just starting, are left alone'
    New-ScriptJob '20260104-000005-third' 'exit 0' $null
    Run-Tick
    Check (Test-Path -LiteralPath (Join-Path $root 'queue\20260104-000005-third.json')) 'running: a third job waits while two run'
    Remove-Item -LiteralPath (Join-Path $root 'running\run-alive.json'), (Join-Path $root 'running\run-starting.json') -Force
    Run-Tick
    Check (Wait-Done '20260104-000005-third') 'running: it starts when there is room'

    # A cancelled job does not come back when a field is written to its file afterwards.
    Check (-not (Update-Job (Join-Path $root 'queue\gone.json') @{ quotaHold = $null }) -and -not (Test-Path -LiteralPath (Join-Path $root 'queue\gone.json'))) 'a job file that is gone is not made again'

    # npm puts claude.ps1 beside claude.cmd; Windows can only start the second.
    $npm = Join-Path $tmp 'npm'
    New-Item -ItemType Directory -Force -Path $npm | Out-Null
    [IO.File]::WriteAllText((Join-Path $npm 'npmtool.ps1'), 'exit 3', $utf8)
    [IO.File]::WriteAllText((Join-Path $npm 'npmtool.cmd'), "@echo off`r`necho from cmd`r`n", [Text.Encoding]::ASCII)
    $oldPath2 = $env:PATH
    try {
        $env:PATH = $npm + ';' + $oldPath2
        Add-RawJob 'queue' ([ordered]@{ id = '20260104-000006-npm'; agent = 'script'; createdAt = 'x'; condition = $null; action = [ordered]@{ command = 'npmtool'; args = @(); workdir = $null } })
        Run-Tick
        $null = Wait-Done '20260104-000006-npm'
    } finally { $env:PATH = $oldPath2 }
    Check ((Read-Done '20260104-000006-npm').state -eq 'done' -and (Get-Content -LiteralPath (Join-Path $root 'logs\20260104-000006-npm.out.txt')) -like 'from cmd*') 'a tool that npm installed starts through its .cmd'

    # An agy that does not answer: the other jobs go on, and it is asked once, not at every tick.
    $badAgy = Join-Path $tmp 'badagy'
    New-Item -ItemType Directory -Force -Path $badAgy | Out-Null
    [IO.File]::WriteAllText((Join-Path $badAgy 'agy.cmd'), "@echo off`r`necho x>> `"%~dp0calls.txt`"`r`nexit /b 1`r`n", [Text.Encoding]::ASCII)
    try {
        $env:PATH = $badAgy + ';' + $oldPath2
        Remove-Item -LiteralPath (Get-QuotaFilePath 'agy-gemini'), (Join-Path $root 'agy-usage.last') -Force -ErrorAction SilentlyContinue
        Add-RawJob 'queue' ([ordered]@{ id = '20260104-000007-waitingagy'; agent = 'agy'; createdAt = 'x'; needsAllow = $true; allowedAt = $null; condition = $null; action = $exit0 })
        New-ScriptJob '20260104-000008-other' 'exit 0' $null
        Run-Tick
        Run-Tick
    } finally { $env:PATH = $oldPath2 }
    Check (Wait-Done '20260104-000008-other') 'agy usage fails: the other jobs start'
    Check (@(Get-Content -LiteralPath (Join-Path $badAgy 'calls.txt')).Count -eq 1) 'agy usage fails: it is not asked again at the next tick'

    # Two jobs with one name in the same second are two jobs.
    $same = 1..3 | ForEach-Object { Add-PromptJob 'twin' 'claude-code' ([ordered]@{ command = 'claude'; args = @('-p'); workdir = $null; stdin = [string]$_ }) $null $null $null }
    Check (@($same | Select-Object -Unique).Count -eq 3 -and (Read-Job (Join-Path $root ('queue\' + $same[0] + '.json'))).action.stdin -eq '1') 'jobs with the same name in the same second do not replace each other'
    $oneOnly = $false
    try { $null = New-JobCondition (Get-Date) 'C:/x' $null } catch { $oneOnly = $true }
    Check $oneOnly 'two start conditions are refused, not half used'

    # The times do not follow Windows' regional settings.
    $oldCulture = [cultureinfo]::CurrentCulture
    try {
        $c1 = [cultureinfo]::new('da-DK'); $c1.DateTimeFormat.TimeSeparator = '.'
        [cultureinfo]::CurrentCulture = $c1
        $st = Get-Stamp; $at = (New-JobCondition (Get-Date) '' $null).at
    } finally { [cultureinfo]::CurrentCulture = $oldCulture }
    Check ($st -match '^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d$' -and $at -match 'T\d\d:\d\d:\d\d$') 'times are written with colons in every region'

    # A task made by an older Struo starts dispatcher.ps1 in Windows PowerShell 5.1.
    $hbFile = Join-Path $root 'heartbeat.txt'
    Remove-Item -LiteralPath $hbFile -Force
    & $ps51 -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scripts 'dispatcher.ps1') | Out-Null
    Check (Test-Path -LiteralPath $hbFile) 'started in Windows PowerShell 5.1, the dispatcher goes on in PowerShell 7'

    # Clean-up: old finished jobs go with their logs, recent ones stay, the log file loses its old lines.
    $old = Get-Date
    foreach ($n in 'old1', 'new1') {
        [IO.File]::WriteAllText((Join-Path $root ('done\' + $n + '.json')), '{}', $utf8)
        foreach ($ext in '.out.txt', '.result.txt') { [IO.File]::WriteAllText((Join-Path $root ('logs\' + $n + $ext)), 'x', $utf8) }
    }
    [IO.File]::WriteAllText((Join-Path $root 'logs\old1.b.out.txt'), 'x', $utf8)   # of another job, "old1.b"
    foreach ($f in (Get-ChildItem -LiteralPath $root -Recurse -File -Filter 'old1*')) { $f.LastWriteTime = $old.AddDays(-40) }
    [IO.File]::WriteAllText((Join-Path $root 'dispatcher.log'), ($old.AddDays(-40).ToString('yyyy-MM-dd') + ' 10:00:00 START old' + "`r`n" + $old.ToString('yyyy-MM-dd') + ' 10:00:00 START new' + "`r`n"), [Text.Encoding]::ASCII)
    $removed = Remove-OldJobs $root $old
    Check ($removed -eq 1 -and -not (Test-Path -LiteralPath (Join-Path $root 'done\old1.json'))) 'clean-up: a job finished 40 days ago is deleted'
    Check (-not (Test-Path -LiteralPath (Join-Path $root 'logs\old1.out.txt')) -and -not (Test-Path -LiteralPath (Join-Path $root 'logs\old1.result.txt'))) 'clean-up: its logs and answer go with it'
    Check (Test-Path -LiteralPath (Join-Path $root 'logs\old1.b.out.txt')) 'clean-up: the logs of a job whose id starts the same way stay'
    Check ((Test-Path -LiteralPath (Join-Path $root 'done\new1.json')) -and (Test-Path -LiteralPath (Join-Path $root 'logs\new1.out.txt'))) 'clean-up: a recent job and its logs stay'
    $logText = [IO.File]::ReadAllText((Join-Path $root 'dispatcher.log'))
    Check ($logText -like '*START new*' -and $logText -notlike '*START old*') 'clean-up: the log file loses lines older than 30 days'
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host ''
Write-Host ('{0} checks, {1} failed' -f $script:count, $script:fail)
exit $script:fail
