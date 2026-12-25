# Antigravity CLI (agy) adapter for the dispatcher (cards 3004A-3007A). Dot-source this file; it only defines functions.
# Like adapters\claude-code.ps1 it gives the dispatcher: how to start the agent, where its answer is, where its quota comes from.
# Measured on agy 1.5.30, 13 Dec 2026 (every shape below was read from the real program, not only from the docs):
#   - `-p -` does NOT read the prompt from standard input. The prompt goes in as one NDJSON line on standard input with
#     --input-format stream-json --output-format stream-json; the last line printed is the "result" event.
#   - `agy usage --json` prints, per model group, buckets with window (weekly or 5h), remaining_fraction and reset_time.
# Needs claude-code.ps1 (Get-StruoHome, Write-ClaudeQuotaFile).

function Get-AgyPath {
    # The agy program. The installer puts it on the user's PATH, but a scheduled task started before the install has the old
    # PATH, so the install folder is tried when the name is not found. $null when agy is not installed.
    $cmd = Get-Command agy -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    $p = Join-Path $env:LOCALAPPDATA 'agy\bin\agy.exe'
    if (Test-Path -LiteralPath $p) { return $p }
    return $null
}

function Get-AgyCommand {
    # The command line for one prompt job. The prompt itself is not in the arguments (see ConvertTo-AgyInput).
    # -ApproveEverything adds --dangerously-skip-permissions, which wins over -Mode.
    param([string]$Model, [ValidateSet('accept-edits', 'auto', 'plan')][string]$Mode, [switch]$ApproveEverything)
    $a = New-Object System.Collections.Generic.List[string]
    $a.Add('--input-format'); $a.Add('stream-json')
    $a.Add('--output-format'); $a.Add('stream-json')
    if ($Model) { $a.Add('--model'); $a.Add($Model) }
    if ($ApproveEverything) { $a.Add('--dangerously-skip-permissions') }
    elseif ($Mode) { $a.Add('--mode'); $a.Add($Mode) }
    return @{ command = 'agy'; args = @($a) }
}

function ConvertTo-AgyInput {
    # The one line agy reads on standard input for a prompt. A closed input ends the session after the turn.
    param([Parameter(Mandatory = $true)][string]$Prompt)
    return ((@{ event = 'user'; message = @{ content = $Prompt } } | ConvertTo-Json -Compress -Depth 4) + "`n")
}

function Read-AgyResult {
    # Reads what agy printed with --output-format stream-json. Returns the same shape as Read-ClaudeCodeResult: ok, isError,
    # text, sessionId, costUsd, numTurns, durationMs, subtype, note. subtype is the run's status (SUCCESS, ERROR, ...), with
    # the error text after it when there is one. costUsd is always $null: agy reports tokens, not money.
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text)
    $r = [ordered]@{ ok = $false; isError = $null; text = $null; sessionId = $null; costUsd = $null; numTurns = $null; durationMs = $null; subtype = $null; note = '' }
    if ([string]::IsNullOrWhiteSpace($Text)) { $r.note = 'no output'; return [pscustomobject]$r }
    $res = $null
    foreach ($line in ($Text -split "`n")) {
        if ($line -notlike '{*"event":"result"*') { continue }
        try { $o = ConvertFrom-JsonText $line } catch { continue }
        if ($o.event -eq 'result' -and $o.result) { $res = $o.result }
    }
    if (-not $res) { $r.note = 'no result event in the output'; return [pscustomobject]$r }
    $r.ok = $true
    $r.isError = ($res.status -ne 'SUCCESS')
    $r.text = $res.response
    $r.sessionId = $res.conversation_id
    $r.numTurns = $res.num_turns
    if ($null -ne $res.duration_seconds) { $r.durationMs = [int]([double]$res.duration_seconds * 1000) }
    $r.subtype = [string]$res.status
    if ($res.PSObject.Properties['error'] -and $res.error) { $r.subtype += ': ' + ([string]$res.error).Split("`n")[0] }
    return [pscustomobject]$r
}

# ---------------------------------------------------------------- its quota

# One quota file per model group, in the same format as Claude's (usedPercent, resetsAt), so the quota limits and the Code
# room's strip read them the same way. A job's quotaLimit.source names the file: agy-gemini or agy-claude.
$script:AgyQuotaGroups = @(
    @{ source = 'agy-gemini'; prefix = 'Gemini'; label = 'Antigravity: Gemini models' },
    @{ source = 'agy-claude'; prefix = 'Claude'; label = 'Antigravity: Claude and GPT models' }
)

