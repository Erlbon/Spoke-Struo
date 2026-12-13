# Agent job dispatcher. One tick: start due jobs. Task Scheduler runs it every minute.
# Agent-neutral: a job is a condition plus a command line. Any AI agent is just a different command line.
# ASCII only (Windows PowerShell 5.1 reads BOM-less files as ANSI).
$ErrorActionPreference = 'Stop'
$scripts = $PSScriptRoot
. (Join-Path $scripts 'common.ps1')
. (Join-Path $scripts 'adapters\claude-code.ps1')
. (Join-Path $scripts 'adapters\agy.ps1')
. (Join-Path $scripts 'quota-limit.ps1')
$root = Get-DispatcherDataRoot
$maxRunning = 2

# Keeps what a quota limit found in the queued job's own file (the time it waits for, why it is held), so the Code
# room's Jobs list can say so. The file is read again just before it is written, so an Allow or a Cancel made a
# moment ago is not lost; it is written only when something changed.
function Set-JobQuotaFields([string]$path, $resetAt, $hold) {
    $j = Read-Job $path
    $holdJson = if ($hold) { ($hold | ConvertTo-Json -Compress) } else { '' }
    $oldHold = if ($j.PSObject.Properties['quotaHold'] -and $j.quotaHold) { ($j.quotaHold | ConvertTo-Json -Compress) } else { '' }
    $oldReset = if ($j.PSObject.Properties['quotaResetAt']) { [string]$j.quotaResetAt } else { '' }
    if ($holdJson -eq $oldHold -and [string]$resetAt -eq $oldReset) { return }
    $j | Add-Member -NotePropertyName quotaHold -NotePropertyValue $hold -Force
    if ($resetAt) { $j | Add-Member -NotePropertyName quotaResetAt -NotePropertyValue ([string]$resetAt) -Force }
    Write-Job $j $path
}

function Write-Log([string]$msg) {
    $line = '{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
    Add-Content -LiteralPath (Join-Path $root 'dispatcher.log') -Value $line -Encoding ASCII
}

