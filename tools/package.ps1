# Builds the release zip: dist/real-garages-vi-<version>.zip, with scripts/ (what goes into the game's VISE scripts
# folder; the dev tools app is in dev/, outside it), plugins/rgvi-jammer.asi, plugins/rgvi-loadout.asi, plugins/rgvi-perf.asi, plugins/rgvi-phone.asi with rgvi-phone/, plugins/real-garages-vi.ini, README.md, LICENSE and third_party/.
#   powershell -File tools/package.ps1
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$version = (Get-Content (Join-Path $root 'VERSION') -Raw).Trim()
$data = Get-Content (Join-Path $root 'mod\scripts\lib\real_garages_data.luau') -Raw
$page = Get-Content (Join-Path $root 'mod\scripts\real_garages_phone\apps\sunshine\index.html') -Raw
if ($data -notmatch "version = `"$([regex]::Escape($version))`"") { throw "real_garages_data.luau's version isn't $version" }
if ($page -notmatch "const VERSION = '$([regex]::Escape($version))'") { throw "the app's VERSION isn't $version" }
if ($page -notmatch "real-garages-vi v$([regex]::Escape($version))<") { throw "the app's footer isn't v$version" }

$stage = Join-Path $root "dist\stage"
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Force (Join-Path $stage 'scripts') | Out-Null
Copy-Item -Path (Join-Path $root 'mod\scripts\*') -Destination (Join-Path $stage 'scripts') -Recurse
# The plugins: Rafi's tracker jammer (0.11.0) and the trunk Loadout and new-car builds (0.12.0, 0.13.0). Build them first with plugin\build.cmd
New-Item -ItemType Directory -Force (Join-Path $stage 'plugins') | Out-Null
foreach ($p in @(@('rgvi-jammer.asi', 'rgvi_jammer.cpp'), @('rgvi-loadout.asi', 'rgvi_loadout.cpp'), @('rgvi-perf.asi', 'rgvi_perf.cpp'), @('rgvi-phone.asi', 'rgvi_phone.c'))) {
	$asi = Join-Path $root "plugin\build\$($p[0])"
	if (-not (Test-Path $asi)) { throw "plugin\build\$($p[0]) is missing: run plugin\build.cmd first" }
	if ((Get-Item $asi).LastWriteTime -lt (Get-Item (Join-Path $root "plugin\$($p[1])")).LastWriteTime) {
		throw "$($p[0]) is older than its source: run plugin\build.cmd again"
	}
	Copy-Item $asi (Join-Path $stage 'plugins')
}
# The phone host: Sunshine's page is drawn by it (0.17.0)
$phoneHost = Join-Path $root 'plugin\build\rgvi-phone-host.exe'
if (-not (Test-Path $phoneHost)) { throw 'plugin\build\rgvi-phone-host.exe is missing: run plugin\build.cmd first' }
$newest = (Get-ChildItem (Join-Path $root 'phone\host\src'), (Join-Path $root 'phone\host\Cargo.*') -File | Sort-Object LastWriteTime)[-1]
if ((Get-Item $phoneHost).LastWriteTime -lt $newest.LastWriteTime) { throw "rgvi-phone-host.exe is older than $($newest.Name): run plugin\build.cmd again" }
New-Item -ItemType Directory -Force (Join-Path $stage 'plugins\rgvi-phone') | Out-Null
Copy-Item $phoneHost (Join-Path $stage 'plugins\rgvi-phone')
Copy-Item (Join-Path $root 'plugin\real-garages-vi.ini') (Join-Path $stage 'plugins') # the settings, everything off
Copy-Item (Join-Path $root 'README.md'), (Join-Path $root 'LICENSE') $stage
Copy-Item (Join-Path $root 'third_party') $stage -Recurse

$zip = Join-Path $root "dist\real-garages-vi-$version.zip"
if (Test-Path $zip) { Remove-Item $zip }
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip
Remove-Item $stage -Recurse -Force
Write-Host "wrote $zip"
