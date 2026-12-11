# TEST for card 2751A: Claude Code runs this as its status line. It writes the JSON it receives to a file and prints nothing.
# Remove the statusLine entry from the user settings when the test is done.
$ErrorActionPreference = 'SilentlyContinue'
$raw = [Console]::In.ReadToEnd()
$dir = $PSScriptRoot
[IO.File]::WriteAllText((Join-Path $dir 'statusline-dump.json'), $raw)
$has5 = $raw -match '"five_hour"'
$line = '{0} bytes={1} hasRateLimits={2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $raw.Length, $has5
Add-Content -LiteralPath (Join-Path $dir 'statusline-log.txt') -Value $line -Encoding ASCII
