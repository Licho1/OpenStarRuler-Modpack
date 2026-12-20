# Helpers for Mod\changelog.md. Dot-source this file.
#
# Format: sections that start with "# <title>", newest first. The title is a version
# ("1.2") or "Unreleased". Every change adds a line to "# Unreleased" (at the top).
# A release renames "# Unreleased" to the next minor version.

function Get-ChangelogSections([string]$path) {
	$sections = @()
	$cur = $null
	foreach ($l in (Get-Content $path -Encoding UTF8)) {
		if ($l -match '^# (.+)$') {
			$cur = [pscustomobject]@{ Title = $Matches[1].Trim(); Lines = @() }
			$sections += $cur
		} elseif ($cur -and $l.Trim()) {
			$cur.Lines += $l
		}
	}
	return $sections
}

# Newest released version ("1.0"), or "" if there is none
function Get-ReleasedVersion([string]$path) {
	$s = Get-ChangelogSections $path | Where-Object { $_.Title -match '^\d+\.\d+$' } | Select-Object -First 1
	if ($s) { return $s.Title }
	return ""
}

# The version a release makes now: minor + 1
function Get-NextVersion([string]$path) {
	$v = Get-ReleasedVersion $path
	if (-not $v) { return "1.0" }
	$parts = $v.Split('.')
	return "$($parts[0]).$([int]$parts[1] + 1)"
}

# Lines of the "# Unreleased" section (empty if there is none)
function Get-UnreleasedLines([string]$path) {
	$s = Get-ChangelogSections $path | Where-Object { $_.Title -eq 'Unreleased' } | Select-Object -First 1
	if ($s) { return $s.Lines }
	return @()
}

# Newest release tag (vX.Y) that HEAD contains, or "" if there is none
function Get-LastReleaseTag([string]$repo) {
	$tag = & git -C $repo describe --tags --abbrev=0 --match 'v[0-9]*' HEAD 2>$null
	if ($LASTEXITCODE -ne 0) { return "" }
	return "$tag".Trim()
}

# Checks the release notes of every change on master since the last release tag.
# A commit (a merged PR) that changes OpenSR\ (the game files) must also change
# Mod\changelog.md (change note) and Mod\description.md (the Workshop page lists every
# change against the OpenSR Modpack). Exceptions are written into the commit subject,
# which is the PR title for a squash merge:
#   [no changelog]    players do not notice the change (skips both files)
#   [no description]  the change does not change what the Workshop page says
# Returns one object per commit: Commit, Subject, Game (changes OpenSR\), Changelog,
# Description, and Problem (text, empty when the commit is fine).
function Get-ReleaseNotesCheck([string]$repo, [string]$since = "") {
	if (-not $since) { $since = Get-LastReleaseTag $repo }
	$range = if ($since) { "$since..HEAD" } else { "HEAD" }
	$res = @()
	$commits = @(& git -C $repo rev-list --first-parent --reverse $range)
	if ($LASTEXITCODE -ne 0) { throw "git rev-list $range failed" }
	foreach ($c in $commits) {
		$subject = "$(& git -C $repo log -1 --format=%s $c)"
		if ($subject -match '^Release \d+\.\d+$') { continue }
		# Files changed against the first parent (also right for merge commits)
		$files = @(& git -C $repo -c core.quotepath=off diff --name-only "$c^1" $c 2>$null)
		if ($LASTEXITCODE -ne 0) { $files = @(& git -C $repo -c core.quotepath=off show --name-only --format= $c) }
		$game = @($files | Where-Object { $_ -like 'OpenSR/*' }).Count -gt 0
		$cl = $files -contains 'Mod/changelog.md'
		$ds = $files -contains 'Mod/description.md'
		$problem = @()
		if ($game -and $subject -notmatch '\[no changelog\]') {
			if (-not $cl) { $problem += "no line in Mod/changelog.md" }
			if (-not $ds -and $subject -notmatch '\[no description\]') { $problem += "Mod/description.md not updated" }
		}
		$res += [pscustomobject]@{
			Commit = $c.Substring(0, 7); Subject = $subject; Game = $game
			Changelog = $cl; Description = $ds; Problem = ($problem -join ", ")
		}
	}
	return $res
}

# Prints the result of Get-ReleaseNotesCheck. Returns $true when no commit has a problem.
function Show-ReleaseNotesCheck($check, [string]$since) {
	Write-Host "Changes since $(if ($since) { $since } else { 'the start' }) (CL = changelog, DS = description):" -ForegroundColor Cyan
	foreach ($r in $check) {
		$flags = "{0} {1}" -f $(if ($r.Changelog) { 'CL' } else { '--' }), $(if ($r.Description) { 'DS' } else { '--' })
		$kind = if ($r.Game) { 'game' } else { '    ' }
		$line = "  $($r.Commit) $kind $flags  $($r.Subject)"
		if ($r.Problem) { Write-Host "$line`n      PROBLEM: $($r.Problem)" -ForegroundColor Red } else { Write-Host $line }
	}
	return -not @($check | Where-Object { $_.Problem }).Count
}

# Renames "# Unreleased" to "# <version>"
function Set-ChangelogRelease([string]$path, [string]$version) {
	$text = [IO.File]::ReadAllText($path)
	$new = [regex]::Replace($text, '(?m)^# Unreleased(?=[ \t]*\r?$)', "# $version")
	if ($new -eq $text) { throw "No '# Unreleased' section in $path" }
	[IO.File]::WriteAllText($path, $new, (New-Object Text.UTF8Encoding $false))
}
