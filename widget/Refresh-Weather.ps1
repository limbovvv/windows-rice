#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$CachePath = (Join-Path $env:LOCALAPPDATA 'MonochromeWin11\Weather\weather-cache.json')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$location = '55.80,37.60'
$uri = 'https://api.open-meteo.com/v1/forecast?latitude=55.80&longitude=37.60&current=temperature_2m,weather_code,is_day&timeformat=unixtime&forecast_days=1'
$current = (Invoke-RestMethod -Uri $uri -TimeoutSec 12).current
if ($null -eq $current -or $null -eq $current.temperature_2m -or
    $null -eq $current.weather_code -or $null -eq $current.is_day -or $null -eq $current.time) {
    throw 'Open-Meteo returned an incomplete observation.'
}

$temperature = [double]$current.temperature_2m
$code = [int]$current.weather_code
$daylight = [int]$current.is_day
$observed = [long]$current.time
$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
if ([double]::IsNaN($temperature) -or $temperature -lt -100 -or $temperature -gt 70 -or
    $code -notin 0..99 -or $daylight -notin 0, 1 -or $observed -lt ($now - 7200) -or $observed -gt ($now + 900)) {
    throw 'Open-Meteo returned an invalid or stale observation.'
}

$destination = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($CachePath)
if ([IO.File]::Exists($destination)) {
    try {
        $previous = [IO.File]::ReadAllText($destination) | ConvertFrom-Json
        if ($previous.locationKey -eq $location -and [long]$previous.observed -gt $observed -and
            [long]$previous.observed -le ($now + 900)) {
            return
        }
    } catch {
        # A valid new observation can repair an unreadable or incomplete cache.
    }
}

$sample = [ordered]@{
    locationKey = $location
    temperature = $temperature
    code = $code
    daylight = $daylight -eq 1
    observed = $observed
}
[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination))
$tempPath = '{0}.{1}.tmp' -f $destination, [Guid]::NewGuid().ToString('N')
try {
    [IO.File]::WriteAllText($tempPath, ($sample | ConvertTo-Json -Compress), [Text.UTF8Encoding]::new($false))
    if ([IO.File]::Exists($destination)) {
        [IO.File]::Replace($tempPath, $destination, [NullString]::Value)
    } else {
        [IO.File]::Move($tempPath, $destination)
    }
} finally {
    [IO.File]::Delete($tempPath)
}
