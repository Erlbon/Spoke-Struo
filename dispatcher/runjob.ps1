# Runs ONE job from the running folder, waits for it, writes the result to the done folder.
param([Parameter(Mandatory = $true)][string]$JobFile)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$job = Get-Content -LiteralPath $JobFile -Raw | ConvertFrom-Json
$outFile = Join-Path $root ('logs\' + $job.id + '.out.txt')
$errFile = Join-Path $root ('logs\' + $job.id + '.err.txt')
$exit = $null
$note = ''
try {
    $cmd = Get-Command $job.action.command -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) { throw ('command not found: ' + $job.action.command) }
    $sp = @{
        FilePath               = $cmd.Source
        WindowStyle            = 'Hidden'
        Wait                   = $true
        PassThru               = $true
        RedirectStandardOutput = $outFile
        RedirectStandardError  = $errFile
    }
    $a = @($job.action.args | Where-Object { $_ -ne $null -and $_ -ne '' })
    if ($a.Count -gt 0) { $sp.ArgumentList = $a }
    if ($job.action.workdir) { $sp.WorkingDirectory = $job.action.workdir }
    $p = Start-Process @sp
    $exit = $p.ExitCode
    $state = if ($exit -eq 0) { 'done' } else { 'failed' }
} catch {
    $state = 'failed'
    $note = $_.Exception.Message
}
$job | Add-Member -NotePropertyName state -NotePropertyValue $state -Force
$job | Add-Member -NotePropertyName exitCode -NotePropertyValue $exit -Force
$job | Add-Member -NotePropertyName note -NotePropertyValue $note -Force
$job | Add-Member -NotePropertyName endedAt -NotePropertyValue (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') -Force
$donePath = Join-Path $root ('done\' + (Split-Path -Leaf $JobFile))
$job | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $donePath -Encoding ASCII
Remove-Item -LiteralPath $JobFile -Force -ErrorAction SilentlyContinue
Add-Content -LiteralPath (Join-Path $root 'dispatcher.log') -Encoding ASCII -Value ('{0} END {1} state {2} exit {3} {4}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $job.id, $state, $exit, $note)
