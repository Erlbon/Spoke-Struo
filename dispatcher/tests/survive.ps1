# Test job 2: runs 150 s, longer than the 1-minute tick that started it. If the end line appears, a job outlives its tick.
$out = Join-Path $PSScriptRoot 'survive.txt'
('start ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) | Set-Content -LiteralPath $out -Encoding ASCII
Start-Sleep -Seconds 150
('end   ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' (survived the tick that started it)') | Add-Content -LiteralPath $out -Encoding ASCII
