[CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Preview')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Apply')]
    [switch] $Apply,

    [Parameter(Mandatory, ParameterSetName = 'Restore')]
    [string] $RestoreFrom,

    [Parameter(ParameterSetName = 'Preview')]
    [Parameter(ParameterSetName = 'Apply')]
    [switch] $CleanContextMenu,

    [Parameter(ParameterSetName = 'Preview')]
    [Parameter(ParameterSetName = 'Apply')]
    [switch] $HideAmdMenu
)

$ErrorActionPreference = 'Stop'
$registry = [Microsoft.Win32.Registry]::CurrentUser
$theme = Join-Path $env:LOCALAPPDATA 'MonochromeWin11'
$icons = Join-Path $theme 'Icons\ShellSilver-v1'
$explorer = 'Software\Microsoft\Windows\CurrentVersion\Explorer'
$thisPc = '{20D04FE0-3AEA-1069-A2D8-08002B30309D}'
$bin = '{645FF040-5081-101B-9F08-00AA002F954E}'
$binKey = "$explorer\CLSID\$bin\DefaultIcon"
$amdMenu = '{6767B3BC-8FF7-11EC-B909-0242AC120002}'

function Read-Preference([string] $Path, [string] $Name) {
    $key = $registry.OpenSubKey($Path)
    try {
        $entry = [ordered]@{ Path = $Path; Name = $Name; Kind = $null; Value = $null }
        if ($null -ne $key -and $key.GetValueNames() -contains $Name) {
            $entry.Kind = $key.GetValueKind($Name).ToString()
            $entry.Value = $key.GetValue($Name, $null, 'DoNotExpandEnvironmentNames')
        }
        [pscustomobject] $entry
    } finally {
        if ($null -ne $key) { $key.Dispose() }
    }
}

function Write-Preference($Entry) {
    if ($Entry.Kind) {
        $key = $registry.CreateSubKey($Entry.Path)
        try {
            $key.SetValue($Entry.Name, $Entry.Value, $Entry.Kind)
        } finally {
            $key.Dispose()
        }
        return
    }
    $key = $registry.OpenSubKey($Entry.Path, $true)
    if ($null -ne $key) {
        try {
            $key.DeleteValue($Entry.Name, $false)
        } finally {
            $key.Dispose()
        }
    }
}

$iconTargets = [ordered]@{
    $thisPc = 'this-pc.ico'
    '{A8CDFF1C-4878-43BE-B5FD-F8091C1C60D0}' = 'documents.ico'
    '{374DE290-123F-4565-9164-39C4925E467B}' = 'downloads.ico'
    '{3ADD1653-EB32-4CB0-BBD7-DFA0ABB5ACCA}' = 'pictures.ico'
    '{1CF1260C-4DD0-4EBB-811F-33C572699FDE}' = 'music.ico'
    '{A0953C92-50DC-43BF-BE83-3742FED03C9C}' = 'videos.ico'
    '{B4BFCC3A-DB2C-424C-B029-7FE99A87C641}' = 'desktop.ico'
}

