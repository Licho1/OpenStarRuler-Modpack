<#
.SYNOPSIS
  Upload "Licho's Edition" to the Steam Workshop with SteamCMD (new item or update).

.DESCRIPTION
  1. Builds the mod (tools\build-mod.ps1), unless -NoBuild.
  2. Writes .cache\workshop\item.vdf: content dist\<Folder>, preview Mod\logo.png,
     title and description from Mod\mod.psd1 and Mod\description.md, the change note,
     the visibility, and the item id (WorkshopId in Mod\mod.psd1; empty = new item).
  3. Runs: steamcmd +login <user> +workshop_build_item item.vdf +quit
     SteamCMD asks for the password and the Steam Guard code in this console.
  4. After the first upload, SteamCMD writes the new item id into item.vdf. The script
     copies it to WorkshopId in Mod\mod.psd1. Commit that change: every later upload
     then updates the same item, so subscribers get the update.

  Stops before the upload when the description is longer than Steam keeps (8000 characters).

  -DryRun writes item.vdf and prints it, without SteamCMD.

  -Release makes a new version: it renames "# Unreleased" in Mod\changelog.md to the next
  minor version (1.0 -> 1.1), builds, uploads with that section as the change note, then
  commits "Release X.Y" (changelog and Workshop id), tags vX.Y and pushes. If the upload
  fails, the changelog is put back as it was. "# Unreleased" must have at least one line.
  -Release first checks every change since the last release tag: a change of the game files
  (OpenSR\) must also change Mod\changelog.md and Mod\description.md, unless its subject says
  [no changelog] or [no description]. -SkipNotesCheck skips this check.

  Things SteamCMD cannot do; do them once on the item's Workshop page:
  - "Add/edit images & videos": add the pictures from Mod\screenshots.
  - Only for a derived build: "Add/Remove Required Items", add the OpenSR Modpack
    (Workshop id ParentWorkshopId).

  The account must own Star Ruler 2 (app 282590). The first upload of a new item also
  needs the Workshop legal agreement accepted on the Steam website.

.EXAMPLE
  .\tools\publish-mod.ps1 -DryRun
  .\tools\publish-mod.ps1 -SteamUser myname
  .\tools\publish-mod.ps1 -SteamUser myname -ChangeNote "Fixed tow order"
#>
param(
	[string]$SteamUser = "",
	# Public, FriendsOnly, Hidden (only the owner sees it) or Unlisted (anyone with the link)
	[ValidateSet("Public", "FriendsOnly", "Hidden", "Unlisted")]
	[string]$Visibility = "Public",
	# Default: the first section of Mod\changelog.md
	[string]$ChangeNote = "",
	[string]$SteamCmd = "",
	[switch]$NoBuild,
	[switch]$DryRun,
	[switch]$Release,
	# With -Release: upload even if a change since the last release has no changelog line
	# or no description update (see Get-ReleaseNotesCheck in tools\changelog.ps1).
	[switch]$SkipNotesCheck
)

$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
$modCfgDir = Join-Path $repo "Mod"
$cfgPath = Join-Path $modCfgDir "mod.psd1"
$cfg = Import-PowerShellDataFile $cfgPath
$appId = "282590"
. (Join-Path $PSScriptRoot "changelog.ps1")
. (Join-Path $PSScriptRoot "description.ps1")
$changelog = Join-Path $modCfgDir "changelog.md"
$changelogBefore = [IO.File]::ReadAllText($changelog)
$released = $false

if ($Release) {
	if (-not $SkipNotesCheck) {
		$since = Get-LastReleaseTag $repo
		$ok = Show-ReleaseNotesCheck (Get-ReleaseNotesCheck $repo $since) $since
		if (-not $ok) { throw "Release notes are not complete (see PROBLEM above). Add the missing lines to Mod\changelog.md and Mod\description.md and commit them, or pass -SkipNotesCheck." }
	}
	$notes = Get-UnreleasedLines $changelog
	if (-not $notes.Count) { throw "Mod\changelog.md has no lines under '# Unreleased'. Write what changed first." }
	$version = Get-NextVersion $changelog
	Set-ChangelogRelease $changelog $version
	if (-not $ChangeNote) { $ChangeNote = (@("Version $version") + $notes) -join "`n" }
	$NoBuild = $false
	Write-Host "Release version $version"
}

