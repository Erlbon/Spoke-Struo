# Tests for the Claude Code adapter (card 2753A) and the Allow gate (card 2754B's start). Run: powershell -NoProfile -File adapter-tests.ps1
# Exit code = number of failed checks. No real prompt is run and no quota is spent: a stand-in program plays "claude".
# ASCII only (Windows PowerShell 5.1 reads BOM-less files as ANSI).
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$src = Split-Path -Parent $here
. (Join-Path $src 'adapters\claude-code.ps1')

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

    $qpath = Join-Path $tmp 'quota\claude-code-cli.json'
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

    # ---------------------------------------------------------------- the status-line script, as Claude Code runs it
    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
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
    foreach ($f in 'common.ps1', 'dispatcher.ps1', 'runjob.ps1', 'enqueue-claude.ps1', 'allow-job.ps1', 'cancel-job.ps1') { Copy-Item -LiteralPath (Join-Path $src $f) -Destination $scripts }
    Copy-Item -LiteralPath (Join-Path $src 'adapters\claude-code.ps1') -Destination (Join-Path $scripts 'adapters')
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
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host ''
Write-Host ('{0} checks, {1} failed' -f $script:count, $script:fail)
exit $script:fail
