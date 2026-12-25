# Puts one job in the queue. Example:
#   enqueue.ps1 -Name hello -Command powershell.exe -JobArgs '-NoProfile','-File','<path to hello.ps1>' -After (Get-Date).AddMinutes(5)
# Conditions (use at most one): -After <time>, -FileExists <path>, -ProcessExited <pid>. None = due at the next tick.
param(
    [Parameter(Mandatory = $true)][string]$Name,
    [Parameter(Mandatory = $true)][string]$Command,
    [string[]]$JobArgs,
    [string]$WorkDir,
    [string]$Agent = 'script',
    [datetime]$After,
    [string]$FileExists,
    [int]$ProcessExited,
    [ValidateRange(0, 100000)][int]$TimeLimitMinutes
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$root = Get-DispatcherDataRoot
$queue = Join-Path $root 'queue'
New-Item -ItemType Directory -Force -Path $queue | Out-Null
$cond = New-JobCondition (Get-Bound $PSBoundParameters 'After') $FileExists (Get-Bound $PSBoundParameters 'ProcessExited')
$id = New-JobId $root $Name
$job = [ordered]@{
    id        = $id
    agent     = $Agent
    createdAt = (Get-Stamp)
    condition = $cond
    action    = [ordered]@{ command = $Command; args = @($JobArgs); workdir = $WorkDir }
}
if ($PSBoundParameters.ContainsKey('TimeLimitMinutes')) { $job.timeLimitMinutes = $TimeLimitMinutes }   # card 2982B; a script has none unless given
if (Test-JobNeedsAllow ([pscustomobject]$job)) { $job.needsAllow = $true; $job.allowedAt = $null }   # an AI prompt waits for Allow (card 2754B)
$path = Join-Path $queue ($id + '.json')
Write-Job $job $path
Write-Output $path
