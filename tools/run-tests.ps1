<#
.SYNOPSIS
  Run OpenSR Modpack script tests, or a script compile check, without any visible window.

.DESCRIPTION
  Starts the engine headless: the game window is created hidden, there is no sound,
  no Steam, no autosave, no mouse capture. Each run uses a new profile folder in
  %TEMP%, so it does not touch Documents\My Games\Star Ruler 2 and parallel runs
  do not share logs, settings or the script cache.

  The mods come from this repository, not from <Data>\mods:
    <profile>\mods\OpenSR-Modpack -> <repo>\OpenSR   (the gameplay mod)
    <profile>\mods\OpenSR-Tests   -> <repo>\Tests    (test scripts, derives from the Modpack)
  The engine is started with --profile-mods-only, so only these two mods exist.
  This works from any Modpack worktree.

  Test mode (default) starts a new game and runs every "test_*" function in
  Tests\scripts\server\tests\*.as whose name "<file>.<test>" matches -Filter.
  Compile mode (-CompileOnly) only compiles all scripts.

  Tests can save screenshots with testScreenshot("name"); they go to
  -ScreenshotDir (default <repo>\.test-output\screenshots) as name.png.

  Exit codes: 0 = passed, 1 = a test failed, 2 = no test matched,
              3 = timeout, 4 = script compile errors, 5 = a window became visible
              (only with -CheckWindows), other = engine crash.

.EXAMPLE
  .\tools\run-tests.ps1
  .\tools\run-tests.ps1 -Filter movement
  .\tools\run-tests.ps1 -Filter "smoke.*,movement.ship_moves_to_target"
  .\tools\run-tests.ps1 -CompileOnly
#>
param(
	# Comma separated names or wildcards, matched against "<file>.<test>" (without "test_").
	[string]$Filter = "*",
	[switch]$CompileOnly,
	# Base game data folder (scripts\, data\ of OpenStarRuler-Data). Used as working directory.
	[string]$DataDir = "C:\work\OpenStarRuler\OpenStarRuler-Data",
	# Engine with --headless/--test support.
	[string]$Engine = "",
	# Modpack mod folder. Default: <repo>\OpenSR
	[string]$ModpackDir = "",
	# Test mod folder. Default: <repo>\Tests
	[string]$TestsDir = "",
	# Compile/run without the test mod (only the Modpack).
	[switch]$NoTestMod,
	# A built mod (tools\build-mod.ps1). The tests derive from it. A derived mod needs its parent:
	# -ModpackDir is then the parent Modpack version. A standalone mod needs -NoModpack.
	[string]$PackageDir = "",
	# With -PackageDir: the package is standalone, so do not link -ModpackDir.
	[switch]$NoModpack,
	# Profile folder. Default: a new folder in %TEMP%, deleted after a passing run.
	[string]$ProfileDir = "",
	[switch]$KeepProfile,
	# Load this save (a name in <ProfileDir>\saves) instead of starting a new game.
	[string]$LoadSave = "",
	# Real seconds before the engine stops itself.
	[int]$Timeout = 1200,
	# Real seconds one test may run.
	[int]$TestTimeout = 120,
	# Folder for testScreenshot() images. Default: <repo>\.test-output\screenshots
	[string]$ScreenshotDir = "",
	# Print the whole engine output.
	[switch]$ShowLog,
	# Fail (exit code 5) if any window of the engine process becomes visible.
	[switch]$CheckWindows
)

$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
if (-not $ModpackDir) { $ModpackDir = Join-Path $repo "OpenSR" }
if (-not $TestsDir) { $TestsDir = Join-Path $repo "Tests" }
if (-not $Engine) {
	$candidates = @(
		"C:\work\OpenStarRuler\headless-bin\win64\Star Ruler 2.exe",
		"C:\work\OpenStarRuler\OpenStarRuler\bin\win64\Star Ruler 2.exe"
	)
	$Engine = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
	if (-not $Engine) { throw "Engine not found. Pass -Engine <path to Star Ruler 2.exe>." }
}
$Engine = (Resolve-Path $Engine).Path
$DataDir = (Resolve-Path $DataDir).Path
$ModpackDir = (Resolve-Path $ModpackDir).Path
$TestsDir = (Resolve-Path $TestsDir).Path
if (-not $ScreenshotDir) { $ScreenshotDir = Join-Path $repo ".test-output\screenshots" }
New-Item -ItemType Directory -Force $ScreenshotDir | Out-Null
$ScreenshotDir = (Resolve-Path $ScreenshotDir).Path

