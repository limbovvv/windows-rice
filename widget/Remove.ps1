#Requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'WidgetPaths.ps1')

if (!(Test-Path -LiteralPath $manifest -PathType Leaf)) {
    Write-Host 'This widget package is not installed.'
    return
}
$installation = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
if ($installation.Package -cne $packageId) {
    throw "Unrecognized package manifest: $manifest"
}

if ($installation.OwnsWeatherTask) {
    $task = Get-ScheduledTask -TaskPath '\' -TaskName $taskName -ErrorAction SilentlyContinue
    if ($task) {
        if (!(Test-OwnedTask $task)) { throw "The scheduled task has been changed since installation: $taskName" }
        if ($task.State -eq 'Running') { Stop-ScheduledTask -InputObject $task }
        Unregister-ScheduledTask -TaskPath '\' -TaskName $taskName -Confirm:$false
    }
    [IO.File]::Delete($refreshScript)
}

$run = Get-Item -LiteralPath $runKey -ErrorAction SilentlyContinue
if ($run -and $run.GetValue($runName) -ceq $runCommand) {
    Remove-ItemProperty -LiteralPath $runKey -Name $runName
}

$running = @(Get-Process -Name 'MonochromeLeftTaskbarWidget' -ErrorAction SilentlyContinue | Where-Object Path -EQ $exe)
foreach ($process in $running) {
    Stop-Process -InputObject $process
    if (!$process.WaitForExit(4000)) { throw 'The widget process did not stop.' }
}

foreach ($file in @($exe, (Join-Path $runtime 'status.json'), (Join-Path $runtime 'status.json.tmp'), $manifest)) {
    [IO.File]::Delete($file)
}
