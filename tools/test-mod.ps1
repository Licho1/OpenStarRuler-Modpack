<#
.SYNOPSIS
  Build the mod (tools\build-mod.ps1) and check it the way players get it.

.DESCRIPTION
  Standalone mod: tools\run-tests.ps1 runs with only dist\<Folder> (-PackageDir, -NoModpack).
  Derived mod: the parent Modpack at ParentCommit (the Workshop version) is exported once to
  .cache\parent-<commit>\OpenSR and linked next to the built mod.
  So the tests and the compile check use only what a player has installed.

  -DataDir selects the base game scripts. Default is OpenStarRuler-Data. Use the Steam
  install (for example "C:\programy\hry\steam\steamapps\common\Star Ruler 2") to check
  the mod against the scripts of the stock Steam game.

.EXAMPLE
  .\tools\test-mod.ps1 -CompileOnly
  .\tools\test-mod.ps1 -CompileOnly -DataDir "C:\programy\hry\steam\steamapps\common\Star Ruler 2"
  .\tools\test-mod.ps1 -Filter "tractor_tow.*"
#>
param(
	[string]$Filter = "*",
	[switch]$CompileOnly,
	[string]$DataDir = "C:\work\OpenStarRuler\OpenStarRuler-Data",
	[switch]$NoBuild,
	[switch]$CheckWindows,
	[switch]$ShowLog
)

$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
$cfg = Import-PowerShellDataFile (Join-Path $repo "Mod\mod.psd1")

if (-not $NoBuild) {
	& (Join-Path $PSScriptRoot "build-mod.ps1")
	if (-not $?) { throw "build-mod.ps1 failed" }
}
$package = Join-Path $repo "dist\$($cfg.Folder)"

$standalone = (Get-Content (Join-Path $package "modinfo.txt") | Where-Object { $_ -match '^Derives From:' }).Count -eq 0
$parent = Join-Path $repo ".cache\parent-$($cfg.ParentCommit.Substring(0, 10))"
if (-not $standalone -and -not (Test-Path (Join-Path $parent "OpenSR\modinfo.txt"))) {
	if (Test-Path $parent) { Remove-Item -Recurse -Force $parent }
	New-Item -ItemType Directory -Force $parent | Out-Null
	$tar = Join-Path $parent "parent.tar"
	& git -C $repo archive --format=tar -o $tar $cfg.ParentCommit OpenSR
	if ($LASTEXITCODE -ne 0) { throw "git archive $($cfg.ParentCommit) failed (run 'git fetch upstream')" }
	tar -xf $tar -C $parent
	if ($LASTEXITCODE -ne 0) { throw "tar failed" }
	Remove-Item $tar
}

$runArgs = @{
	ModpackDir = $(if ($standalone) { $package } else { Join-Path $parent "OpenSR" })
	PackageDir = $package
	DataDir = $DataDir
	Filter = $Filter
}
if ($standalone) { $runArgs.NoModpack = $true }
if ($CompileOnly) { $runArgs.CompileOnly = $true }
if ($CheckWindows) { $runArgs.CheckWindows = $true }
if ($ShowLog) { $runArgs.ShowLog = $true }
& (Join-Path $PSScriptRoot "run-tests.ps1") @runArgs
exit $LASTEXITCODE
