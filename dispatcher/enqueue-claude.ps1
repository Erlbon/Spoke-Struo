# Puts one Claude Code prompt job in the queue (card 2753A). The job waits for Allow (card 2754B) before it starts:
# a real prompt costs quota, so it never starts on its own. Example:
#   enqueue-claude.ps1 -Name review -Prompt 'Read the README and list three problems.' -WorkDir <a project folder> -After (Get-Date).AddHours(1)
#   allow-job.ps1 -Id <the id this prints>
# Conditions (use at most one): -After <time>, -FileExists <path>, -ProcessExited <pid>. None = due at the next tick.
# ASCII only (Windows PowerShell 5.1 reads BOM-less files as ANSI); the job file itself is UTF-8, so the prompt may hold any letters.
param(
    [Parameter(Mandatory = $true)][string]$Name,
    [Parameter(Mandatory = $true)][string]$Prompt,
    [string]$WorkDir,
    [string]$Model,
    [int]$MaxTurns,
    [string]$PermissionMode,
    [string[]]$AllowedTools,
    [double]$MaxBudgetUsd,
    [datetime]$After,
    [string]$FileExists,
    [int]$ProcessExited
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
. (Join-Path $PSScriptRoot 'adapters\claude-code.ps1')
$queue = Join-Path (Get-DispatcherDataRoot) 'queue'
New-Item -ItemType Directory -Force -Path $queue | Out-Null
$cond = $null
if ($PSBoundParameters.ContainsKey('After')) { $cond = @{ type = 'after'; at = $After.ToString('yyyy-MM-ddTHH:mm:ss') } }
elseif ($FileExists) { $cond = @{ type = 'fileExists'; path = $FileExists } }
elseif ($PSBoundParameters.ContainsKey('ProcessExited')) { $cond = @{ type = 'processExited'; pid = $ProcessExited } }

$cmdArgs = @{}
foreach ($k in 'Model', 'MaxTurns', 'PermissionMode', 'AllowedTools', 'MaxBudgetUsd') {
    if ($PSBoundParameters.ContainsKey($k)) { $cmdArgs[$k] = $PSBoundParameters[$k] }
}
$c = Get-ClaudeCodeCommand @cmdArgs

$id = '{0}-{1}' -f (Get-Date -Format 'yyyyMMdd-HHmmss'), $Name
$job = [ordered]@{
    id         = $id
    agent      = 'claude-code'
    createdAt  = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    needsAllow = $true
    allowedAt  = $null
    condition  = $cond
    action     = [ordered]@{ command = $c.command; args = @($c.args); workdir = $WorkDir; stdin = $Prompt }
}
$path = Join-Path $queue ($id + '.json')
[IO.File]::WriteAllText($path, ($job | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
Write-Output $id
