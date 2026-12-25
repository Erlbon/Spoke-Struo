# Claude Code adapter for the dispatcher (card 2753A). Dot-source this file; it only defines functions.
# What an adapter gives the dispatcher, for one agent:
#   1. how to start it without a window and without a person (Get-ClaudeCodeCommand),
#   2. where its answer is and what it says (Read-ClaudeCodeResult),
#   3. where its quota comes from (the status-line feed: ConvertFrom-ClaudeStatusLine, Get-ClaudeQuota).
# Needs PowerShell 7, but for the status line's functions, which also run in Windows PowerShell 5.1 (see common.ps1).
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'common.ps1')

function Get-StruoHome {
    # Spoke-Struo's own data folder, in the normal user profile (not under AppData: a program the Claude app starts
    # writes to a private copy of AppData). STRUO_HOME overrides it.
    if ($env:STRUO_HOME) { return $env:STRUO_HOME }
    return (Join-Path $env:USERPROFILE '.spoke-struo')
}

function Get-QuotaFilePath([string]$Source) {
    return (Join-Path (Join-Path (Get-StruoHome) 'quota') ($Source + '.json'))
}

function Get-ClaudeQuotaPath {
    return (Get-QuotaFilePath 'claude-code-cli')
}

# ---------------------------------------------------------------- 1. starting it

function Get-ClaudeCodeCommand {
    # The command line for one prompt job. The prompt itself is NOT in the arguments: claude -p reads it from standard
    # input (a job's action.stdin), so it is never cut by the command line's length limit or its quoting rules.
    param(
        [string]$Model,
        [int]$MaxTurns,
        [string]$PermissionMode,
        [string[]]$AllowedTools,
        [double]$MaxBudgetUsd
    )
    $a = New-Object System.Collections.Generic.List[string]
    $a.Add('-p')
    $a.Add('--output-format'); $a.Add('json')
    if ($Model) { $a.Add('--model'); $a.Add($Model) }
    if ($MaxTurns -gt 0) { $a.Add('--max-turns'); $a.Add([string]$MaxTurns) }
    if ($PermissionMode) { $a.Add('--permission-mode'); $a.Add($PermissionMode) }
    if ($AllowedTools -and $AllowedTools.Count -gt 0) { $a.Add('--allowedTools'); $a.Add(($AllowedTools -join ',')) }
    if ($MaxBudgetUsd -gt 0) { $a.Add('--max-budget-usd'); $a.Add([string]$MaxBudgetUsd.ToString([Globalization.CultureInfo]::InvariantCulture)) }
    return @{ command = 'claude'; args = @($a) }
}

# ---------------------------------------------------------------- 2. its answer

function Read-ClaudeCodeResult {
    # Reads what claude -p --output-format json printed. Returns an object with ok, isError, text, sessionId, costUsd,
    # numTurns, durationMs, subtype, or ok = $false with a note when the output is not what was expected.
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text)
    $r = [ordered]@{ ok = $false; isError = $null; text = $null; sessionId = $null; costUsd = $null; numTurns = $null; durationMs = $null; subtype = $null; note = '' }
    if ([string]::IsNullOrWhiteSpace($Text)) { $r.note = 'no output'; return [pscustomobject]$r }
    try { $j = ConvertFrom-JsonText $Text } catch { $r.note = 'output is not JSON'; return [pscustomobject]$r }
    $obj = $j
    if ($j -is [System.Array]) {
        # A verbose run prints a list of events; the last one of type "result" holds the answer.
        $obj = @($j | Where-Object { $_.type -eq 'result' }) | Select-Object -Last 1
        if (-not $obj) { $r.note = 'no result event in the output'; return [pscustomobject]$r }
    }
    if ($null -eq $obj.PSObject.Properties['result'] -and $null -eq $obj.PSObject.Properties['is_error']) {
        $r.note = 'JSON has no result field'; return [pscustomobject]$r
    }
    $r.ok = $true
    $r.isError = [bool]$obj.is_error
    $r.text = $obj.result
    $r.sessionId = $obj.session_id
    $r.costUsd = $obj.total_cost_usd
    $r.numTurns = $obj.num_turns
    $r.durationMs = $obj.duration_ms
    $r.subtype = $obj.subtype
    return [pscustomobject]$r
}

# ---------------------------------------------------------------- 3. its quota

