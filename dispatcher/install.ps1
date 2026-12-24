# Registers the per-user scheduled task "Spoke-Struo dispatcher": runs dispatcher.ps1 every minute while you are logged on.
# The task runs in PowerShell 7; this script itself also works in Windows PowerShell 5.1, which Roda starts it with.
# No admin needed. Hidden through conhost --headless, so no window flashes every minute.
# The earlier task name, AgentDispatcherTest, is removed first if it is there. Remove the task with uninstall.ps1.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$pwsh = Find-Pwsh
if (-not $pwsh) { [Console]::Error.WriteLine($script:PowerShellMissing); exit 1 }   # one plain line: Roda shows the first one
$taskName = 'Spoke-Struo dispatcher'
$script = Join-Path $PSScriptRoot 'dispatcher.ps1'
$arg = '--headless "{0}" -NoProfile -ExecutionPolicy Bypass -File "{1}"' -f $pwsh, $script
$action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\conhost.exe" -Argument $arg
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 1) -RepetitionDuration (New-TimeSpan -Days 3650)
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
$me = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$principal = New-ScheduledTaskPrincipal -UserId $me -LogonType Interactive -RunLevel Limited
if (Get-ScheduledTask -TaskName 'AgentDispatcherTest' -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName 'AgentDispatcherTest' -Confirm:$false }
Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Description 'Agent-neutral job dispatcher for the Roda Code room (Spoke-Struo). Remove with uninstall.ps1.' -Force | Out-Null
Get-ScheduledTask -TaskName $taskName | Select-Object TaskName, State
