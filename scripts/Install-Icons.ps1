[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$Destination = (Join-Path $env:LOCALAPPDATA 'MonochromeWin11\Icons'),
    [string]$ChatGptIcon
)

$ErrorActionPreference = 'Stop'
$source = Join-Path (Split-Path -Parent $PSScriptRoot) 'assets\icons'
$destinationPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)

if ($ChatGptIcon) {
    $ChatGptIcon = (Resolve-Path -LiteralPath $ChatGptIcon).ProviderPath
}
else {
    foreach ($app in @(Get-AppxPackage -Name 'OpenAI.Codex' -ErrorAction SilentlyContinue)) {
        if (!$app.InstallLocation) { continue }
        $logo = Get-ChildItem -LiteralPath $app.InstallLocation -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object Name -EQ 'Square44x44Logo.targetsize-256_altform-unplated.png' |
            Select-Object -First 1
        if ($logo) {
            $ChatGptIcon = $logo.FullName
            break
        }
    }
}

if (!$PSCmdlet.ShouldProcess($destinationPath, 'Install Monochrome icon assets')) { return }

foreach ($group in @('Dock', 'StartSilver', 'ShellSilver-v1')) {
    $folder = Join-Path $destinationPath $group
    [void][IO.Directory]::CreateDirectory($folder)
    Copy-Item -LiteralPath (Get-ChildItem -LiteralPath (Join-Path $source $group) -File).FullName -Destination $folder -Force
}

if ($ChatGptIcon) {
    Add-Type -AssemblyName System.Drawing
    $original = [Drawing.Bitmap]::new($ChatGptIcon)
    try {
        $silver = [Drawing.Bitmap]::new(96, 96, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
        try {
            $graphics = [Drawing.Graphics]::FromImage($silver)
            try {
                $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $graphics.DrawImage($original, [Drawing.Rectangle]::new(12, 12, 72, 72))
            }
            finally { $graphics.Dispose() }

            for ($y = 12; $y -lt 84; $y++) {
                for ($x = 12; $x -lt 84; $x++) {
                    $alpha = $silver.GetPixel($x, $y).A
                    $silver.SetPixel($x, $y, [Drawing.Color]::FromArgb($alpha, 231, 234, 238))
                }
            }
            foreach ($group in @('Dock', 'StartSilver')) {
                $silver.Save((Join-Path $destinationPath "$group\chatgpt-blossom.png"), [Drawing.Imaging.ImageFormat]::Png)
            }
        }
        finally { $silver.Dispose() }
    }
    finally { $original.Dispose() }
}

Get-Item -LiteralPath $destinationPath
