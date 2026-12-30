# Agent job dispatcher. One tick: start due jobs. Task Scheduler runs it every minute.
# Agent-neutral: a job is a condition plus a command line. Any AI agent is just a different command line.
# Needs PowerShell 7 (see common.ps1).
$ErrorActionPreference = 'Stop'
$scripts = $PSScriptRoot
. (Join-Path $scripts 'common.ps1')

# A task that an older Struo registered starts this in Windows PowerShell 5.1: go on in PowerShell 7. Without one, say so in the
# log (once, not every minute) and stop; Roda then shows that the dispatcher is not running, and install.ps1 says what to get.
if (-not (Test-PowerShellVersion)) {
    $pwsh = Find-Pwsh
    if ($pwsh) { & $pwsh -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath; exit $LASTEXITCODE }
    $dataRoot = Get-DispatcherDataRoot
    $last = Get-Content -LiteralPath (Join-Path $dataRoot 'dispatcher.log') -Tail 1 -ErrorAction SilentlyContinue
    if ($last -notlike ('*' + $script:PowerShellMissing)) { Add-LogLine $dataRoot ('ERROR ' + $script:PowerShellMissing) }
    exit 1
}

. (Join-Path $scripts 'adapters\claude-code.ps1')
. (Join-Path $scripts 'adapters\agy.ps1')
. (Join-Path $scripts 'quota-limit.ps1')
. (Join-Path $scripts 'web-common.ps1')
$root = Get-DispatcherDataRoot
$maxRunning = 2

# Keeps what a quota limit found in the queued job's own file (the time it waits for, why it is held), so the Code
# room's Jobs list can say so. It is written only when something changed.
function Set-JobQuotaFields($j, [string]$path, $resetAt, $hold) {
    $holdJson = if ($hold) { ($hold | ConvertTo-Json -Compress) } else { '' }
    $oldHold = if ($j.PSObject.Properties['quotaHold'] -and $j.quotaHold) { ($j.quotaHold | ConvertTo-Json -Compress) } else { '' }
    $oldReset = if ($j.PSObject.Properties['quotaResetAt']) { [string]$j.quotaResetAt } else { '' }
    if ($holdJson -eq $oldHold -and [string]$resetAt -eq $oldReset) { return }
    $fields = [ordered]@{ quotaHold = $hold }
    if ($resetAt) { $fields.quotaResetAt = [string]$resetAt }
    $null = Update-Job $path $fields
}

function Write-Log([string]$msg) { Add-LogLine $root $msg }

