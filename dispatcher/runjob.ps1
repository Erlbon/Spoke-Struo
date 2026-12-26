# Runs ONE job from the running folder, waits for it, writes the result to the done folder.
# A job with action.stdin gets that text on its standard input (the Claude Code adapter sends the prompt that way).
# A job of agent claude-code or agy also gets its answer read from the output (adapters\claude-code.ps1, adapters\agy.ps1);
# agy gets its prompt as one JSON line on standard input.
param([Parameter(Mandatory = $true)][string]$JobFile)
$ErrorActionPreference = 'Stop'
$scripts = $PSScriptRoot
. (Join-Path $scripts 'common.ps1')
. (Join-Path $scripts 'adapters\claude-code.ps1')
. (Join-Path $scripts 'adapters\agy.ps1')
. (Join-Path $scripts 'web-common.ps1')
$root = Get-DispatcherDataRoot
$utf8 = New-Object Text.UTF8Encoding($false)

# One argument as it must appear on a Windows command line (Start-Process joins an argument list without quoting it).
function ConvertTo-ArgString([string]$s) {
    if ($s -eq '') { return '""' }
    if ($s -notmatch '[\s"]') { return $s }
    $t = $s -replace '(\\*)"', '$1$1\"'
    $t = $t -replace '(\\+)$', '$1$1'
    return '"' + $t + '"'
}

$null = Update-Job $JobFile @{ runnerPid = $PID }   # how the dispatcher sees that this job still runs
$job = Read-Job $JobFile
$outFile = Join-Path $root ('logs\' + $job.id + '.out.txt')
$errFile = Join-Path $root ('logs\' + $job.id + '.err.txt')
$inFile = Join-Path $root ('logs\' + $job.id + '.in.txt')
$resultFile = Join-Path $root ('logs\' + $job.id + '.result.txt')
$exit = $null
$note = ''
$result = $null
try {
    # Programs only (.exe, .cmd). Without -CommandType, PowerShell's own aliases and the .ps1 that npm puts beside claude.cmd come
    # first, and Windows cannot start those.
    $cmd = Get-Command $job.action.command -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $program = if ($cmd) { $cmd.Source } elseif ($job.agent -eq 'agy' -and $job.action.command -eq 'agy') { Get-AgyPath } else { $null }
    if (-not $program) { throw ('command not found: ' + $job.action.command) }
    $sp = @{
        FilePath               = $program
        WindowStyle            = 'Hidden'
        PassThru               = $true
        RedirectStandardOutput = $outFile
        RedirectStandardError  = $errFile
    }
    $a = @($job.action.args | Where-Object { $_ -ne $null -and $_ -ne '' })
    $web = $job.PSObject.Properties['allowWeb'] -and $job.allowWeb -eq $true
    if ($web -and $job.agent -eq 'claude-code') { $a = Add-WebToClaudeArgs $a }
    $env:STRUO_JOB_FILE = $JobFile   # the web tool writes there when the job waits for you
    if ($a.Count -gt 0) { $sp.ArgumentList = (($a | ForEach-Object { ConvertTo-ArgString ([string]$_) }) -join ' ') }
    if ($job.action.workdir) { $sp.WorkingDirectory = $job.action.workdir }
    $folder = if ($job.action.workdir) { [string]$job.action.workdir } else { (Get-Location).ProviderPath }   # a conversation can be continued only from the folder it ran in
    if ($job.action.stdin) {
        $stdinText = if ($job.agent -eq 'agy') { ConvertTo-AgyInput $(if ($web) { Add-WebToAgyPrompt ([string]$job.action.stdin) } else { [string]$job.action.stdin }) } else { [string]$job.action.stdin }
        [IO.File]::WriteAllText($inFile, $stdinText, $utf8)
        $sp.RedirectStandardInput = $inFile
    }
    $p = Start-Process @sp
    $null = $p.Handle   # without this the exit code of a process that was not waited for with -Wait reads as empty
    $limit = Get-JobTimeLimitMinutes $job
    $timedOut = $false
    if ($limit -gt 0 -and -not $p.WaitForExit([int][math]::Min($limit * 60000, [int]::MaxValue))) {
        $waited = try { (Read-Job $JobFile).waitingFor } catch { $null }
        & taskkill.exe /PID $p.Id /T /F | Out-Null   # the program and everything it started
        $timedOut = $true
    }
    $p.WaitForExit()
    $exit = $p.ExitCode
    $state = if ($exit -eq 0 -and -not $timedOut) { 'done' } else { 'failed' }
    if ($timedOut) { $note = 'stopped after ' + $limit + ' minutes (its time limit)' + $(if ($waited) { ', while it waited for you at ' + $waited.site }) }

    if (($job.agent -in 'claude-code', 'agy') -and -not $timedOut) {
        $text = ''
        if (Test-Path -LiteralPath $outFile) { $text = [IO.File]::ReadAllText($outFile, [Text.Encoding]::UTF8) }
        $toolName = if ($job.agent -eq 'agy') { 'Antigravity CLI' } else { 'Claude Code' }
        $r = if ($job.agent -eq 'agy') { Read-AgyResult -Text $text } else { Read-ClaudeCodeResult -Text $text }
        if ($r.ok) {
            [IO.File]::WriteAllText($resultFile, [string]$r.text, $utf8)
            $result = [ordered]@{ isError = $r.isError; sessionId = $r.sessionId; folder = $folder; costUsd = $r.costUsd; numTurns = $r.numTurns; durationMs = $r.durationMs; subtype = $r.subtype; resultFile = ('logs\' + $job.id + '.result.txt') }
            if ($r.isError) { $state = 'failed'; $note = $toolName + ' reported an error: ' + $r.subtype }
        } else {
            $note = 'no usable answer: ' + $r.note
            if ($state -eq 'done') { $state = 'failed' }
        }
    }
} catch {
    $state = 'failed'
    $note = $_.Exception.Message
} finally {
    if (Test-Path -LiteralPath $inFile) { Remove-Item -LiteralPath $inFile -Force -ErrorAction SilentlyContinue }
}
$job | Add-Member -NotePropertyName state -NotePropertyValue $state -Force
$job | Add-Member -NotePropertyName exitCode -NotePropertyValue $exit -Force
$job | Add-Member -NotePropertyName note -NotePropertyValue $note -Force
if ($result) { $job | Add-Member -NotePropertyName result -NotePropertyValue $result -Force }
$job | Add-Member -NotePropertyName endedAt -NotePropertyValue (Get-Stamp) -Force
$donePath = Join-Path $root ('done\' + (Split-Path -Leaf $JobFile))
Write-Job $job $donePath
Remove-Item -LiteralPath $JobFile -Force -ErrorAction SilentlyContinue
Add-LogLine $root ('END {0} state {1} exit {2} {3}' -f $job.id, $state, $exit, $note)