# A job file that cannot be read must not stop the jobs behind it: it moves to the done list as failed (the original text
# is kept beside it as <id>.unreadable.txt). A file written less than a minute ago may still be being written: it waits.
# Returns the job, or $null when the file was unreadable (moved) or is still being written.
function Read-JobOrSideline([IO.FileInfo]$file) {
    try { return (Read-Job $file.FullName) } catch { }
    if ($file.LastWriteTime -gt (Get-Date).AddMinutes(-1)) { return $null }
    $id = $file.BaseName
    $now = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $done = Join-Path $root 'done'
    Move-Item -LiteralPath $file.FullName -Destination (Join-Path $done ($id + '.unreadable.txt')) -Force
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
    if ((Test-AgyJobPending $root) -and -not (Update-AgyQuota)) { Write-Log 'AGY-QUOTA could not be read (agy usage --json)' }

    # Heartbeat: proves the scheduler is calling us. The quota line is what the quota file says now (or why it says nothing).
    $quota = Get-ClaudeQuota
    $hb = @((Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), ('user: ' + $env:USERNAME), (Get-QuotaHeartbeatLine $quota))
    Set-Content -LiteralPath (Join-Path $root 'heartbeat.txt') -Value $hb -Encoding ASCII

    $removed = Remove-OldJobs $root (Get-Date)
    if ($removed -gt 0) { Write-Log ('CLEANED ' + $removed + ' finished jobs older than ' + $script:KeepDays + ' days') }

    # 1. Running jobs whose wrapper process vanished without writing a result: mark them lost.
    foreach ($f in Get-ChildItem -LiteralPath (Join-Path $root 'running') -Filter '*.json' -ErrorAction SilentlyContinue) {
        $job = Read-JobOrSideline $f
        if (-not $job) { continue }
        $alive = $false
        if ($job.runnerPid) {
            $p = Get-Process -Id $job.runnerPid -ErrorAction SilentlyContinue
            if ($p -and $p.ProcessName -eq 'powershell') { $alive = $true }
        }
        if (-not $alive) {
            $job | Add-Member -NotePropertyName state -NotePropertyValue 'lost' -Force
            $job | Add-Member -NotePropertyName endedAt -NotePropertyValue (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') -Force
            Write-Job $job (Join-Path $root ('done\' + $f.Name))
            Remove-Item -LiteralPath $f.FullName -Force
            Write-Log ("LOST " + $job.id + " (runner process is gone, no result written)")
        }
    }

    # 2. Start due jobs, oldest first, up to the limit.
    $running = @(Get-ChildItem -LiteralPath (Join-Path $root 'running') -Filter '*.json' -ErrorAction SilentlyContinue).Count
    foreach ($f in Get-ChildItem -LiteralPath (Join-Path $root 'queue') -Filter '*.json' -ErrorAction SilentlyContinue | Sort-Object Name) {
        if ($running -ge $maxRunning) { break }
        $job = Read-JobOrSideline $f
        if (-not $job) { continue }
        # A job that needs Allow (card 2754B: a real agent prompt costs quota) waits until allowedAt is set.
        if ($job.needsAllow -and -not $job.allowedAt) { continue }
        # A job with a quota limit (card 2752B) starts only when the limit is met on a fresh reading; else it is held.
        if ($job.PSObject.Properties['quotaLimit'] -and $job.quotaLimit) {
            $keptReset = if ($job.PSObject.Properties['quotaResetAt']) { $job.quotaResetAt } else { $null }
            $jobQuota = if ($job.quotaLimit.source -in $null, 'claude-code-cli') { $quota } else { Get-ClaudeQuota -Path (Get-QuotaFilePath $job.quotaLimit.source) }
            $t = Test-QuotaLimit -Limit $job.quotaLimit -Quota $jobQuota -ResetAt $keptReset
            if (-not $t.ok) {
                $hold = $null
                if ($t.hold) { $hold = [ordered]@{ reason = $t.hold.reason; window = $t.hold.window; used = $t.hold.used; max = $t.hold.max; resetsAt = $t.hold.resetsAt } }
                Set-JobQuotaFields $f.FullName $t.resetAt $hold
                continue
            }
            if ($job.PSObject.Properties['quotaHold'] -and $job.quotaHold) {
                Set-JobQuotaFields $f.FullName $t.resetAt $null
                $job = Read-Job $f.FullName
            }
        }
        $due = $true
        $c = $job.condition
        if ($c) {
            switch ($c.type) {
                'after'         { $due = ((Get-Date) -ge [datetime]$c.at) }
                'fileExists'    { $due = (Test-Path -LiteralPath $c.path) }
                'processExited' { $due = (-not (Get-Process -Id ([int]$c.pid) -ErrorAction SilentlyContinue)) }
                default         { $due = $false; Write-Log ("SKIP " + $job.id + " unknown condition type " + $c.type) }
            }
        }
        if (-not $due) { continue }

        $runPath = Join-Path $root ('running\' + $f.Name)
        Move-Item -LiteralPath $f.FullName -Destination $runPath -Force
        $runner = Join-Path $scripts 'runjob.ps1'
        $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $runner + '"'), '-JobFile', ('"' + $runPath + '"'))
        $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -WindowStyle Hidden -PassThru
        $job | Add-Member -NotePropertyName runnerPid -NotePropertyValue $proc.Id -Force
        $job | Add-Member -NotePropertyName state -NotePropertyValue 'running' -Force
        $job | Add-Member -NotePropertyName startedAt -NotePropertyValue (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') -Force
        Write-Job $job $runPath
        Write-Log ("START " + $job.id + " (" + $job.agent + ") runner pid " + $proc.Id)
        $running++
    }
} catch {
    Write-Log ("ERROR " + $_.Exception.Message)
} finally {
    if ($lock) { $lock.Dispose() }
}
