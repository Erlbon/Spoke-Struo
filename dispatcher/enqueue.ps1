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
$cond = $null
if ($PSBoundParameters.ContainsKey('After')) { $cond = @{ type = 'after'; at = $After.ToString('yyyy-MM-ddTHH:mm:ss') } }
elseif ($FileExists) { $cond = @{ type = 'fileExists'; path = $FileExists } }
elseif ($PSBoundParameters.ContainsKey('ProcessExited')) { $cond = @{ type = 'processExited'; pid = $ProcessExited } }
$id = '{0}-{1}' -f (Get-Date -Format 'yyyyMMdd-HHmmss'), $Name
$job = [ordered]@{
    id        = $id
    agent     = $Agent
    createdAt = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    condition = $cond
    action    = [ordered]@{ command = $Command; args = @($JobArgs); workdir = $WorkDir }
}
if ($PSBoundParameters.ContainsKey('TimeLimitMinutes')) { $job.timeLimitMinutes = $TimeLimitMinutes }   # card 2982B; a script has none unless given
$path = Join-Path $queue ($id + '.json')
$job | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $path -Encoding ASCII
Write-Output $path
