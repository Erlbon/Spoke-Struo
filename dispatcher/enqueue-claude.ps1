# Puts one Claude Code prompt job in the queue (card 2753A). The job waits for Allow (card 2754B) before it starts:
# a real prompt costs quota, so it never starts on its own. Example:
#   enqueue-claude.ps1 -Name review -Prompt 'Read the README and list three problems.' -WorkDir <a project folder> -After (Get-Date).AddHours(1)
#   allow-job.ps1 -Id <the id this prints>
# Conditions (use at most one): -After <time>, -FileExists <path>, -ProcessExited <pid>. None = due at the next tick.
# Quota limits (card 2752B; any of them, none = no limit): -MaxFiveHourPercent 80 ("do not start while the 5-hour limit is above
# 80%"), -MaxWeekPercent 90, or -WaitForFiveHourReset (start when the current 5-hour window has reset; not with
# -MaxFiveHourPercent). A limited job starts only on a fresh quota reading (see quota-limit.ps1); until then it is held.
# Time limit (card 2982B): -TimeLimitMinutes 90 stops the job after 90 minutes; 0 = never. Without it a prompt is stopped after 120.
# -AllowWeb lets the job read public web pages with Struo's own web tool (web.ps1).
# The job file is UTF-8, so the prompt may hold any letters.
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
    [int]$ProcessExited,
    [ValidateRange(0, 100)][int]$MaxFiveHourPercent,
    [ValidateRange(0, 100)][int]$MaxWeekPercent,
    [switch]$WaitForFiveHourReset,
    [ValidateRange(0, 100000)][int]$TimeLimitMinutes,
    [switch]$AllowWeb
)
$ErrorActionPreference = 'Stop'
if ($WaitForFiveHourReset -and $PSBoundParameters.ContainsKey('MaxFiveHourPercent')) { throw '-WaitForFiveHourReset and -MaxFiveHourPercent cannot be used together' }
. (Join-Path $PSScriptRoot 'common.ps1')
. (Join-Path $PSScriptRoot 'adapters\claude-code.ps1')
$cond = New-JobCondition (Get-Bound $PSBoundParameters 'After') $FileExists (Get-Bound $PSBoundParameters 'ProcessExited')

$cmdArgs = @{}
foreach ($k in 'Model', 'MaxTurns', 'PermissionMode', 'AllowedTools', 'MaxBudgetUsd') {
    if ($PSBoundParameters.ContainsKey($k)) { $cmdArgs[$k] = $PSBoundParameters[$k] }
}
$c = Get-ClaudeCodeCommand @cmdArgs

$limit = New-QuotaLimit 'claude-code-cli' (Get-Bound $PSBoundParameters 'MaxFiveHourPercent') (Get-Bound $PSBoundParameters 'MaxWeekPercent') $WaitForFiveHourReset
$action = [ordered]@{ command = $c.command; args = @($c.args); workdir = $WorkDir; stdin = $Prompt }
Write-Output (Add-PromptJob $Name 'claude-code' $action $cond $limit (Get-Bound $PSBoundParameters 'TimeLimitMinutes') $AllowWeb)