try {
if (-not $NoBuild) {
	& (Join-Path $PSScriptRoot "build-mod.ps1")
	if (-not $?) { throw "build-mod.ps1 failed" }
}
$content = Join-Path $repo "dist\$($cfg.Folder)"
if (-not (Test-Path (Join-Path $content "modinfo.txt"))) { throw "No built mod in $content" }

# Description: the BBCode block of the built modinfo.txt
$modinfo = Get-Content (Join-Path $content "modinfo.txt") -Encoding UTF8
$start = [Array]::IndexOf($modinfo, "Description: <<")
$end = [Array]::IndexOf($modinfo, ">>")
$description = ($modinfo[($start + 1)..($end - 1)] | ForEach-Object { $_ -replace "^`t", "" }) -join "`n"
$problem = Get-DescriptionLengthProblem $description
if ($problem) { throw $problem }

if (-not $ChangeNote) {
	$lines = Get-Content (Join-Path $modCfgDir "changelog.md") -Encoding UTF8
	$section = @()
	foreach ($l in $lines) {
		if ($l -match '^# ') {
			if ($section.Count) { break }
			$section += $l.Substring(2)
			continue
		}
		if ($section.Count -and $l.Trim()) { $section += $l }
	}
	$ChangeNote = $section -join "`n"
}

# SteamCMD reads item.vdf without escape sequences: \" does not escape a quote, it ends
# the string. So every double quote in a value becomes a single quote. Backslashes stay as
# they are (paths keep single backslashes).
function Format-Vdf([string]$s) { return '"' + $s.Replace('"', "'") + '"' }

$visibilityCode = @{ Public = 0; FriendsOnly = 1; Hidden = 2; Unlisted = 3 }[$Visibility]
$itemId = if ($cfg.WorkshopId) { $cfg.WorkshopId } else { "0" }
$vdfDir = Join-Path $repo ".cache\workshop"
New-Item -ItemType Directory -Force $vdfDir | Out-Null
$vdf = Join-Path $vdfDir "item.vdf"
$vdfText = @(
	'"workshopitem"'
	'{'
	"`t`"appid`" `"$appId`""
	"`t`"publishedfileid`" `"$itemId`""
	"`t`"contentfolder`" $(Format-Vdf $content)"
	"`t`"previewfile`" $(Format-Vdf (Join-Path $modCfgDir 'logo.png'))"
	"`t`"visibility`" `"$visibilityCode`""
	"`t`"title`" $(Format-Vdf $cfg.Name)"
	"`t`"description`" $(Format-Vdf $description)"
	"`t`"changenote`" $(Format-Vdf $ChangeNote)"
	'}'
) -join "`n"
[IO.File]::WriteAllText($vdf, $vdfText, (New-Object Text.UTF8Encoding $false))

$what = if ($itemId -eq "0") { "a NEW Workshop item" } else { "Workshop item $itemId" }
Write-Host "Upload target: $what, visibility $Visibility"
Write-Host "Content: $content"
Write-Host "Item file: $vdf"
if ($DryRun) {
	Get-Content $vdf | ForEach-Object { Write-Host "  $_" }
	return
}

if (-not $SteamUser) { $SteamUser = Read-Host "Steam account name" }
if (-not $SteamUser) { throw "No Steam account name." }
if (-not $SteamCmd) {
	$candidates = @($env:STEAMCMD, "C:\programy\devel\steamcmd\steamcmd.exe", "C:\steamcmd\steamcmd.exe", "C:\tools\steamcmd\steamcmd.exe",
		(Join-Path $repo ".cache\steamcmd\steamcmd.exe")) | Where-Object { $_ }
	$SteamCmd = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
	if (-not $SteamCmd) { throw "SteamCMD not found. Pass -SteamCmd <path to steamcmd.exe> or set STEAMCMD." }
}

& $SteamCmd +login $SteamUser +workshop_build_item $vdf +quit
if ($LASTEXITCODE -ne 0) { throw "SteamCMD failed (exit code $LASTEXITCODE)" }

# SteamCMD writes the item id of a new item back into item.vdf
$newId = (Select-String -Path $vdf -Pattern '"publishedfileid"\s+"(\d+)"').Matches[0].Groups[1].Value
if ($newId -and $newId -ne "0" -and $newId -ne $cfg.WorkshopId) {
	$text = Get-Content $cfgPath -Raw
	$text = $text -replace '(?m)^(\s*)WorkshopId = "[^"]*"', "`${1}WorkshopId = `"$newId`""
	[IO.File]::WriteAllText($cfgPath, $text, (New-Object Text.UTF8Encoding $false))
	Write-Host "New Workshop item $newId saved to Mod\mod.psd1. Commit this change."
	Write-Host "Next: on https://steamcommunity.com/sharedfiles/filedetails/?id=$newId"
	Write-Host "  - Add/edit images & videos: the pictures in Mod\screenshots"
	if (-not $cfg.Standalone) { Write-Host "  - Add/Remove Required Items: OpenSR Modpack (id $($cfg.ParentWorkshopId))" }
}
$released = $true
} finally {
	# Upload failed, stopped, or dry run: put the changelog back
	if ($Release -and -not ($released -and -not $DryRun)) {
		[IO.File]::WriteAllText($changelog, $changelogBefore, (New-Object Text.UTF8Encoding $false))
	}
}

if ($Release -and -not $DryRun) {
	& git -C $repo add -- Mod/changelog.md Mod/mod.psd1
	& git -C $repo commit -q -m "Release $version" -- Mod/changelog.md Mod/mod.psd1
	if ($LASTEXITCODE -ne 0) { throw "git commit failed. The upload is done; commit Mod\changelog.md yourself." }
	& git -C $repo tag "v$version"
	& git -C $repo push -q origin HEAD "v$version"
	if ($LASTEXITCODE -ne 0) { Write-Warning "git push failed. Push the commit 'Release $version' and tag v$version yourself." }
	Write-Host "Released version $version (commit and tag v$version pushed)."
}
Write-Host "Done."
