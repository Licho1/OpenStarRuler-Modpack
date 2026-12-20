<#
.SYNOPSIS
  Build the "Licho's Edition" mod folder for the game and the Steam Workshop.

.DESCRIPTION
  Settings are in Mod\mod.psd1. The result is dist\<Folder> (default dist\LichosEdition).

  Standalone (Standalone = $true in mod.psd1, or -Standalone): the folder contains the
  whole OpenSR\, its own modinfo.txt and logo, and COPYING.md. It does not need the
  OpenSR Modpack; players must not enable both.

  Derived (Standalone = $false, or -Derived): the folder contains only the files of OpenSR\
  that differ from the Modpack version on the Workshop (ParentCommit), plus a modinfo.txt
  with "Derives From: OpenSR Modpack". Players must also have the OpenSR Modpack.
  A derived mod cannot delete a file of its parent, so the build fails if a file of
  OpenSR\ was deleted since ParentCommit.

  The files come from the working tree, so uncommitted changes are included (the
  script prints a warning). Tests\, tools\ and the repository files are never included.

  Other inputs:
    Mod\description.md  Workshop and in-game description (converted to BBCode). The build
                        puts "Version X.Y" from Mod\changelog.md above it ("X.Y+dev" when
                        the changelog has an "Unreleased" section with lines).
    Mod\logo.png        image in the in-game mod list, and the Workshop preview image
    WorkshopId          written to <mod>\.steam, so an in-game upload updates the same item

.EXAMPLE
  .\tools\build-mod.ps1
  .\tools\build-mod.ps1 -Install        # also copy to Documents\My Games\Star Ruler 2\mods
#>
param(
	[string]$OutDir = "",
	[switch]$Standalone,
	[switch]$Derived,
	# Copy the built mod to <game profile>\mods\<Folder> (the folder the Steam game reads local mods from).
	[switch]$Install,
	[string]$ProfileModsDir = (Join-Path ([Environment]::GetFolderPath("MyDocuments")) "My Games\Star Ruler 2\mods")
)

$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
$modCfgDir = Join-Path $repo "Mod"
$cfg = Import-PowerShellDataFile (Join-Path $modCfgDir "mod.psd1")
if (-not $OutDir) { $OutDir = Join-Path $repo "dist" }
$out = Join-Path $OutDir $cfg.Folder
$src = Join-Path $repo "OpenSR"
$Standalone = (-not $Derived) -and ($Standalone -or $cfg.Standalone)

function Invoke-Git {
	$res = & git -C $repo @args
	if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed" }
	return $res
}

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

# Files to copy, relative to OpenSR\
$skip = @("modinfo.txt", "logo.png")
if (-not $Standalone) { $skip += "credits.md" }
if ($Standalone) {
	$files = Get-ChildItem $src -Recurse -File | ForEach-Object { $_.FullName.Substring($src.Length + 1).Replace('\', '/') }
} else {
	$base = $cfg.ParentCommit
	& git -C $repo cat-file -e "$base^{commit}" 2>$null
	if ($LASTEXITCODE -ne 0) {
		Write-Host "Fetching upstream to get $base"
		Invoke-Git fetch upstream | Out-Null
	}
	# Working tree against the parent commit, plus untracked files
	$status = Invoke-Git -c core.quotepath=off diff --name-status --no-renames $base -- OpenSR
	$untracked = Invoke-Git -c core.quotepath=off ls-files --others --exclude-standard -- OpenSR
	$files = @()
	$deleted = @()
	foreach ($s in $status) {
		$parts = $s -split "`t"
		$path = $parts[1].Substring("OpenSR/".Length)
		if ($parts[0] -eq "D") { $deleted += $path } else { $files += $path }
	}
	foreach ($u in $untracked) { $files += $u.Substring("OpenSR/".Length) }
	if ($deleted.Count) {
		throw "Files deleted since the parent Modpack version (a derived mod cannot delete them): $($deleted -join ', ')"
	}
}
$files = $files | Where-Object { $skip -notcontains $_ } | Sort-Object -Unique

$dirty = Invoke-Git status --porcelain -- OpenSR Mod
if ($dirty) { Write-Warning "Uncommitted changes in OpenSR\ or Mod\ are included in the build." }

# Build
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
New-Item -ItemType Directory -Force $out | Out-Null
foreach ($f in $files) {
	$to = Join-Path $out $f
	New-Item -ItemType Directory -Force (Split-Path -Parent $to) | Out-Null
	Copy-Item (Join-Path $src $f) $to
}

. (Join-Path $PSScriptRoot "changelog.ps1")
$changelog = Join-Path $modCfgDir "changelog.md"
$version = Get-ReleasedVersion $changelog
if ((Get-UnreleasedLines $changelog).Count) { $version = if ($version) { "$version+dev" } else { "dev" } }
$desc = @("[b]Version $version[/b]", "") + (ConvertTo-BBCode (Get-Content (Join-Path $modCfgDir "description.md") -Encoding UTF8))
if ($desc -match '>>') { throw "description.md must not contain '>>' (it ends the modinfo block)." }
# Steam keeps at most 8000 characters of a Workshop description (k_cchPublishedDocumentDescriptionMax).
$descLength = ($desc -join "`n").Length
if ($descLength -gt 8000) { throw "The description is $descLength characters long; the Steam Workshop keeps only 8000. Shorten Mod\description.md." }
$modinfo = @("Name: $($cfg.Name)", "Description: <<")
$modinfo += $desc | ForEach-Object { "`t$_" }
$modinfo += ">>"
if (-not $Standalone) { $modinfo += "Derives From: $($cfg.Parent)" }
$modinfo += "Compatibility: 200"
Set-Content -Path (Join-Path $out "modinfo.txt") -Value $modinfo -Encoding UTF8

Copy-Item (Join-Path $modCfgDir "logo.png") (Join-Path $out "logo.png")
if ($Standalone) { Copy-Item (Join-Path $repo "COPYING.md") (Join-Path $out "COPYING.md") }
if ($cfg.WorkshopId) { Set-Content -Path (Join-Path $out ".steam") -Value $cfg.WorkshopId -NoNewline -Encoding ASCII }

$kind = if ($Standalone) { "standalone" } else { "derives from '$($cfg.Parent)' at $($cfg.ParentCommit.Substring(0, 7))" }
Write-Host "Built $out (version $version, $($files.Count) files, $kind, description $descLength of 8000 characters)"

if ($Install) {
	$target = Join-Path $ProfileModsDir $cfg.Folder
	if (Test-Path $target) {
		$item = Get-Item $target
		if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { cmd /c rmdir "`"$target`"" | Out-Null }
		else { Remove-Item -Recurse -Force $target }
	}
	New-Item -ItemType Directory -Force $ProfileModsDir | Out-Null
	Copy-Item -Recurse $out $target
	Write-Host "Installed to $target"
}
