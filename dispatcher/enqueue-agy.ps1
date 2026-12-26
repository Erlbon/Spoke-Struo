# Puts one Antigravity CLI (agy) prompt job in the queue (cards 3004A-3007A). Like enqueue-claude.ps1 it waits for Allow
# before it starts: a real prompt costs quota. Example:
#   enqueue-agy.ps1 -Name review -Prompt 'Read the README and list three problems.' -WorkDir <a project folder> -Mode plan
#   allow-job.ps1 -Id <the id this prints>
# -Mode accept-edits|auto|plan is passed to agy as --mode; -ApproveEverything passes --dangerously-skip-permissions instead (agy then
# approves every tool call, commands outside its sandbox too). Without either, agy uses its own setting.
# Conditions (use at most one): -After <time>, -FileExists <path>, -ProcessExited <pid>. None = due at the next tick.
# Quota limits (any of them, none = no limit): -MaxFiveHourPercent 80, -MaxWeekPercent 90, or -WaitForFiveHourReset (not with
# -MaxFiveHourPercent). -QuotaGroup says which of agy's quotas they read: Gemini (default) or Claude (the Claude and GPT models;
# pick it when -Model names a claude-* model). Without -Model, agy uses its own default model: assumed to be a Gemini model.
# Time limit: -TimeLimitMinutes 90 stops the job after 90 minutes; 0 = never. Without it a prompt is stopped after 120.
# -AllowWeb lets the job read public web pages with Struo's own web tool (web.ps1).
# The job file is UTF-8, so the prompt may hold any letters.
param(
    [Parameter(Mandatory = $true)][string]$Name,
    [Parameter(Mandatory = $true)][string]$Prompt,
    [string]$WorkDir,
    [string]$Model,
    [ValidateSet('accept-edits', 'auto', 'plan')][string]$Mode,
    [switch]$ApproveEverything,
    [datetime]$After,
    [string]$FileExists,
    [int]$ProcessExited,
    [ValidateRange(0, 100)][int]$MaxFiveHourPercent,
    [ValidateRange(0, 100)][int]$MaxWeekPercent,
    [switch]$WaitForFiveHourReset,
    [ValidateSet('Gemini', 'Claude')][string]$QuotaGroup = 'Gemini',
    [ValidateRange(0, 100000)][int]$TimeLimitMinutes,
    [switch]$AllowWeb
)
$ErrorActionPreference = 'Stop'
if ($WaitForFiveHourReset -and $PSBoundParameters.ContainsKey('MaxFiveHourPercent')) { throw '-WaitForFiveHourReset and -MaxFiveHourPercent cannot be used together' }
. (Join-Path $PSScriptRoot 'common.ps1')
. (Join-Path $PSScriptRoot 'adapters\claude-code.ps1')
. (Join-Path $PSScriptRoot 'adapters\agy.ps1')
$cond = New-JobCondition (Get-Bound $PSBoundParameters 'After') $FileExists (Get-Bound $PSBoundParameters 'ProcessExited')

$cmdArgs = @{}
foreach ($k in 'Model', 'Mode', 'ApproveEverything') {
    if ($PSBoundParameters.ContainsKey($k)) { $cmdArgs[$k] = $PSBoundParameters[$k] }
}
$c = Get-AgyCommand @cmdArgs

$source = 'agy-' + $QuotaGroup.ToLowerInvariant()
$limit = New-QuotaLimit $source (Get-Bound $PSBoundParameters 'MaxFiveHourPercent') (Get-Bound $PSBoundParameters 'MaxWeekPercent') $WaitForFiveHourReset
$action = [ordered]@{ command = $c.command; args = @($c.args); workdir = $WorkDir; stdin = $Prompt }
Write-Output (Add-PromptJob $Name 'agy' $action $cond $limit (Get-Bound $PSBoundParameters 'TimeLimitMinutes') $AllowWeb)
