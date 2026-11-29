$runtime = Join-Path $env:LOCALAPPDATA 'MonochromeWin11\LeftTaskbarWidget'
$exe = Join-Path $runtime 'MonochromeLeftTaskbarWidget.exe'
$refreshScript = Join-Path $runtime 'Refresh-Weather.ps1'
$manifest = Join-Path $runtime 'rice-widget-install.json'
$packageId = 'monochrome-windows-rice-widget'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$runName = 'MonochromeLeftTaskbarWidget'
$runCommand = '"{0}"' -f $exe
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$taskName = 'Monochrome Rice Weather {0}' -f $identity.User.Value
$powershell = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
$weatherArguments = '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File "{0}"' -f $refreshScript

function Test-OwnedTask($task) {
    $null -ne $task -and @($task.Actions).Count -eq 1 -and
        $task.Actions[0].Execute -ieq $powershell -and $task.Actions[0].Arguments -ceq $weatherArguments
}