# Ends a job that cannot start: it moves from $path to the done list as failed, with the reason for the Jobs list.
function Stop-JobAsFailed($job, [string]$path, [string]$note) {
    $job | Add-Member -NotePropertyName state -NotePropertyValue 'failed' -Force
    $job | Add-Member -NotePropertyName note -NotePropertyValue $note -Force
    $job | Add-Member -NotePropertyName endedAt -NotePropertyValue (Get-Stamp) -Force
    Write-Job $job (Join-Path $root ('done\' + (Split-Path -Leaf $path)))
    Remove-Item -LiteralPath $path -Force
    Write-Log ('FAILED ' + $job.id + ' (' + $note + ')')
}

# Is the job's runner still there? Its process number alone is not enough: after a restart of the PC another PowerShell can have
# the same number. The runner starts right after startedAt, so a process that started much later is another one.
function Test-RunnerAlive($job) {
    $started = [datetime]::MinValue
    $known = [datetime]::TryParseExact([string]$job.startedAt, 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$started)
    if (-not $job.runnerPid) { return ($known -and $started -gt (Get-Date).AddMinutes(-2)) }   # the runner writes its number when it is up
    $p = Get-Process -Id $job.runnerPid -ErrorAction SilentlyContinue
    if (-not $p -or $p.ProcessName -notin 'pwsh', 'powershell') { return $false }
    return (-not $known -or -not $p.StartTime -or $p.StartTime -le $started.AddMinutes(5))
}

# A job file that cannot be read must not stop the jobs behind it: it moves to the done list as failed (the original text
# is kept beside it as <id>.unreadable.txt). A file written less than a minute ago may still be being written: it waits.
# Returns the job, or $null when the file was unreadable (moved), is busy, or is still being written.
function Read-JobOrSideline([IO.FileInfo]$file) {
    try { return (Read-Job $file.FullName) }
    catch [IO.IOException], [UnauthorizedAccessException] { return $null }   # busy or gone, not damaged: the next tick reads it
    catch { }

    if ($file.LastWriteTime -gt (Get-Date).AddMinutes(-1)) { return $null }
    $id = $file.BaseName
    $now = Get-Stamp
    $done = Join-Path $root 'done'
    $kept = Join-Path $done ($id + '.unreadable.txt')
    Move-Item -LiteralPath $file.FullName -Destination $kept -Force
    (Get-Item -LiteralPath $kept).LastWriteTime = Get-Date   # its 30 days in the done list start now
    Write-Job ([ordered]@{ id = $id; agent = 'script'; state = 'failed'; endedAt = $now; note = 'unreadable job file' }) (Join-Path $done ($id + '.json'))
    Write-Log ('FAILED ' + $id + ' (unreadable job file)')
    return $null
}

# One tick at a time: the lock is held for the life of this process.
$lock = $null
try {
    $lock = [IO.File]::Open((Join-Path $root 'dispatcher.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
} catch {
    exit 0
}

try {
    foreach ($d in 'queue', 'running', 'done', 'logs') {
        New-Item -ItemType Directory -Force -Path (Join-Path $root $d) | Out-Null
    }

    # agy's quota is asked for only while an agy job waits or runs, and at most every 5 minutes (card 3006A).
    if ((Test-AgyJobPending $root) -and (Update-AgyQuota) -eq $false) { Write-Log 'AGY-QUOTA could not be read (agy usage --json)' }

    # Heartbeat: proves the scheduler is calling us. The quota line is what the quota file says now (or why it says nothing).
    $quota = Get-ClaudeQuota
    $hb = @((Get-Stamp), ('user: ' + $env:USERNAME), (Get-QuotaHeartbeatLine $quota))
    Set-Content -LiteralPath (Join-Path $root 'heartbeat.txt') -Value $hb -Encoding ASCII

    $removed = Remove-OldJobs $root (Get-Date)
    if ($removed -gt 0) { Write-Log ('CLEANED ' + $removed + ' finished jobs older than ' + $script:KeepDays + ' days') }

    try { if (-not (Stop-IdleWebBrowserInTime)) { Write-Log 'ERROR web browser: it did not stop' } } catch { Write-Log ('ERROR web browser: ' + $_.Exception.Message) }

    # 1. Running jobs whose wrapper process vanished without writing a result: mark them lost.
    foreach ($f in Get-ChildItem -LiteralPath (Join-Path $root 'running') -Filter '*.json' -ErrorAction SilentlyContinue) {
        try {
            $job = Read-JobOrSideline $f
            if (-not $job -or (Test-RunnerAlive $job)) { continue }
            # The runner writes the result, then removes this file. A result that is there is never replaced.
            if (-not (Test-Path -LiteralPath (Join-Path $root ('done\' + $f.Name)))) {
                if (-not (Test-Path -LiteralPath $f.FullName)) { continue }
                $job | Add-Member -NotePropertyName state -NotePropertyValue 'lost' -Force
                $job | Add-Member -NotePropertyName endedAt -NotePropertyValue (Get-Stamp) -Force
                Write-Job $job (Join-Path $root ('done\' + $f.Name))
                Write-Log ("LOST " + $job.id + " (runner process is gone, no result written)")
            }
            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue
        } catch { Write-Log ('ERROR ' + $f.BaseName + ': ' + $_.Exception.Message) }
    }

    # 2. Start due jobs, oldest first, up to the limit.
    $running = @(Get-ChildItem -LiteralPath (Join-Path $root 'running') -Filter '*.json' -ErrorAction SilentlyContinue).Count
    foreach ($f in Get-ChildItem -LiteralPath (Join-Path $root 'queue') -Filter '*.json' -ErrorAction SilentlyContinue | Sort-Object Name) {
        if ($running -ge $maxRunning) { break }
        # One job that goes wrong must not stop the jobs behind it.
        try {
            $job = Read-JobOrSideline $f
            if (-not $job) { continue }
            # An AI prompt waits until allowedAt is set (card 2754B: it costs quota).
            if ((Test-JobNeedsAllow $job) -and -not $job.allowedAt) {
                if (-not $job.needsAllow) { $null = Update-Job $f.FullName @{ needsAllow = $true } }   # so the Jobs list shows Allow
                continue
            }
            # A job with a quota limit (card 2752B) starts only when the limit is met on a fresh reading; else it is held.
            if ($job.PSObject.Properties['quotaLimit'] -and $job.quotaLimit) {
                $keptReset = if ($job.PSObject.Properties['quotaResetAt']) { $job.quotaResetAt } else { $null }
                $jobQuota = if ($job.quotaLimit.source -in $null, 'claude-code-cli') { $quota } else { Get-ClaudeQuota -Path (Get-QuotaFilePath $job.quotaLimit.source) }
                try { $t = Test-QuotaLimit -Limit $job.quotaLimit -Quota $jobQuota -ResetAt $keptReset }
                catch { Stop-JobAsFailed $job $f.FullName 'its usage limit cannot be read'; continue }
                if (-not $t.ok) {
                    $hold = $null
                    if ($t.hold) { $hold = [ordered]@{ reason = $t.hold.reason; window = $t.hold.window; used = $t.hold.used; max = $t.hold.max; resetsAt = $t.hold.resetsAt } }
                    Set-JobQuotaFields $job $f.FullName $t.resetAt $hold
                    continue
                }
                $job | Add-Member -NotePropertyName quotaHold -NotePropertyValue $null -Force
            }
            $due = $true
            $c = $job.condition
            if ($c) {
                try {
                    switch ($c.type) {
                        'after'         { $due = ((Get-Date) -ge [datetime]$c.at) }
                        'fileExists'    { $due = (Test-Path -LiteralPath $c.path) }
                        'processExited' { $due = (-not (Get-Process -Id ([int]$c.pid) -ErrorAction SilentlyContinue)) }
                        default         { $due = $false; Write-Log ("SKIP " + $job.id + " unknown condition type " + $c.type) }
                    }
                } catch { Stop-JobAsFailed $job $f.FullName 'its start condition cannot be read'; continue }
            }
            if (-not $due) { continue }

            # The file is complete before the runner starts. From then on only the runner writes it: it adds its process number.
            $runPath = Join-Path $root ('running\' + $f.Name)
            Move-Item -LiteralPath $f.FullName -Destination $runPath
            $job | Add-Member -NotePropertyName state -NotePropertyValue 'running' -Force
            $job | Add-Member -NotePropertyName startedAt -NotePropertyValue (Get-Stamp) -Force
            Write-Job $job $runPath
            $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + (Join-Path $scripts 'runjob.ps1') + '"'), '-JobFile', ('"' + $runPath + '"'))
            try { $proc = Start-Process -FilePath (Get-OwnPwsh) -ArgumentList $argList -WindowStyle Hidden -PassThru }
            catch { Stop-JobAsFailed $job $runPath ('could not start: ' + $_.Exception.Message); continue }
            Write-Log ("START " + $job.id + " (" + $job.agent + ") runner pid " + $proc.Id)
            $running++
        } catch { Write-Log ('ERROR ' + $f.BaseName + ': ' + $_.Exception.Message) }
    }
} catch {
    Write-Log ("ERROR " + $_.Exception.Message)
} finally {
    if ($lock) { $lock.Dispose() }
}
