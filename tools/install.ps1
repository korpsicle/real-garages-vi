# Copies the mod into a VISE scripts folder (hot-reloads in a running game).
#   powershell -File tools/install.ps1 -Scripts D:\path\to\game\scripts [-Dev]
# -Dev also installs lib/real_garages_dev.luau, which turns on the app's Field Tools; without it, it's taken out.
param([Parameter(Mandatory = $true)][string]$Scripts, [switch]$Dev)
$ErrorActionPreference = 'Stop'
$src = Join-Path $PSScriptRoot '..\mod\scripts'
if (-not (Test-Path (Join-Path $Scripts 'phone_kit'))) { throw "$Scripts has no phone_kit folder: is phone-kit installed there?" }
# The M0 experiments answered the same app: take them out so they don't fight over the lot.
foreach ($old in 'real_garages_lot.luau', 'real_garages_spike.luau') {
    $p = Join-Path $Scripts $old
    if (Test-Path $p) { Remove-Item $p; Write-Host "removed M0 experiment $old" }
}
Copy-Item -Path (Join-Path $src '*') -Destination $Scripts -Recurse -Force
# Rafi's Garage draws its menu in Windows' own Bahnschrift: copied from this PC's fonts, never shipped with the mod
# (without it the menu uses the overlay's default font).
$font = Join-Path $env:WINDIR 'Fonts\bahnschrift.ttf'
if (Test-Path $font) {
    New-Item -ItemType Directory -Force -Path (Join-Path $Scripts 'fonts') | Out-Null
    Copy-Item -Path $font -Destination (Join-Path $Scripts 'fonts\rg_bahnschrift.ttf') -Force
    Write-Host 'font: Bahnschrift copied for the garage menu'
}
$devFile = Join-Path $Scripts 'lib\real_garages_dev.luau'
if (-not $Dev -and (Test-Path $devFile)) { Remove-Item $devFile; Write-Host 'Field Tools off (no -Dev)' }
Get-ChildItem -Path $src -Recurse -File | ForEach-Object { Write-Host ('installed ' + $_.FullName.Substring((Resolve-Path $src).Path.Length + 1)) }