$tempProfile = $false
if (-not $ProfileDir) {
	$ProfileDir = Join-Path ([IO.Path]::GetTempPath()) ("osr-test-" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
	$tempProfile = $true
}
New-Item -ItemType Directory -Force $ProfileDir | Out-Null
$ProfileDir = (Resolve-Path $ProfileDir).Path

# Link the mod folders into the profile
$modsDir = Join-Path $ProfileDir "mods"
New-Item -ItemType Directory -Force $modsDir | Out-Null
$links = @{ "OpenSR-Modpack" = $ModpackDir }
$mod = "OpenSR-Modpack"
$testScriptsLink = ""
if ($PackageDir) {
	$PackageDir = (Resolve-Path $PackageDir).Path
	$packageFolder = Split-Path -Leaf $PackageDir
	$packageName = ((Get-Content (Join-Path $PackageDir "modinfo.txt") | Where-Object { $_ -match '^Name:' } |
		Select-Object -First 1) -replace '^Name:\s*', '').Trim()
	if ($NoModpack) { $links.Remove("OpenSR-Modpack") }
	$links[$packageFolder] = $PackageDir
	$mod = $packageFolder
	if (-not $NoTestMod) {
		# Test mod that derives from the package: own modinfo, test scripts through a junction
		$testMod = Join-Path $modsDir "OpenSR-Tests"
		New-Item -ItemType Directory -Force $testMod | Out-Null
		Set-Content (Join-Path $testMod "modinfo.txt") @("Name: OpenSR Tests", "Derives From: $packageName", "Listed: false", "Compatibility: 200")
		$testScriptsLink = Join-Path $testMod "scripts"
		if (Test-Path $testScriptsLink) { cmd /c rmdir "`"$testScriptsLink`"" | Out-Null }
		New-Item -ItemType Junction -Path $testScriptsLink -Target (Join-Path $TestsDir "scripts") | Out-Null
		$mod = "OpenSR-Tests"
	}
} elseif (-not $NoTestMod) {
	$links["OpenSR-Tests"] = $TestsDir
	$mod = "OpenSR-Tests"
}
foreach ($name in $links.Keys) {
	$link = Join-Path $modsDir $name
	if (Test-Path $link) { cmd /c rmdir "`"$link`"" | Out-Null }
	New-Item -ItemType Junction -Path $link -Target $links[$name] | Out-Null
}

$argList = @("--profile", "`"$ProfileDir`"", "--profile-mods-only", "--no-steam", "--no-sound",
	"--timeout", "$Timeout", "--mod", $mod)
if ($CompileOnly) {
	$argList += @("--headless", "--test-scripts", "--no-window")
} else {
	$argList += @("--test", "`"$Filter`"", "--test-timeout", "$TestTimeout", "--test-screenshots", "`"$ScreenshotDir`"")
}

if ($LoadSave) { $argList += @("--load", "`"$LoadSave`"") }

$stdout = Join-Path $ProfileDir "stdout.txt"
$stderr = Join-Path $ProfileDir "stderr.txt"

Write-Host "Engine:  $Engine"
Write-Host "Data:    $DataDir"
if ($PackageDir -and $NoModpack) { Write-Host "Modpack: (not used)" } else { Write-Host "Modpack: $ModpackDir" }
if ($PackageDir) { Write-Host "Package: $PackageDir" }
if (-not $NoTestMod) { Write-Host "Tests:   $TestsDir" }
Write-Host "Profile: $ProfileDir"

if ($CheckWindows -and -not ("OsrWindowCheck" -as [type])) {
	Add-Type @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class OsrWindowCheck {
	delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
	[DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr lParam);
	[DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
	[DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hWnd);
	[DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr hWnd, StringBuilder s, int n);
	public static List<string> Visible(uint pid, out int total) {
		var res = new List<string>(); int count = 0;
		EnumWindows((h, l) => {
			uint p; GetWindowThreadProcessId(h, out p);
			if (p == pid) {
				count++;
				if (IsWindowVisible(h)) { var sb = new StringBuilder(256); GetWindowText(h, sb, 256); res.Add("'" + sb.ToString() + "'"); }
			}
			return true;
		}, IntPtr.Zero);
		total = count; return res;
	}
}
"@
}

# -WindowStyle Hidden: no console window for the engine process
$proc = Start-Process -FilePath $Engine -ArgumentList $argList -WorkingDirectory $DataDir `
	-WindowStyle Hidden -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru
# Without an open handle, ExitCode stays empty after the process exits
$null = $proc.Handle

$visibleSeen = @()
$maxWindows = 0
# The limits of the engine do not work when it hangs while it exits, so stop it from here:
# 60 seconds after the test summary, or 60 seconds after -Timeout
$stopped = ''
$started = Get-Date
$summaryAt = $null
$nextLook = $started
while (-not $proc.HasExited) {
	$now = Get-Date
	if ($now -ge $nextLook) {
		$nextLook = $now.AddSeconds(5)
		if (-not $summaryAt -and (Test-Path $stdout) -and (Select-String -Path $stdout -Pattern '^\[TEST\] SUMMARY' -Quiet)) { $summaryAt = $now }
		if ($summaryAt -and $now -gt $summaryAt.AddSeconds(60)) { $stopped = 'exit' }
		elseif ($now -gt $started.AddSeconds($Timeout + 60)) { $stopped = 'timeout' }
		if ($stopped) { Stop-Process -Id $proc.Id -Force -Confirm:$false -ErrorAction SilentlyContinue; break }
	}
	if ($CheckWindows) {
		$total = 0
		$vis = [OsrWindowCheck]::Visible([uint32]$proc.Id, [ref]$total)
		if ($total -gt $maxWindows) { $maxWindows = $total }
		foreach ($v in $vis) { if ($visibleSeen -notcontains $v) { $visibleSeen += $v } }
	}
	Start-Sleep -Milliseconds 100
}
$proc.WaitForExit()
$code = $proc.ExitCode

$lines = @()
if (Test-Path $stdout) { $lines = Get-Content $stdout }
if ($stopped -eq 'timeout') {
	Write-Host "STOPPED: the engine ran longer than $Timeout seconds."
	$code = 3
} elseif ($stopped) {
	# The tests are done, so their own exit code counts
	Write-Host "STOPPED: the engine did not exit within 60 seconds after the test summary."
	$summary = $lines | Select-String '^\[TEST\] SUMMARY.*exit_code=(\d+)' | Select-Object -Last 1
	if ($summary) { $code = [int]$summary.Matches[0].Groups[1].Value }
}
# Show real source paths instead of the junction paths in the profile
foreach ($name in $links.Keys) {
	$from = Join-Path $modsDir $name
	$lines = $lines | ForEach-Object { $_.Replace($from, $links[$name]) }
}
if ($ShowLog) {
	$lines | ForEach-Object { Write-Host $_ }
} else {
	$lines | Where-Object { $_ -match '^\[TEST\]|ERROR|Error \(|\.as:$|^ Compiling |Script Exception|Failed to build|Unhandled exception|Exception code|^\s+#\d+ |compile errors' } |
		ForEach-Object { Write-Host $_ }
}

if ($CheckWindows) {
	if ($visibleSeen.Count -gt 0) {
		Write-Host "WINDOW CHECK FAILED: visible windows: $($visibleSeen -join ', ')"
		if ($code -eq 0) { $code = 5 }
	} else {
		Write-Host "Window check: no visible window (the process had up to $maxWindows hidden top-level windows)."
	}
}

Write-Host "Exit code: $code"
# Remove the junctions first: deleting a junction with Remove-Item -Recurse can delete the target's files
foreach ($name in $links.Keys) {
	$link = Join-Path $modsDir $name
	if (Test-Path $link) { cmd /c rmdir "`"$link`"" | Out-Null }
}
if ($testScriptsLink -and (Test-Path $testScriptsLink)) { cmd /c rmdir "`"$testScriptsLink`"" | Out-Null }
if ($tempProfile -and -not $KeepProfile -and $code -eq 0) {
	Remove-Item -Recurse -Force $ProfileDir -ErrorAction SilentlyContinue
} else {
	Write-Host "Log: $(Join-Path $ProfileDir 'log.txt')"
}
exit $code
