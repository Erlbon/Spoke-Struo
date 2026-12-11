# Allows one queued job that is waiting for Allow (card 2754B): sets allowedAt, and the next tick may start it.
# The Code room's Allow button will do the same. ASCII only.
param([Parameter(Mandatory = $true)][string]$Id)
$ErrorActionPreference = 'Stop'
$path = Join-Path (Join-Path $PSScriptRoot 'queue') ($Id + '.json')
if (-not (Test-Path -LiteralPath $path)) { throw ('no queued job ' + $Id) }
$job = [IO.File]::ReadAllText($path) | ConvertFrom-Json
if (-not $job.needsAllow) { Write-Output ($Id + ' does not need Allow'); return }
$job | Add-Member -NotePropertyName allowedAt -NotePropertyValue (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') -Force
[IO.File]::WriteAllText($path, ($job | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
Add-Content -LiteralPath (Join-Path $PSScriptRoot 'dispatcher.log') -Encoding ASCII -Value ('{0} ALLOW {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Id)
Write-Output ($Id + ' allowed')