$binDefault = (Read-Preference $binKey '').Value
$binFull = (Read-Preference $binKey 'full').Value
$binState = if ($binDefault -and $binFull -and $binDefault -eq $binFull) { 'full' } else { 'empty' }
$settings = @(
    [ordered]@{ Path = 'Control Panel\Colors'; Name = 'Hilight'; Kind = 'String'; Value = '104 104 104' }
    [ordered]@{ Path = 'Control Panel\Colors'; Name = 'HotTrackingColor'; Kind = 'String'; Value = '118 118 118' }
    [ordered]@{ Path = 'Control Panel\Desktop'; Name = 'MenuShowDelay'; Kind = 'String'; Value = '140' }
    [ordered]@{ Path = "$explorer\Advanced"; Name = 'EnableSnapBar'; Kind = 'DWord'; Value = 0 }
    [ordered]@{ Path = "$explorer\HideDesktopIcons\NewStartPanel"; Name = $thisPc; Kind = 'DWord'; Value = 0 }
    [ordered]@{ Path = $binKey; Name = ''; Kind = 'String'; Value = ((Join-Path $icons "recycle-bin-$binState.ico") + ',0') }
    [ordered]@{ Path = $binKey; Name = 'empty'; Kind = 'String'; Value = ((Join-Path $icons 'recycle-bin-empty.ico') + ',0') }
    [ordered]@{ Path = $binKey; Name = 'full'; Kind = 'String'; Value = ((Join-Path $icons 'recycle-bin-full.ico') + ',0') }
    foreach ($id in $iconTargets.Keys) {
        [ordered]@{ Path = "$explorer\CLSID\$id\DefaultIcon"; Name = ''; Kind = 'String'; Value = ((Join-Path $icons $iconTargets[$id]) + ',0') }
    }
)

$optionalContext = @(
    foreach ($command in '.SpotlightLearnMore', '.SpotlightNextImage', 'EditStickers') {
        [ordered]@{ Path = "Software\Classes\DesktopBackground\Shell\$command"; Name = 'ProgrammaticAccessOnly'; Kind = 'String'; Value = '' }
    }
)
$optionalAmd = [ordered]@{
    Path = 'Software\Microsoft\Windows\CurrentVersion\Shell Extensions\Blocked'
    Name = $amdMenu
    Kind = 'String'
    Value = 'AMD Adrenalin background menu'
}

if ($PSCmdlet.ParameterSetName -eq 'Restore') {
    $allowed = @($settings) + $optionalContext + @($optionalAmd)
    $snapshot = @(Get-Content -LiteralPath $RestoreFrom -Raw -Encoding UTF8 | ConvertFrom-Json)
    foreach ($entry in $snapshot) {
        $match = $allowed | Where-Object { $_.Path -ceq $entry.Path -and $_.Name -ceq $entry.Name }
        if (!$match -or $entry.Kind -notin @($null, 'String', 'ExpandString', 'DWord')) {
            throw 'The backup contains an unsupported setting.'
        }
    }
    if ($PSCmdlet.ShouldProcess('Current user desktop preferences', 'Restore saved values')) {
        foreach ($entry in $snapshot) { Write-Preference $entry }
    }
    return
}

if ($CleanContextMenu) { $settings += $optionalContext }
if ($HideAmdMenu) { $settings += $optionalAmd }
if (!$Apply) {
    $settings | ForEach-Object { [pscustomobject] $_ }
    return
}
if (!$PSCmdlet.ShouldProcess('Current user desktop preferences', 'Apply Monochrome settings')) { return }

$required = @($iconTargets.Values) + @('recycle-bin-empty.ico', 'recycle-bin-full.ico')
foreach ($name in $required) {
    if (!(Test-Path -LiteralPath (Join-Path $icons $name) -PathType Leaf)) {
        throw "Missing icon $name. Run scripts/Install-Icons.ps1 first."
    }
}

$snapshot = @(foreach ($entry in $settings) { Read-Preference $entry.Path $entry.Name })
if ($snapshot | Where-Object Kind -NotIn @($null, 'String', 'ExpandString', 'DWord')) {
    throw 'One of the current settings has an unsupported registry type.'
}
$backupDirectory = Join-Path $theme 'Backups'
[void] [IO.Directory]::CreateDirectory($backupDirectory)
$backup = Join-Path $backupDirectory ('desktop-look-' + [guid]::NewGuid().ToString('N') + '.json')
$snapshot | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $backup -Encoding UTF8
try {
    foreach ($entry in $settings) { Write-Preference $entry }
} catch {
    foreach ($entry in $snapshot) { Write-Preference $entry }
    throw
}

[pscustomobject]@{ Settings = $settings.Count; Backup = $backup }
