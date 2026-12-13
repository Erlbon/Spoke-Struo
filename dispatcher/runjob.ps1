# Runs ONE job from the running folder, waits for it, writes the result to the done folder.
# A job with action.stdin gets that text on its standard input (the Claude Code adapter sends the prompt that way).
# A job of agent claude-code also gets its answer read from the output (adapters\claude-code.ps1).
param([Parameter(Mandatory = $true)][string]$JobFile)
$ErrorActionPreference = 'Stop'
$scripts = $PSScriptRoot
. (Join-Path $scripts 'common.ps1')
. (Join-Path $scripts 'adapters\claude-code.ps1')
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

$job = [IO.File]::ReadAllText($JobFile) | ConvertFrom-Json
$outFile = Join-Path $root ('logs\' + $job.id + '.out.txt')
$errFile = Join-Path $root ('logs\' + $job.id + '.err.txt')
$inFile = Join-Path $root ('logs\' + $job.id + '.in.txt')
$resultFile = Join-Path $root ('logs\' + $job.id + '.result.txt')
$exit = $null
$note = ''
$result = $null
try {
    $cmd = Get-Command $job.action.command -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) { throw ('command not found: ' + $job.action.command) }
    $sp = @{
        FilePath               = $cmd.Source
        WindowStyle            = 'Hidden'
        PassThru               = $true
        RedirectStandardOutput = $outFile
        RedirectStandardError  = $errFile
    }
    $a = @($job.action.args | Where-Object { $_ -ne $null -and $_ -ne '' })
    if ($a.Count -gt 0) { $sp.ArgumentList = (($a | ForEach-Object { ConvertTo-ArgString ([string]$_) }) -join ' ') }
    if ($job.action.workdir) { $sp.WorkingDirectory = $job.action.workdir }
    if ($job.action.stdin) {
        [IO.File]::WriteAllText($inFile, [string]$job.action.stdin, $utf8)
        $sp.RedirectStandardInput = $inFile
    }
    $p = Start-Process @sp
    $null = $p.Handle   # without this the exit code of a process that was not waited for with -Wait reads as empty
    $limit = Get-JobTimeLimitMinutes $job
    $timedOut = $false
    if ($limit -gt 0 -and -not $p.WaitForExit($limit * 60000)) {
        & taskkill.exe /PID $p.Id /T /F | Out-Null   # the program and everything it started
        $timedOut = $true
    }
    $p.WaitForExit()
    $exit = $p.ExitCode
    $state = if ($exit -eq 0 -and -not $timedOut) { 'done' } else { 'failed' }
    if ($timedOut) { $note = 'stopped after ' + $limit + ' minutes (its time limit)' }

    if ($job.agent -eq 'claude-code' -and -not $timedOut) {
        $text = ''
        if (Test-Path -LiteralPath $outFile) { $text = [IO.File]::ReadAllText($outFile, [Text.Encoding]::UTF8) }
        $r = Read-ClaudeCodeResult -Text $text
        if ($r.ok) {
            [IO.File]::WriteAllText($resultFile, [string]$r.text, $utf8)
            $result = [ordered]@{ isError = $r.isError; sessionId = $r.sessionId; costUsd = $r.costUsd; numTurns = $r.numTurns; durationMs = $r.durationMs; subtype = $r.subtype; resultFile = ('logs\' + $job.id + '.result.txt') }
            if ($r.isError) { $state = 'failed'; $note = 'Claude Code reported an error: ' + $r.subtype }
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
$job | Add-Member -NotePropertyName endedAt -NotePropertyValue (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') -Force
$donePath = Join-Path $root ('done\' + (Split-Path -Leaf $JobFile))
[IO.File]::WriteAllText($donePath, ($job | ConvertTo-Json -Depth 6), $utf8)
Remove-Item -LiteralPath $JobFile -Force -ErrorAction SilentlyContinue
Add-Content -LiteralPath (Join-Path $root 'dispatcher.log') -Encoding ASCII -Value ('{0} END {1} state {2} exit {3} {4}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $job.id, $state, $exit, $note)
