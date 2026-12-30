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

# Puts this process in a group of its own (a Windows job object). Every program that it starts is then in the group too, also one
# whose own parent has ended, which taskkill /T does not find. Returns the group.
function Enter-JobGroup {
    Add-Type -Namespace Struo -Name JobGroup -MemberDefinition @"
[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] public static extern IntPtr CreateJobObjectW(IntPtr security, string name);
[DllImport("kernel32.dll", SetLastError = true)] public static extern bool AssignProcessToJobObject(IntPtr group, IntPtr process);
[DllImport("kernel32.dll", SetLastError = true)] public static extern bool QueryInformationJobObject(IntPtr group, int kind, IntPtr info, int size, IntPtr returned);
"@
    $group = [Struo.JobGroup]::CreateJobObjectW([IntPtr]::Zero, [NullString]::Value)
    if (-not [Struo.JobGroup]::AssignProcessToJobObject($group, [Diagnostics.Process]::GetCurrentProcess().Handle)) { throw 'the time limit cannot be set' }
    return $group
}

# Ends every program in the group but this one. More than once: a program can start another while it is being ended.
function Stop-JobGroup([IntPtr]$Group) {
    $most = 1000
    $size = 8 + 8 * $most
    $list = [Runtime.InteropServices.Marshal]::AllocHGlobal($size)
    try {
        for ($i = 0; $i -lt 50; $i++) {
            $null = [Struo.JobGroup]::QueryInformationJobObject($Group, 3, $list, $size, [IntPtr]::Zero)   # 3 = the process numbers: two counts, then the numbers
            $count = [Runtime.InteropServices.Marshal]::ReadInt32($list, 4)
            $others = @(for ($k = 0; $k -lt $count; $k++) { [Runtime.InteropServices.Marshal]::ReadInt64($list, 8 + 8 * $k) }) -ne $PID
            if (-not $others.Count) { return }
            Stop-Process -Id $others -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 100
        }
    } finally { [Runtime.InteropServices.Marshal]::FreeHGlobal($list) }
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
    # A conversation can be continued only from the folder it ran in, so the result says which one.
    $folder = if ($job.action.workdir) { [string]$job.action.workdir }
        elseif (Test-JobNeedsAllow $job) { (New-Item -ItemType Directory -Force -Path (Get-JobWorkFolder $root $job.id)).FullName }
        else { (Get-Location).ProviderPath }
    $sp.WorkingDirectory = [WildcardPattern]::Escape($folder)   # Start-Process reads [ ] as a pattern: "Proj[1]" would run in "Proj1"
    if ($job.action.stdin) {
        $stdinText = if ($job.agent -eq 'agy') { ConvertTo-AgyInput $(if ($web) { Add-WebToAgyPrompt ([string]$job.action.stdin) } else { [string]$job.action.stdin }) } else { [string]$job.action.stdin }
        [IO.File]::WriteAllText($inFile, $stdinText, $utf8)
        $sp.RedirectStandardInput = $inFile
    }
    $limit = Get-JobTimeLimitMinutes $job
    if ($limit -gt 0) { $group = Enter-JobGroup }
    $p = Start-Process @sp
    $null = $p.Handle   # without this the exit code of a process that was not waited for with -Wait reads as empty
    $timedOut = $false
    if ($limit -gt 0 -and -not $p.WaitForExit([int][math]::Min($limit * 60000, [int]::MaxValue))) {
        $waited = try { (Read-Job $JobFile).waitingFor } catch { $null }
        Stop-JobGroup $group
        $timedOut = $true
    }
    $p.WaitForExit()
    $exit = $p.ExitCode
    $state = if ($exit -eq 0 -and -not $timedOut) { 'done' } else { 'failed' }
    if ($timedOut) { $note = 'stopped after ' + $limit + ' minutes (its time limit)' + $(if ($waited) { ', while it waited for you at ' + $waited.site }) }

    if (($job.agent -in 'claude-code', 'agy') -and -not $timedOut) {
        # A program that the AI left running can still hold the file open for writing.
        $reader = [IO.StreamReader]::new([IO.File]::Open($outFile, 'Open', 'Read', 'ReadWrite, Delete'), [Text.Encoding]::UTF8)
        try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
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
