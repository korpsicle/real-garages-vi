# Builds the release zip: dist/real-garages-vi-<version>.zip, with scripts/ (what goes into the game's VISE scripts
# folder, without the Field Tools), plugins/rgvi-jammer.asi, README.md, LICENSE and third_party/.
#   powershell -File tools/package.ps1
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$version = (Get-Content (Join-Path $root 'VERSION') -Raw).Trim()
$data = Get-Content (Join-Path $root 'mod\scripts\lib\real_garages_data.luau') -Raw
$page = Get-Content (Join-Path $root 'mod\scripts\phone_kit\apps\sunshine\index.html') -Raw
if ($data -notmatch "version = `"$([regex]::Escape($version))`"") { throw "real_garages_data.luau's version isn't $version" }
if ($page -notmatch "const VERSION = '$([regex]::Escape($version))'") { throw "the app's VERSION isn't $version" }
if ($page -notmatch "real-garages-vi v$([regex]::Escape($version))<") { throw "the app's footer isn't v$version" }

$stage = Join-Path $root "dist\stage"
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Force (Join-Path $stage 'scripts') | Out-Null
Copy-Item -Path (Join-Path $root 'mod\scripts\*') -Destination (Join-Path $stage 'scripts') -Recurse
Remove-Item (Join-Path $stage 'scripts\lib\real_garages_dev.luau') -ErrorAction SilentlyContinue
# Rafi's tracker jammer (0.11.0): build it first with plugin\build.cmd
$jammer = Join-Path $root 'plugin\build\rgvi-jammer.asi'
if (-not (Test-Path $jammer)) { throw 'plugin\build\rgvi-jammer.asi is missing: run plugin\build.cmd first' }
if ((Get-Item $jammer).LastWriteTime -lt (Get-Item (Join-Path $root 'plugin\rgvi_jammer.cpp')).LastWriteTime) {
	throw 'rgvi-jammer.asi is older than its source: run plugin\build.cmd again'
}
New-Item -ItemType Directory -Force (Join-Path $stage 'plugins') | Out-Null
Copy-Item $jammer (Join-Path $stage 'plugins')
Copy-Item (Join-Path $root 'README.md'), (Join-Path $root 'LICENSE') $stage
Copy-Item (Join-Path $root 'third_party') $stage -Recurse

$zip = Join-Path $root "dist\real-garages-vi-$version.zip"
if (Test-Path $zip) { Remove-Item $zip }
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip
Remove-Item $stage -Recurse -Force
Write-Host "wrote $zip"