function ConvertFrom-AgyUsage {
    # The text `agy usage --json` printed -> a list of quota objects (schema 1), one per known group, or $null when the text
    # is not what agy prints. agy reports what is LEFT (remaining_fraction); the quota files hold what is USED.
    param([Parameter(Mandatory = $true)][string]$Json, [datetimeoffset]$Now = [datetimeoffset]::Now)
    try { $j = ConvertFrom-JsonText $Json } catch { return $null }
    if ($null -eq $j -or $null -eq $j.command -or $null -eq $j.command.data -or $null -eq $j.command.data.groups) { return $null }
    $fmt = 'yyyy-MM-ddTHH:mm:sszzz'
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $out = @()
    foreach ($spec in $script:AgyQuotaGroups) {
        $g = @($j.command.data.groups | Where-Object { $_.name -like ($spec.prefix + '*') }) | Select-Object -First 1
        if (-not $g) { continue }
        $win = {
            param($name)
            $b = @($g.buckets | Where-Object { $_.window -eq $name }) | Select-Object -First 1
            if (-not $b -or $null -eq $b.remaining_fraction) { return $null }
            $at = $null
            if ($b.PSObject.Properties['reset_time'] -and $b.reset_time) {
                try { $at = [datetimeoffset]::Parse([string]$b.reset_time, $inv).ToLocalTime().ToString($fmt, $inv) } catch { $at = $null }   # an unreadable time counts as none
            }
            return [ordered]@{ usedPercent = [math]::Round(100 * (1 - [double]$b.remaining_fraction), 1); resetsAt = $at }
        }
        $five = & $win '5h'
        $week = & $win 'weekly'
        if ($null -eq $five -and $null -eq $week) { continue }
        $out += , ([ordered]@{ schema = 1; source = $spec.source; label = $spec.label; plan = $null; writtenAt = $Now.ToString($fmt, $inv); fiveHour = $five; sevenDay = $week })
    }
    if ($out.Count -eq 0) { return $null }
    return $out
}

function Update-AgyQuota {
    # Runs `agy usage --json` (it asks the service and spends no quota of its own) and writes the quota files. Returns $true when
    # the files are fresh afterwards, $false when they could not be read, and $null when it did not ask: at most one try in
    # -MaxAgeSeconds, also when the last one failed (an agy that does not answer would else hold up every tick).
    param([int]$MaxAgeSeconds = 300, [int]$TimeoutSeconds = 25)
    $first = Get-QuotaFilePath $script:AgyQuotaGroups[0].source
    if ((Test-Path -LiteralPath $first) -and ((Get-Date) - (Get-Item -LiteralPath $first).LastWriteTime).TotalSeconds -lt $MaxAgeSeconds) { return $true }
    $tried = Join-Path (Get-DispatcherDataRoot) 'agy-usage.last'
    if ((Test-Path -LiteralPath $tried) -and ((Get-Date) - (Get-Item -LiteralPath $tried).LastWriteTime).TotalSeconds -lt $MaxAgeSeconds) { return $null }
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('agy-usage-' + [guid]::NewGuid().ToString('N') + '.txt')
    try {
        [IO.File]::WriteAllText($tried, '')
        $agy = Get-AgyPath
        if (-not $agy) { return $false }
        $p = Start-Process -FilePath $agy -ArgumentList 'usage --json' -WindowStyle Hidden -PassThru -RedirectStandardOutput $tmp
        $null = $p.Handle
        if (-not $p.WaitForExit($TimeoutSeconds * 1000)) { & taskkill.exe /PID $p.Id /T /F | Out-Null; return $false }
        if (-not (Test-Path -LiteralPath $tmp)) { return $false }
        $q = ConvertFrom-AgyUsage -Json ([IO.File]::ReadAllText($tmp, [Text.Encoding]::UTF8))
        if (-not $q) { return $false }
        foreach ($one in $q) { Write-ClaudeQuotaFile -Quota $one -Path (Get-QuotaFilePath $one.source) }
        return $true
    } catch {
        return $false   # the jobs of other tools go on
    } finally {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
}

function Test-AgyJobPending {
    # $true when a job of agent agy waits in the queue or runs. The quota is asked for only then: a PC that never runs agy
    # never starts it.
    param([Parameter(Mandatory = $true)][string]$Root)
    foreach ($d in 'queue', 'running') {
        foreach ($f in Get-ChildItem -LiteralPath (Join-Path $Root $d) -Filter '*.json' -ErrorAction SilentlyContinue) {
            try { if ((Read-Job $f.FullName).agent -eq 'agy') { return $true } } catch { }   # a file still being written
        }
    }
    return $false
}
