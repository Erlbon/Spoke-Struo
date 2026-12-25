# Registers the real scheduled task the way Roda does (install.ps1 in Windows PowerShell 5.1), waits until Task Scheduler has run a
# job through it, and removes the task. For GitHub's test PC only: it uses the real task name and the real data folder.
param([string]$Scripts = (Split-Path -Parent $PSScriptRoot))   # the dispatcher folder to test: this one, or the packed one
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true') { throw 'This test replaces the real scheduled task. It runs only on GitHub.' }
$src = (Resolve-Path $Scripts).Path
$ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$root = Join-Path $env:USERPROFILE '.spoke-struo\dispatcher'
& $ps51 -NoProfile -ExecutionPolicy Bypass -File (Join-Path $src 'install.ps1')
if ($LASTEXITCODE -ne 0) { throw 'install.ps1 failed' }
$action = (Get-ScheduledTask -TaskName 'Spoke-Struo dispatcher').Actions[0]
Write-Host ($action.Execute + ' ' + $action.Arguments)
if ($action.Arguments -notlike '*pwsh.exe*') { throw 'the task does not start PowerShell 7' }
try {
    $path = [string](& (Join-Path $src 'enqueue.ps1') -Name tasktest -Command cmd.exe -JobArgs '/c', 'echo hello')
    $done = $path.Replace('\queue\', '\done\')
    # The task starts a minute after it is made. A session without a signed-in desktop needs a push: the task runs only for a signed-in user.
    $end = (Get-Date).AddSeconds(150)
    while ((Get-Date) -lt $end -and -not (Test-Path -LiteralPath $done)) { Start-Sleep -Seconds 2 }
    $info = Get-ScheduledTaskInfo -TaskName 'Spoke-Struo dispatcher'
    Write-Host ('last run ' + $info.LastRunTime + ', result ' + $info.LastTaskResult)
    if (-not (Test-Path -LiteralPath $done)) { throw 'Task Scheduler did not run the job within 150 seconds' }
    $job = Get-Content -Raw -LiteralPath $done | ConvertFrom-Json
    if ($job.state -ne 'done') { throw ('the job ended as ' + $job.state + ': ' + $job.note) }
    Get-Content -LiteralPath (Join-Path $root 'heartbeat.txt'), (Join-Path $root 'dispatcher.log')
    Write-Host 'Task Scheduler ran the job in PowerShell 7.'
} finally {
    & $ps51 -NoProfile -ExecutionPolicy Bypass -File (Join-Path $src 'uninstall.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'uninstall.ps1 failed' }
}
if (Get-ScheduledTask -TaskName 'Spoke-Struo dispatcher' -ErrorAction SilentlyContinue) { throw 'uninstall.ps1 left the task' }
