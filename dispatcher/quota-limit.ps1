# A job's quota limit (card 2752B): "do not start while the 5-hour limit is above 80%", or "wait for the reset".
# Used by dispatcher.ps1; pure, so the tests can call it with a made-up quota. ASCII only.
#
# A job that carries a limit has, in its file:
#   "quotaLimit": { "source": "claude-code-cli", "fiveHourMaxPercent": 80, "weekMaxPercent": 90, "waitForFiveHourReset": false }
# (each key optional; waitForFiveHourReset replaces fiveHourMaxPercent). A job without quotaLimit starts as before.
#
# Never a guessed number (the same rule as the Code room's quota strip): a limited job starts only on a fresh reading.
#   no file, an unreadable file, a reading older than 1 hour, or a window that has reset since the file was written
#   = the quota is unknown = the job is held, with the reason in its file ("quotaHold"), so the Jobs list can say why.
# Only a terminal Claude Code session feeds the quota file (see ADAPTER-CLAUDE-CODE.md), so a limited job waits until one has.

$script:QuotaStaleSeconds = 3600

function Test-QuotaLimit {
    # Returns an object: ok ($true = the job may start), hold (null, or reason/window/used/max/resetsAt/ageSeconds), and
    # resetAt (the time a "wait for the reset" job was told to start at, to be kept in the job's file; null otherwise).
    #   -Limit    the job's quotaLimit object
    #   -Quota    what Get-ClaudeQuota returns
    #   -ResetAt  the quotaResetAt already kept in the job's file, or $null
    param(
        [Parameter(Mandatory = $true)]$Limit,
        [Parameter(Mandatory = $true)]$Quota,
        $ResetAt = $null,
        [datetimeoffset]$Now = [datetimeoffset]::Now
    )
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $res = [ordered]@{ ok = $false; hold = $null; resetAt = $ResetAt }
    function Hold($reason, $window, $used, $max, $resetsAt, $age) {
        return [ordered]@{ reason = $reason; window = $window; used = $used; max = $max; resetsAt = $resetsAt; ageSeconds = $age }
    }

    $wait = ($Limit.PSObject.Properties['waitForFiveHourReset'] -and $Limit.waitForFiveHourReset -eq $true)

    # A "wait for the reset" job that has its time: nothing else is read, it starts when the time comes.
    if ($wait -and $ResetAt) {
        $at = [datetimeoffset]::Parse([string]$ResetAt, $inv)
        if ($Now -ge $at) { $res.ok = $true; return [pscustomobject]$res }
        $res.hold = Hold 'reset' 'fiveHour' $null $null $at.ToString('yyyy-MM-ddTHH:mm:sszzz', $inv) $null
        return [pscustomobject]$res
    }

    if ($Quota.state -ne 'ok') { $res.hold = Hold 'unknown' $null $null $null $null $null; return [pscustomobject]$res }
    if ($Quota.ageSeconds -gt $script:QuotaStaleSeconds) { $res.hold = Hold 'stale' $null $null $null $null $Quota.ageSeconds; return [pscustomobject]$res }

    if ($wait) {
        $w = $Quota.fiveHour
        if ($null -eq $w -or $w.resetPassed -or -not $w.resetsAt) { $res.hold = Hold 'unknown' 'fiveHour' $null $null $null $null; return [pscustomobject]$res }
        $res.resetAt = $w.resetsAt
        $res.hold = Hold 'reset' 'fiveHour' $null $null $w.resetsAt $null
        return [pscustomobject]$res
    }

    foreach ($pair in @(@('fiveHour', 'fiveHourMaxPercent'), @('sevenDay', 'weekMaxPercent'))) {
        $prop = $pair[1]
        if (-not $Limit.PSObject.Properties[$prop] -or $null -eq $Limit.$prop) { continue }
        $window = $pair[0]
        $max = [double]$Limit.$prop
        $w = $Quota.$window
        $name = if ($window -eq 'fiveHour') { 'fiveHour' } else { 'week' }
        if ($null -eq $w -or $null -eq $w.usedPercent) { $res.hold = Hold 'unknown' $name $null $max $null $null; return [pscustomobject]$res }
        if ([double]$w.usedPercent -gt $max) { $res.hold = Hold 'over' $name ([double]$w.usedPercent) $max $w.resetsAt $null; return [pscustomobject]$res }
    }
    $res.ok = $true
    return [pscustomobject]$res
}

function Get-QuotaHeartbeatLine {
    # The heartbeat's quota line: the numbers and their age, or why there are none.
    param($Quota)
    if ($Quota.state -ne 'ok') { return ('quota: unknown (' + $Quota.note + ')') }
    $parts = @()
    if ($Quota.fiveHour) { $parts += ('5h ' + $(if ($null -ne $Quota.fiveHour.usedPercent) { [string][math]::Round([double]$Quota.fiveHour.usedPercent) + '%' } else { '-' })) }
    if ($Quota.sevenDay) { $parts += ('week ' + $(if ($null -ne $Quota.sevenDay.usedPercent) { [string][math]::Round([double]$Quota.sevenDay.usedPercent) + '%' } else { '-' })) }
    $mins = [int][math]::Floor($Quota.ageSeconds / 60)
    return ('quota: ' + ($parts -join ', ') + ' (read ' + $mins + ' min ago)')
}