function ConvertFrom-ClaudeStatusLine {
    # The JSON Claude Code gives a status-line script on standard input holds rate_limits.five_hour and
    # rate_limits.seven_day, each with used_percentage and resets_at (Unix seconds). Measured 12 Dec 2026: only an
    # interactive terminal session runs the status line; there is no per-model weekly figure. Returns the quota
    # object the strip reads (schema 1), or $null when the JSON carries no rate_limits.
    param(
        [Parameter(Mandatory = $true)][string]$Json,
        [string]$Plan,
        [datetimeoffset]$Now = [datetimeoffset]::Now
    )
    try { $in = ConvertFrom-JsonText $Json } catch { return $null }
    if ($null -eq $in -or $null -eq $in.PSObject.Properties['rate_limits'] -or $null -eq $in.rate_limits) { return $null }
    $fmt = 'yyyy-MM-ddTHH:mm:sszzz'
    $win = {
        param($w)
        if ($null -eq $w -or $null -eq $w.PSObject.Properties['used_percentage'] -or $null -eq $w.used_percentage) { return $null }   # an empty figure is unknown, not 0
        $at = $null
        if ($null -ne $w.PSObject.Properties['resets_at'] -and $null -ne $w.resets_at) {
            $at = [datetimeoffset]::FromUnixTimeSeconds([long]$w.resets_at).ToLocalTime().ToString($fmt, [Globalization.CultureInfo]::InvariantCulture)
        }
        return [ordered]@{ usedPercent = [double]$w.used_percentage; resetsAt = $at }
    }
    $five = & $win $in.rate_limits.five_hour
    $seven = & $win $in.rate_limits.seven_day
    if ($null -eq $five -and $null -eq $seven) { return $null }
    $label = 'Claude Code CLI'
    if ($Plan) { $label = 'Claude Code CLI (' + $Plan + ')' }
    return [ordered]@{
        schema    = 1
        source    = 'claude-code-cli'
        label     = $label
        plan      = $Plan
        writtenAt = $Now.ToString($fmt, [Globalization.CultureInfo]::InvariantCulture)
        fiveHour  = $five
        sevenDay  = $seven
    }
}

function Get-ClaudePlan {
    # The plan of the account the claude command is signed in to ("Max", "Pro", "Team"...), from `claude auth status
    # --json`. Only the subscriptionType field is used: the e-mail address and the organisation are never read or kept.
    # Returns $null when claude is not found, does not answer within the timeout, or has no such field.
    param([int]$TimeoutSeconds = 8)
    try {
        $cmd = Get-Command claude -ErrorAction Stop | Select-Object -First 1
        if ($cmd.Source -notlike '*.exe') { return $null }
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $cmd.Source
        $psi.Arguments = 'auth status --json'
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $p = [System.Diagnostics.Process]::Start($psi)
        $outTask = $p.StandardOutput.ReadToEndAsync()
        if (-not $p.WaitForExit($TimeoutSeconds * 1000)) { try { $p.Kill() } catch { }; return $null }
        $j = ConvertFrom-JsonText $outTask.Result
        $t = [string]$j.subscriptionType
        if ([string]::IsNullOrWhiteSpace($t)) { return $null }
        return (Get-Culture).TextInfo.ToTitleCase($t.ToLowerInvariant())
    } catch { return $null }
}

function Write-ClaudeQuotaFile {
    # Writes the quota object as JSON, all at once (a temporary file, then a move), so a reader never sees half a file.
    param([Parameter(Mandatory = $true)]$Quota, [string]$Path = (Get-ClaudeQuotaPath))
    $dir = Split-Path -Parent $Path
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $tmp = $Path + '.tmp'
    [IO.File]::WriteAllText($tmp, ($Quota | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Get-ClaudeQuota {
    # What the Code room's quota strip shows. Never a guessed number:
    #   state 'unknown'  = there is no file (no status-line feed has run yet) or it cannot be read;
    #   state 'ok'       = the file's numbers, with ageSeconds saying how old they are;
    # and a window whose reset time has passed since the file was written has usedPercent $null and resetPassed $true:
    # its old number says nothing about the new window.
    param([string]$Path = (Get-ClaudeQuotaPath), [datetimeoffset]$Now = [datetimeoffset]::Now)
    $r = [ordered]@{ state = 'unknown'; source = 'claude-code-cli'; label = 'Claude Code CLI'; plan = $null; writtenAt = $null; ageSeconds = $null; fiveHour = $null; sevenDay = $null; note = '' }
    if (-not (Test-Path -LiteralPath $Path)) { $r.note = 'no quota file yet: it is written by a Claude Code terminal session'; return [pscustomobject]$r }
    try { $q = ConvertFrom-JsonText ([IO.File]::ReadAllText($Path)) } catch { $r.note = 'quota file cannot be read'; return [pscustomobject]$r }
    if ($null -eq $q -or $q.schema -ne 1) { $r.note = 'quota file has an unknown format'; return [pscustomobject]$r }
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $written = $null
    try { $written = [datetimeoffset]::Parse([string]$q.writtenAt, $inv) } catch { $r.note = 'quota file has no usable time'; return [pscustomobject]$r }
    $r.state = 'ok'
    if ($q.label) { $r.label = [string]$q.label }
    $r.plan = $q.plan
    $r.writtenAt = $written.ToString('yyyy-MM-ddTHH:mm:sszzz', $inv)
    $r.ageSeconds = [int][math]::Max(0, ($Now - $written).TotalSeconds)
    foreach ($name in 'fiveHour', 'sevenDay') {
        $w = $q.$name
        if ($null -eq $w) { continue }
        $reset = $null
        $passed = $false
        if ($w.resetsAt) {
            try { $reset = [datetimeoffset]::Parse([string]$w.resetsAt, $inv) } catch { $reset = $null }   # an unreadable time counts as none, so it cannot stop every job
            if ($reset -and $Now -ge $reset) { $passed = $true }
        }
        $r[$name] = [pscustomobject]@{
            usedPercent = $(if ($passed) { $null } else { $w.usedPercent })
            resetsAt    = $(if ($reset) { $reset.ToString('yyyy-MM-ddTHH:mm:sszzz', $inv) } else { $null })
            resetPassed = $passed
        }
    }
    return [pscustomobject]$r
}
