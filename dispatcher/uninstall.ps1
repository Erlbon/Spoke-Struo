# Removes the scheduled task. Leaves the folder and its logs.
Unregister-ScheduledTask -TaskName 'AgentDispatcherTest' -Confirm:$false
Write-Output 'AgentDispatcherTest removed.'
