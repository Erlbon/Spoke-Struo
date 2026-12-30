# Allows one queued job that is waiting for Allow (card 2754B): sets allowedAt, and the next tick may start it.
# The Code room's Allow button does the same to the same file. ASCII only.
param([Parameter(Mandatory = $true)][string]$Id)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$root = Get-DispatcherDataRoot
$path = Join-Path (Join-Path $root 'queue') ($Id + '.json')
if (-not (Test-Path -LiteralPath $path)) { throw ('no queued job ' + $Id) }
$job = Read-Job $path
if (-not (Test-JobNeedsAllow $job)) { Write-Output ($Id + ' does not need Allow'); return }
if (-not (Update-Job $path @{ needsAllow = $true; allowedAt = (Get-Stamp) })) { throw ('no queued job ' + $Id) }
Add-LogLine $root ('ALLOW ' + $Id)
Write-Output ($Id + ' allowed')
if ($job.allowWeb -and '--dangerously-skip-permissions' -in $job.action.args) { Write-Output 'Take care: this job reads web pages and may do anything without asking. A web page can try to give it instructions.' }
