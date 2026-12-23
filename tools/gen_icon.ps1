# Draws the Sunshine app icon (the sunset logo the app's header uses) to
# mod/scripts/real_garages_phone/apps/sunshine/icon.png. Windows PowerShell or pwsh on Windows.
param([string]$Out = (Join-Path $PSScriptRoot '..\mod\scripts\real_garages_phone\apps\sunshine\icon.png'), [int]$Size = 128)
Add-Type -AssemblyName System.Drawing
$bmp = New-Object System.Drawing.Bitmap $Size, $Size, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'
$g.Clear([System.Drawing.Color]::Transparent)
$k = $Size / 32.0
function C([string]$hex) { [System.Drawing.ColorTranslator]::FromHtml($hex) }

# the navy disc behind
$g.FillEllipse((New-Object System.Drawing.SolidBrush (C '#1E1B3A')), 0, 0, $Size - 1, $Size - 1)

# the sun: a sunset gradient, cut by navy stripes towards the bottom
$sun = New-Object System.Drawing.RectangleF (5 * $k), (5 * $k), (22 * $k), (22 * $k)
$grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush $sun, (C '#FFD36A'), (C '#E0457B'), 90
$blend = New-Object System.Drawing.Drawing2D.ColorBlend 3
$blend.Colors = @((C '#FFD36A'), (C '#F47B20'), (C '#E0457B'))
$blend.Positions = @(0.0, 0.55, 1.0)
$grad.InterpolationColors = $blend
$path = New-Object System.Drawing.Drawing2D.GraphicsPath
$path.AddEllipse($sun)
$g.FillPath($grad, $path)
$g.SetClip($path)
$navy = New-Object System.Drawing.SolidBrush (C '#1E1B3A')
foreach ($s in @(@(17.2, 1.4), @(20.6, 1.8), @(24.2, 2.2))) {
  $g.FillRectangle($navy, 0, $s[0] * $k, $Size, $s[1] * $k)
}
$g.ResetClip()
$g.Dispose()
$bmp.Save((Resolve-Path -LiteralPath (Split-Path $Out)).Path + '\' + (Split-Path $Out -Leaf), [System.Drawing.Imaging.ImageFormat]::Png)
# the same logo for the game's notice cards (the phone runtime already holds icon.png for the home screen tile)
$bmp.Save((Resolve-Path -LiteralPath (Split-Path $Out)).Path + '\sunshine.png', [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
Write-Host "wrote $Out (and sunshine.png)"

# Marv Tolliver's picture (the app's inbox and the game's notice card): Tolliver & Associates' monogram,
# gold on green, to mod/scripts/real_garages_phone/apps/sunshine/marv.png.
$MarvOut = Join-Path (Split-Path $Out) 'marv.png' # next to -Out, like sunshine.png, so a test run elsewhere can't touch the repo
$bmp = New-Object System.Drawing.Bitmap $Size, $Size, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'
$g.Clear([System.Drawing.Color]::Transparent)
$bg = New-Object System.Drawing.Drawing2D.LinearGradientBrush (New-Object System.Drawing.RectangleF 0, 0, $Size, $Size), (C '#2E6B50'), (C '#163828'), 90
$g.FillEllipse($bg, 0, 0, $Size - 1, $Size - 1)
$gold = C '#D8B45A'
$g.DrawEllipse((New-Object System.Drawing.Pen $gold, ($Size / 32.0)), ($Size * 0.07), ($Size * 0.07), ($Size * 0.86), ($Size * 0.86))
$font = New-Object System.Drawing.Font 'Georgia', ($Size * 0.30), ([System.Drawing.FontStyle]::Bold), ([System.Drawing.GraphicsUnit]::Pixel)
$small = New-Object System.Drawing.Font 'Georgia', ($Size * 0.17), ([System.Drawing.FontStyle]::Italic), ([System.Drawing.GraphicsUnit]::Pixel)
$fmt = New-Object System.Drawing.StringFormat
$fmt.Alignment = 'Center'; $fmt.LineAlignment = 'Center'
$brush = New-Object System.Drawing.SolidBrush $gold
$g.DrawString('T', $font, $brush, (New-Object System.Drawing.RectangleF ($Size * 0.10), 0, ($Size * 0.36), $Size), $fmt)
$g.DrawString('&', $small, $brush, (New-Object System.Drawing.RectangleF ($Size * 0.36), ($Size * 0.03), ($Size * 0.28), $Size), $fmt)
$g.DrawString('A', $font, $brush, (New-Object System.Drawing.RectangleF ($Size * 0.54), 0, ($Size * 0.36), $Size), $fmt)
$g.Dispose()
$bmp.Save((Resolve-Path -LiteralPath (Split-Path $MarvOut)).Path + '\' + (Split-Path $MarvOut -Leaf), [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
Write-Host "wrote $MarvOut"
