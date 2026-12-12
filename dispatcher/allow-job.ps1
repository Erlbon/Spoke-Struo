# Allows one queued job that is waiting for Allow (card 2754B): sets allowedAt, and the next tick may start it.
# The Code room's Allow button does the same to the same file. ASCII only.
param([Parameter(Mandatory = $true)][string]$Id)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$root = Get-DispatcherDataRoot
$path = Join-Path (Join-Path $root 'queue') ($Id + '.json')
if (-not (Test-Path -LiteralPath $path)) { throw ('no queued job ' + $Id) }
$job = Read-Job $path
if (-not $job.needsAllow) { Write-Output ($Id + ' does not need Allow'); return }
$job | Add-Member -NotePropertyName allowedAt -NotePropertyValue (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') -Force
Write-Job $job $path
Add-Content -LiteralPath (Join-Path $root 'dispatcher.log') -Encoding ASCII -Value ('{0} ALLOW {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Id)
Write-Output ($Id + ' allowed')
