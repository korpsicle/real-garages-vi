# Copies the mod into a VISE scripts folder (hot-reloads in a running game).
#   powershell -File tools/install.ps1 -Scripts D:\path\to\game\scripts [-Dev]
# -Dev also installs dev\scripts: the dev tools app and lib/real_garages_dev.luau, which says what it shows. Without -Dev
# both are taken out.
param([Parameter(Mandatory = $true)][string]$Scripts, [switch]$Dev)
$ErrorActionPreference = 'Stop'
$src = Join-Path $PSScriptRoot '..\mod\scripts'
if (-not (Test-Path $Scripts)) { throw "$Scripts isn't there" }
# The M0 experiments answered the same app: take them out so they don't fight over the lot.
foreach ($old in 'real_garages_lot.luau', 'real_garages_spike.luau') {
    $p = Join-Path $Scripts $old
    if (Test-Path $p) { Remove-Item $p; Write-Host "removed M0 experiment $old" }
}
Copy-Item -Path (Join-Path $src '*') -Destination $Scripts -Recurse -Force
# Before 0.17.0 our apps lived in phone-kit's folder. Sunshine's is switched off by the app.json we copy; this one goes.
foreach ($old in @('ssr-dev')) {
    $p = Join-Path $Scripts "phone_kit\apps\$old"
    if (Test-Path $p) { Remove-Item $p -Recurse; Write-Host "removed the old phone_kit\apps\$old" }
}
# Rafi's Garage draws its menu in Windows' own Bahnschrift: copied from this PC's fonts, never shipped with the mod
# (without it the menu uses the overlay's default font).
$font = Join-Path $env:WINDIR 'Fonts\bahnschrift.ttf'
if (Test-Path $font) {
    New-Item -ItemType Directory -Force -Path (Join-Path $Scripts 'fonts') | Out-Null
    Copy-Item -Path $font -Destination (Join-Path $Scripts 'fonts\rg_bahnschrift.ttf') -Force
    Write-Host 'font: Bahnschrift copied for the garage menu'
}
# The plugins (plugin\build.cmd builds them) go into the plugins folder beside scripts: Rafi's tracker jammer and the
# trunk Loadout on Sunshine cars. A running game holds the old copies: then they're installed at the next start of the
# game, after closing it.
$plugins = Join-Path (Split-Path $Scripts -Parent) 'plugins'
foreach ($name in 'rgvi-jammer.asi', 'rgvi-loadout.asi', 'rgvi-perf.asi', 'rgvi-phone.asi', 'rgvi-phone\rgvi-phone-host.exe') {
    $asi = Join-Path $PSScriptRoot "..\plugin\build\$(Split-Path $name -Leaf)"
    if (-not (Test-Path $asi)) { Write-Host "$($name): not built (plugin\build.cmd); it stays as installed" }
    elseif (-not (Test-Path $plugins)) { Write-Host "$($name): no plugins folder at $plugins; copy it there yourself" }
    else {
        $to = Join-Path $plugins $name
        New-Item -ItemType Directory -Force -Path (Split-Path $to -Parent) | Out-Null
        try { Copy-Item -Path $asi -Destination $to -Force -ErrorAction Stop; Write-Host "installed plugins\$name" }
        catch { Write-Host "$($name): the game is running with the old copy; close it and install again" }
    }
}
# The settings file: yours stays as it is.
$ini = Join-Path $plugins 'real-garages-vi.ini'
if ((Test-Path $plugins) -and -not (Test-Path $ini)) {
    Copy-Item -Path (Join-Path $PSScriptRoot '..\plugin\real-garages-vi.ini') -Destination $ini
    Write-Host 'installed plugins\real-garages-vi.ini (everything off)'
}
$devFile = @('lib\real_garages_dev.luau') | ForEach-Object { Join-Path $Scripts $_ }
# labs that are done with (2026-12-25: the paint test)
foreach ($f in 'real_garages_paintlab.luau', 'lib\real_garages_paintlab_parts.luau', 'lib\real_garages_paintlab_steps.luau') {
    $f = Join-Path $Scripts $f
    if (Test-Path $f) { Remove-Item $f; Write-Host "removed $(Split-Path $f -Leaf) (an old lab)" }
}
$devApp = Join-Path $Scripts 'real_garages_phone\apps\ssr-dev'
if ($Dev) {
    Copy-Item -Path (Join-Path $PSScriptRoot '..\dev\scripts\*') -Destination $Scripts -Recurse -Force
    Write-Host 'dev tools app installed (-Dev)'
} else {
    foreach ($f in $devFile) { if (Test-Path $f) { Remove-Item $f; Write-Host "removed $(Split-Path $f -Leaf) (no -Dev)" } }
    if (Test-Path $devApp) { Remove-Item $devApp -Recurse; Write-Host 'dev tools app removed (no -Dev)' }
}
Get-ChildItem -Path $src -Recurse -File | ForEach-Object { Write-Host ('installed ' + $_.FullName.Substring((Resolve-Path $src).Path.Length + 1)) }
