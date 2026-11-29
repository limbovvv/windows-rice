#Requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'WidgetPaths.ps1')

if (Test-Path -LiteralPath $manifest) {
    throw 'This package is already installed. Run widget\Remove.ps1 before installing a newer version.'
}
$run = Get-Item -LiteralPath $runKey -ErrorAction SilentlyContinue
if ((Test-Path -LiteralPath $exe) -or ($run -and $null -ne $run.GetValue($runName))) {
    throw 'A previous widget is installed. Keep it or remove its executable and startup entry before installing this package.'
}
if (Get-ScheduledTask -TaskPath '\' -TaskName $taskName -ErrorAction SilentlyContinue) {
    throw "An existing scheduled task uses the package name: $taskName"
}
$legacy = Get-ScheduledTask -TaskPath '\' -TaskName 'Monochrome Wallpaper Weather' -ErrorAction SilentlyContinue
$reuseWeather = $legacy -and $legacy.State -ne 'Disabled' -and
    $legacy.Principal.UserId -in @($identity.Name, $identity.User.Value, $env:USERNAME)

$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path -LiteralPath $compiler -PathType Leaf)) {
    throw 'The .NET Framework x64 C# compiler is unavailable. Install .NET Framework 4.8 first.'
}
$stagedExe = Join-Path ([IO.Path]::GetTempPath()) ('rice-widget-{0}.exe' -f [Guid]::NewGuid().ToString('N'))
$source = Join-Path $PSScriptRoot 'Widget.cs'
$options = @(
    '/nologo', '/optimize+', '/target:winexe', '/platform:x64', "/out:$stagedExe",
    '/reference:System.Drawing.dll', '/reference:System.Windows.Forms.dll',
    '/reference:System.Web.Extensions.dll', $source
)

try {
    & $compiler @options
    if ($LASTEXITCODE -ne 0) { throw "Widget compilation failed with exit code $LASTEXITCODE." }

    [void][IO.Directory]::CreateDirectory($runtime)
    if (Test-Path -LiteralPath $refreshScript) {
        throw "A refresh script already exists at $refreshScript"
    }
    $installation = [ordered]@{ Package = $packageId; OwnsWeatherTask = !$reuseWeather }
    $claim = [IO.File]::Open($manifest, [IO.FileMode]::CreateNew)
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($installation | ConvertTo-Json -Compress))
        $claim.Write($bytes, 0, $bytes.Length)
    } finally {
        $claim.Dispose()
    }

    try {
        [IO.File]::Copy($stagedExe, $exe, $false)
        $process = Start-Process -FilePath $exe -WindowStyle Hidden -PassThru
        $statusFile = Join-Path $runtime 'status.json'
        $deadline = (Get-Date).AddSeconds(8)
        do {
            Start-Sleep -Milliseconds 200
            $status = Get-Content -LiteralPath $statusFile -Raw -ErrorAction SilentlyContinue | ConvertFrom-Json
        } until ($status.Pid -eq $process.Id -or $process.HasExited -or (Get-Date) -ge $deadline)
        if ($process.HasExited -or $status.Pid -ne $process.Id) {
            throw 'The widget did not report successful startup.'
        }

        if (!(Test-Path -LiteralPath $runKey)) { New-Item -Path $runKey | Out-Null }
        New-ItemProperty -LiteralPath $runKey -Name $runName -PropertyType String -Value $runCommand | Out-Null

        if ($reuseWeather) {
            Write-Host 'The widget will read the existing weather cache maintained by Monochrome Wallpaper Weather.'
        } else {
            [IO.File]::Copy((Join-Path $PSScriptRoot 'Refresh-Weather.ps1'), $refreshScript, $false)
            $action = New-ScheduledTaskAction -Execute $powershell -Argument $weatherArguments
            $repeat = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(30) -RepetitionInterval ([TimeSpan]::FromMinutes(30))
            $repeat.Repetition.StopAtDurationEnd = $false
            $logon = New-ScheduledTaskTrigger -AtLogOn -User $identity.User.Value
            $principal = New-ScheduledTaskPrincipal -UserId $identity.User.Value -LogonType Interactive -RunLevel Limited
            $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::FromMinutes(2)) -MultipleInstances IgnoreNew
            $schedule = @{
                TaskPath = '\'
                TaskName = $taskName
                Action = $action
                Trigger = @($logon, $repeat)
                Settings = $settings
                Principal = $principal
                Description = 'Refresh the Moscow weather cache for the Monochrome Rice widget.'
            }
            Register-ScheduledTask @schedule | Out-Null
            Start-ScheduledTask -TaskPath '\' -TaskName $taskName
            Write-Host "Moscow weather refresh scheduled every 30 minutes ($taskName)."
        }
    } catch {
        & (Join-Path $PSScriptRoot 'Remove.ps1')
        throw
    }
} finally {
    [IO.File]::Delete($stagedExe)
}
