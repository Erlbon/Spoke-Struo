# Test job 1: who started me, and am I inside a Job Object (the thing that ends a thread's children)?
$out = Join-Path $PSScriptRoot 'ancestry.txt'
$lines = New-Object System.Collections.Generic.List[string]
$lines.Add('time: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$lines.Add('user: ' + $env:USERNAME)
$cur = $PID
for ($i = 0; $i -lt 10 -and $cur; $i++) {
    $p = Get-CimInstance Win32_Process -Filter ('ProcessId=' + $cur) -ErrorAction SilentlyContinue
    if (-not $p) { $lines.Add('  (pid ' + $cur + ' no longer exists)'); break }
    $lines.Add(('  pid {0} {1}' -f $p.ProcessId, $p.Name))
    $cur = $p.ParentProcessId
}
Add-Type -MemberDefinition '[DllImport("kernel32.dll")] public static extern bool IsProcessInJob(IntPtr p, IntPtr job, out bool result);' -Name J -Namespace Disp
$r = $false
[void][Disp.J]::IsProcessInJob((Get-Process -Id $PID).Handle, [IntPtr]::Zero, [ref]$r)
$lines.Add('in a Job Object: ' + $r)
$app = @(Get-Process -Name claude -ErrorAction SilentlyContinue).Count
$lines.Add('claude.exe processes running right now: ' + $app)
$lines | Set-Content -LiteralPath $out -Encoding ASCII
