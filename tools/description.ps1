# Helpers for Mod\description.md. Dot-source this file.

# Steam keeps at most this many characters of a Workshop description
# (k_cchPublishedDocumentDescriptionMax). The BBCode text counts, not the Markdown file.
$maxDescriptionLength = 8000

# Markdown subset -> Steam BBCode: "# h", "- item", "**bold**", plain lines.
function ConvertTo-BBCode([string[]]$lines) {
	$res = New-Object System.Collections.Generic.List[string]
	$inList = $false
	foreach ($line in $lines) {
		$l = $line.TrimEnd()
		$l = [regex]::Replace($l, '\*\*(.+?)\*\*', '[b]$1[/b]')
		if ($l -match '^- (.*)$') {
			if (-not $inList) { $res.Add("[list]"); $inList = $true }
			$res.Add("[*]" + $Matches[1])
			continue
		}
		if ($inList) { $res.Add("[/list]"); $inList = $false }
		if ($l -match '^#+ (.*)$') { $res.Add("[h1]" + $Matches[1] + "[/h1]") }
		else { $res.Add($l) }
	}
	if ($inList) { $res.Add("[/list]") }
	return $res
}

# Lines of the Workshop description: the version and Mod\description.md as BBCode
function Get-WorkshopDescription([string]$modCfgDir, [string]$version) {
	$desc = @("[b]Version $version[/b]", "") + (ConvertTo-BBCode (Get-Content (Join-Path $modCfgDir "description.md") -Encoding UTF8))
	if ($desc -match '>>') { throw "description.md must not contain '>>' (it ends the modinfo block)." }
	return $desc
}

# Error text when the description is too long for Steam, otherwise ""
function Get-DescriptionLengthProblem([string]$text) {
	if ($text.Length -le $maxDescriptionLength) { return "" }
	return "The Workshop description is $($text.Length) characters long as BBCode; Steam keeps only $maxDescriptionLength. Shorten Mod\description.md."
}