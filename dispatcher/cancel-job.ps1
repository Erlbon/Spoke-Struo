# Cancels one job that is still in the queue (not started): it moves to the done folder with state "cancelled".
# The Code room's Cancel button does the same to the same files. A running job is not stopped by this. ASCII only.
param([Parameter(Mandatory = $true)][string]$Id)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$root = Get-DispatcherDataRoot
$path = Join-Path (Join-Path $root 'queue') ($Id + '.json')
if (-not (Test-Path -LiteralPath $path)) { throw ('no queued job ' + $Id + ' (a job that has started cannot be cancelled here)') }
$now = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
New-Item -ItemType Directory -Force -Path (Join-Path $root 'done') | Out-Null
# Moved first: if the dispatcher started this job in the meantime the move fails and the job is not left in both folders.
$donePath = Join-Path (Join-Path $root 'done') ($Id + '.json')
Move-Item -LiteralPath $path -Destination $donePath
$job = Read-Job $donePath
$job | Add-Member -NotePropertyName state -NotePropertyValue 'cancelled' -Force
$job | Add-Member -NotePropertyName note -NotePropertyValue 'cancelled before it started' -Force
$job | Add-Member -NotePropertyName endedAt -NotePropertyValue $now -Force
Write-Job $job $donePath
Add-Content -LiteralPath (Join-Path $root 'dispatcher.log') -Encoding ASCII -Value ('{0} CANCEL {1}' -f $now, $Id)
Write-Output ($Id + ' cancelled')
