[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('taskbar', 'taskbar-native', 'start-menu', 'file-explorer', 'taskbar-dock-animation-plus', 'windows-animations')]
    [string] $Name,
    [string] $IconsDirectory = (Join-Path $env:LOCALAPPDATA 'MonochromeWin11\Icons')
)

$ErrorActionPreference = 'Stop'
$profilePath = Join-Path $PSScriptRoot "$Name.yaml"
$yaml = Get-Content -LiteralPath $profilePath -Raw -Encoding UTF8
if (!$yaml.Contains('__ICONS_URI__')) {
    $yaml
    return
}

$requiredAssets = [regex]::Matches($yaml, '__ICONS_URI__/(?<path>[\w.-]+/[\w.-]+\.png)') |
    ForEach-Object { $_.Groups['path'].Value } |
    Sort-Object -Unique
$missingAssets = @($requiredAssets | Where-Object {
    !(Test-Path -LiteralPath (Join-Path $IconsDirectory $_) -PathType Leaf)
})
if ($missingAssets.Count) {
    throw ("Install the Monochrome icons in '{0}' first. Missing files: {1}" -f $IconsDirectory, ($missingAssets -join ', '))
}

$resolvedDirectory = (Resolve-Path -LiteralPath $IconsDirectory).ProviderPath
$fileUri = ([Uri]$resolvedDirectory).AbsoluteUri.TrimEnd('/').Replace("'", '%27').Replace('&', '%26')
$yaml.Replace('__ICONS_URI__', $fileUri)
