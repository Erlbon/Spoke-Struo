# Shared by the dispatcher scripts. They need PowerShell 7.5 or newer. This file, install.ps1, uninstall.ps1, the start of
# dispatcher.ps1 and the status line must also run in Windows PowerShell 5.1: Roda starts the installer with it, a scheduled
# task made by an older Struo starts the dispatcher with it, and a user's older status-line setting names it.
# So: ASCII only (5.1 reads BOM-less files as ANSI), and no syntax that is new in 7 in those files.

# 7.5 is the first version whose ConvertFrom-Json can leave a date as text (-DateKind).
$script:NeededPowerShell = [version]'7.5'
$script:PowerShellMissing = 'PowerShell 7.5 or newer is needed. Get it from https://aka.ms/powershell and try again.'

function Test-PowerShellVersion { return ([version]('{0}.{1}' -f $PSVersionTable.PSVersion.Major, $PSVersionTable.PSVersion.Minor) -ge $script:NeededPowerShell) }

# The PowerShell 7 to run the scripts with, or $null. The usual folders are tried too: a program that was started before the
# install has the old PATH. Each one found is asked for its version.
function Find-Pwsh {
    $found = @(Get-Command pwsh.exe -CommandType Application -All -ErrorAction SilentlyContinue | ForEach-Object { $_.Source })
    if ($env:ProgramFiles) { $found += Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe' }
    if ($env:LOCALAPPDATA) { $found += Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\pwsh.exe' }
    foreach ($p in ($found | Select-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $p)) { continue }
        try {
            $v = & $p -NoProfile -NonInteractive -Command '''{0}.{1}'' -f $PSVersionTable.PSVersion.Major, $PSVersionTable.PSVersion.Minor'
            if ([version][string]$v -ge $script:NeededPowerShell) { return $p }
        } catch { }
    }
    return $null
}

# The PowerShell this script runs in, for starting another script. The Store's copy lives in a folder with its version in the
# name, which an update removes, so its fixed alias is used instead.
function Get-OwnPwsh {
    $own = (Get-Process -Id $PID).Path
    if ($own -like '*\WindowsApps\Microsoft.PowerShell*') { return (Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\pwsh.exe') }
    return $own
}

# PowerShell 7 turns text that looks like a date into a date, and loses its time zone on the way. Every JSON file is read here.
function ConvertFrom-JsonText([string]$Text) {
    if (Test-PowerShellVersion) { return ($Text | ConvertFrom-Json -DateKind String) }
    return ($Text | ConvertFrom-Json)
}

# The time as every job file, log line and the heartbeat hold it. Not Get-Date -Format: that follows Windows' regional
# settings, and some (Danish, Finnish) write 20.15.00, which Roda cannot read.
function Get-Stamp([datetime]$At = (Get-Date)) { return $At.ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture) }

# Adds a line to dispatcher.log. Several scripts and Roda write to it, so it can be busy for a moment. Never fails: a log line
# is not worth a job.
function Add-LogLine([string]$root, [string]$msg) {
    $line = (Get-Stamp) + ' ' + $msg
    for ($i = 0; $i -lt 5; $i++) {
        try { Add-Content -LiteralPath (Join-Path $root 'dispatcher.log') -Value $line -Encoding ASCII -ErrorAction Stop; return } catch { Start-Sleep -Milliseconds 50 }
    }
}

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

# Roda, the scripts and a virus scanner use the same files, so one can be busy for a moment. Tries for about a second.
function Invoke-WhenFree([scriptblock]$Do) {
    for ($try = 1; ; $try++) {
        try { return (& $Do) } catch [IO.IOException], [UnauthorizedAccessException] {
            if ($try -ge 20) { throw }
            Start-Sleep -Milliseconds 50
        }
    }
}

# Job files are UTF-8 (a prompt may hold any letters). They are written beside and then moved into place, so a reader never
# sees half a file.
function Read-Job([string]$path) {
    $job = ConvertFrom-JsonText (Invoke-WhenFree { [IO.File]::ReadAllText($path) })
    if ($job -isnot [Management.Automation.PSCustomObject]) { throw ('not a job file: ' + $path) }
    return $job
}
function Write-Job($job, [string]$path) {
    $tmp = $path + '.tmp'
    [IO.File]::WriteAllText($tmp, ($job | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
    Invoke-WhenFree { Move-Item -LiteralPath $tmp -Destination $path -Force -ErrorAction Stop }
}

# Sets fields in a job file that is there. Returns $false, and writes nothing, when the file is gone: a job that was cancelled
# in the meantime must not come back.
function Update-Job([string]$path, [Collections.IDictionary]$fields) {
    if (-not (Test-Path -LiteralPath $path)) { return $false }
    $tmp = $path + '.tmp'
    try {
        $job = Read-Job $path
        foreach ($k in $fields.Keys) { $job | Add-Member -NotePropertyName $k -NotePropertyValue $fields[$k] -Force }
        [IO.File]::WriteAllText($tmp, ($job | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
        Invoke-WhenFree { [IO.File]::Replace($tmp, $path, [NullString]::Value) }   # fails when $path is gone
        return $true
    } catch [IO.FileNotFoundException] {
        return $false
    } finally {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
}

# Card 2754B: a prompt for an AI never starts without Allow, also when its job file does not say needsAllow.
function Test-JobNeedsAllow($job) {
    if ($job.needsAllow -or $job.agent -in 'claude-code', 'agy') { return $true }
    return ([IO.Path]::GetFileNameWithoutExtension([string]$job.action.command) -in 'claude', 'agy')
}

# Where an AI job without a work folder runs. Task Scheduler starts the dispatcher in Windows\System32, which is no place for one.
function Get-JobWorkFolder([string]$root, [string]$id) { return (Join-Path (Split-Path -Parent $root) ('work\' + $id)) }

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
    if (([int]($null -ne $After) + [int][bool]$FileExists + [int]($null -ne $ProcessExited)) -gt 1) { throw 'use only one of -After, -FileExists and -ProcessExited' }
    if ($null -ne $After) { return @{ type = 'after'; at = ([datetime]$After).ToString('yyyy-MM-ddTHH:mm:ss', [Globalization.CultureInfo]::InvariantCulture) } }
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

# A new job's id: the time and the name, with a number after it when there is one already. The same rule as Roda's JobQueue: a
# name keeps its letters, digits, dashes and underscores, because Roda does not show a job whose id holds anything else.
function New-JobId([string]$root, [string]$Name) {
    $safe = $Name.Trim().Replace(' ', '-') -replace '[^\p{L}\p{Nd}_-]', ''
    if (-not $safe) { throw 'the name needs at least one letter or digit' }
    if ($safe.Length -gt 50) { $safe = $safe.Substring(0, 50) }
    $base = (Get-Date).ToString('yyyyMMdd-HHmmss', [Globalization.CultureInfo]::InvariantCulture) + '-' + $safe
    $id = $base
    for ($n = 2; @('queue', 'running', 'done' | Where-Object { Test-Path -LiteralPath (Join-Path $root ($_ + '\' + $id + '.json')) }).Count -gt 0; $n++) { $id = $base + '-' + $n }
    return $id
}

# Puts one agent prompt job in the queue. It waits for Allow (card 2754B): a real prompt costs quota. Returns the job's id.
function Add-PromptJob([string]$Name, [string]$Agent, $Action, $Condition, $QuotaLimit, $TimeLimitMinutes, [bool]$AllowWeb) {
    $root = Get-DispatcherDataRoot
    $queue = Join-Path $root 'queue'
    New-Item -ItemType Directory -Force -Path $queue | Out-Null
    $id = New-JobId $root $Name
    $job = [ordered]@{
        id         = $id
        agent      = $Agent
        createdAt  = (Get-Stamp)
        needsAllow = $true
        allowedAt  = $null
        condition  = $Condition
        action     = $Action
    }
    if ($QuotaLimit) { $job.quotaLimit = $QuotaLimit }
    if ($null -ne $TimeLimitMinutes) { $job.timeLimitMinutes = $TimeLimitMinutes }
    if ($AllowWeb) { $job.allowWeb = $true }
    Write-Job $job (Join-Path $queue ($id + '.json'))
    return $id
}

# Card 2983A: finished jobs, their logs and answers, and the log file's lines are kept this long.
$script:KeepDays = 30

# Deletes done jobs older than $Days days (by the file's time) with their logs and answers, and cuts dispatcher.log to its
# last $Days days. Returns how many jobs it deleted. A file that another program holds open waits for the next time.
function Remove-OldJobs([string]$root, [datetime]$now, [int]$Days = $script:KeepDays) {
    $cutoff = $now.AddDays(-$Days)
    $n = 0
    foreach ($f in Get-ChildItem -LiteralPath (Join-Path $root 'done') -File -ErrorAction SilentlyContinue) {
        if ($f.LastWriteTime -ge $cutoff) { continue }
        $id = $f.Name -replace '\.(json|unreadable\.txt)$', ''
        try {
            # The logs by their full names: "<id>.*" would also take the logs of a job whose id starts with this one's.
            foreach ($ext in '.out.txt', '.err.txt', '.in.txt', '.result.txt') {
                $l = Join-Path $root ('logs\' + $id + $ext)
                if (Test-Path -LiteralPath $l) { Remove-Item -LiteralPath $l -Force -ErrorAction Stop }
            }
            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
            if ($f.Name -like '*.json') { $n++ }
            [IO.Directory]::Delete((Get-JobWorkFolder $root $id))   # only an empty one: files that the AI made stay
        } catch { }
    }
    $log = Join-Path $root 'dispatcher.log'
    if (Test-Path -LiteralPath $log) { try {
        $lines = @(Get-Content -LiteralPath $log)
        $keep = @($lines | Where-Object { $_.Length -lt 10 -or $_.Substring(0, 10) -ge $cutoff.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) })
        if ($keep.Count -lt $lines.Count) { Set-Content -LiteralPath $log -Value $keep -Encoding ASCII }
    } catch { } }
    return $n
}
