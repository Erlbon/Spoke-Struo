# Removes the scheduled task (and the earlier AgentDispatcherTest, if it is still there). Leaves the folder and its logs.
$ErrorActionPreference = 'Stop'   # do not say "removed" when it was not
foreach ($name in 'Spoke-Struo dispatcher', 'AgentDispatcherTest') {
    if (Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $name -Confirm:$false
        Write-Output ($name + ' removed.')
    }
}
