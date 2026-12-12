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
