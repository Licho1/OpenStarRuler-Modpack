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

# Renames "# Unreleased" to "# <version>"
function Set-ChangelogRelease([string]$path, [string]$version) {
	$text = [IO.File]::ReadAllText($path)
	$new = [regex]::Replace($text, '(?m)^# Unreleased(?=[ \t]*\r?$)', "# $version")
	if ($new -eq $text) { throw "No '# Unreleased' section in $path" }
	[IO.File]::WriteAllText($path, $new, (New-Object Text.UTF8Encoding $false))
}
