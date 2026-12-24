# Claude Code runs this as its status line (card 2751A, answer A; card 2753A). It reads the JSON Claude Code sends on
# standard input and, when that holds the plan limits, writes them to the quota file the Code room's strip reads.
# It prints nothing and never fails: a status line that breaks would show an error in every terminal session.
# Claude Code runs the status line only in an interactive terminal session, so the file is as fresh as the last one.
# Works in PowerShell 7 and in Windows PowerShell 5.1 (see common.ps1).
$ErrorActionPreference = 'SilentlyContinue'
try {
    . (Join-Path $PSScriptRoot 'claude-code.ps1')
    $raw = [Console]::In.ReadToEnd()
    if (-not (ConvertFrom-ClaudeStatusLine -Json $raw)) { exit 0 }   # no limits in it (an API key, say): do not look for a plan
    $path = Get-ClaudeQuotaPath

    # The plan (Max, Pro, Team...) is looked up at most once a day, and kept in the file between times.
    $plan = $null
    $planCheckedAt = $null
    if (Test-Path -LiteralPath $path) {
        $old = $null
        try { $old = ConvertFrom-JsonText ([IO.File]::ReadAllText($path)) } catch { }   # a damaged file is written anew
        if ($old) {
            $plan = $old.plan
            $planCheckedAt = $old.planCheckedAt
        }
    }
    $stale = $true
    if ($planCheckedAt) {
        try {
            $age = [datetimeoffset]::Now - [datetimeoffset]::Parse([string]$planCheckedAt, [Globalization.CultureInfo]::InvariantCulture)
            if ($age.TotalHours -lt 24) { $stale = $false }
        } catch { }
    }
    if ($stale) {
        $found = Get-ClaudePlan
        if ($found) { $plan = $found }
        $planCheckedAt = [datetimeoffset]::Now.ToString('yyyy-MM-ddTHH:mm:sszzz', [Globalization.CultureInfo]::InvariantCulture)
    }

    $q = ConvertFrom-ClaudeStatusLine -Json $raw -Plan $plan
    if ($q) {
        $q['planCheckedAt'] = $planCheckedAt
        Write-ClaudeQuotaFile -Quota $q -Path $path
    }
} catch { }
exit 0
