# Shared by the dispatcher scripts. ASCII only (Windows PowerShell 5.1 reads BOM-less files as ANSI).

function Get-DispatcherDataRoot {
    # Where the queue, the running and done jobs, the logs, the heartbeat and the lock live: the dispatcher folder of
    # Spoke-Struo's data folder, in the normal user profile (not under AppData: a program the Claude app starts writes
    # to a private copy of AppData), so a program that shows the queue (Roda's Code room) and the dispatcher find the
    # same folder wherever the scripts are. STRUO_HOME overrides the data folder. Created when it is not there.
    $home_ = if ($env:STRUO_HOME) { $env:STRUO_HOME } else { Join-Path $env:USERPROFILE '.spoke-struo' }
    $root = Join-Path $home_ 'dispatcher'
    New-Item -ItemType Directory -Force -Path $root | Out-Null
    return $root
}

# Job files are UTF-8 (a prompt may hold any letters); Windows PowerShell 5.1 would read them as ANSI by default.
function Read-Job([string]$path) { return ([IO.File]::ReadAllText($path) | ConvertFrom-Json) }
function Write-Job($job, [string]$path) {
    [IO.File]::WriteAllText($path, ($job | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
}

# Card 2982B: how long a job may run before the runner stops it, in minutes; 0 = never. A job's own timeLimitMinutes wins
# (the Code room's form writes 0 when its box is empty); without one, a Claude Code prompt gets 120 and a script gets none.
function Get-JobTimeLimitMinutes($job) {
    if ($job.PSObject.Properties['timeLimitMinutes'] -and $null -ne $job.timeLimitMinutes) { return [double]$job.timeLimitMinutes }
    if ($job.agent -in 'claude-code', 'agy') { return 120 }
    return 0
}

# What the enqueue scripts share. $null means "not given" ($Bound is the script's $PSBoundParameters).
function Get-Bound($Bound, [string]$Name) { if ($Bound.ContainsKey($Name)) { return $Bound[$Name] } return $null }

# The condition a job waits for ($null = due at the next tick); at most one of the three is given.
function New-JobCondition($After, [string]$FileExists, $ProcessExited) {
    if ($null -ne $After) { return @{ type = 'after'; at = ([datetime]$After).ToString('yyyy-MM-ddTHH:mm:ss') } }
    if ($FileExists) { return @{ type = 'fileExists'; path = $FileExists } }
    if ($null -ne $ProcessExited) { return @{ type = 'processExited'; pid = $ProcessExited } }
    return $null
}

# A quota limit (card 2752B) on the quota file of $Source; $null when no limit is given.
function New-QuotaLimit([string]$Source, $MaxFiveHourPercent, $MaxWeekPercent, [bool]$WaitForFiveHourReset) {
    if ($null -eq $MaxFiveHourPercent -and $null -eq $MaxWeekPercent -and -not $WaitForFiveHourReset) { return $null }
    $limit = [ordered]@{ source = $Source }
    if ($null -ne $MaxFiveHourPercent) { $limit.fiveHourMaxPercent = $MaxFiveHourPercent }
    if ($null -ne $MaxWeekPercent) { $limit.weekMaxPercent = $MaxWeekPercent }
    if ($WaitForFiveHourReset) { $limit.waitForFiveHourReset = $true }
    return $limit
}

# Puts one agent prompt job in the queue. It waits for Allow (card 2754B): a real prompt costs quota. Returns the job's id.
function Add-PromptJob([string]$Name, [string]$Agent, $Action, $Condition, $QuotaLimit, $TimeLimitMinutes) {
    $queue = Join-Path (Get-DispatcherDataRoot) 'queue'
    New-Item -ItemType Directory -Force -Path $queue | Out-Null
    $id = '{0}-{1}' -f (Get-Date -Format 'yyyyMMdd-HHmmss'), $Name
    $job = [ordered]@{
        id         = $id
        agent      = $Agent
        createdAt  = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
        needsAllow = $true
        allowedAt  = $null
        condition  = $Condition
        action     = $Action
    }
    if ($QuotaLimit) { $job.quotaLimit = $QuotaLimit }
    if ($null -ne $TimeLimitMinutes) { $job.timeLimitMinutes = $TimeLimitMinutes }
    Write-Job $job (Join-Path $queue ($id + '.json'))
    return $id
}

# Card 2983A: finished jobs, their logs and answers, and the log file's lines are kept this long.
$script:KeepDays = 30

# Deletes done jobs older than $Days days (by the file's time) with their logs and answers, and cuts dispatcher.log to its
# last $Days days. Returns how many jobs it deleted.
function Remove-OldJobs([string]$root, [datetime]$now, [int]$Days = $script:KeepDays) {
    $cutoff = $now.AddDays(-$Days)
    $n = 0
    foreach ($f in Get-ChildItem -LiteralPath (Join-Path $root 'done') -File -ErrorAction SilentlyContinue) {
        if ($f.LastWriteTime -ge $cutoff) { continue }
        $id = $f.Name -replace '\.(json|unreadable\.txt)$', ''
        Remove-Item -LiteralPath $f.FullName -Force
        foreach ($l in Get-ChildItem -LiteralPath (Join-Path $root 'logs') -Filter ($id + '.*') -ErrorAction SilentlyContinue) { Remove-Item -LiteralPath $l.FullName -Force }
        if ($f.Name -like '*.json') { $n++ }
    }
    $log = Join-Path $root 'dispatcher.log'
    if (Test-Path -LiteralPath $log) {
        $lines = @(Get-Content -LiteralPath $log)
        $keep = @($lines | Where-Object { $_.Length -lt 10 -or $_.Substring(0, 10) -ge $cutoff.ToString('yyyy-MM-dd') })
        if ($keep.Count -lt $lines.Count) { Set-Content -LiteralPath $log -Value $keep -Encoding ASCII }
    }
    return $n
}
