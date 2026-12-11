# Test job 3 (due at a clock time): records whether the Claude desktop app is running when the job fires.
# If you close the app before this time and the file says 0, the dispatcher worked with the app closed.
$out = Join-Path $PSScriptRoot 'closed-app-proof.txt'
$n = @(Get-Process -Name claude -ErrorAction SilentlyContinue).Count
@(
    ('fired ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')),
    ('claude.exe processes running at that moment: ' + $n)
) | Set-Content -LiteralPath $out -Encoding ASCII
