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

  Test mode (default) runs every "test_*" function in Tests\scripts\server\tests\*.as
  whose name "<file>.<test>" matches -Filter. Every file gets its own new game in its own
  process, so a file does not see what the tests of another file left behind, and the client
  parts of the GUI tests get only the camera requests of their own file. Up to -Jobs games
  run at the same time. -OneGame runs all tests in one game instead. The client parts look
  for their file name in the filter, so GUI tests need a filter with their file name there.
  Compile mode (-CompileOnly) only compiles all scripts.

  A test file can ask for several games one after another with the same profile folder, for
  example to test a saved game. It has one comment line per game, "// @run <test>" or
  "// @run <test> -LoadSave <name>", see tests\autoexplore_save.as.

  Tests can save screenshots with testScreenshot("name"); they go to
  -ScreenshotDir (default <repo>\.test-output\screenshots) as name.png.

  Exit codes: 0 = passed, 1 = a test failed, 2 = no test matched,
              3 = timeout, 4 = script compile errors, 5 = a window became visible
              (only with -CheckWindows), other = engine crash.

.EXAMPLE
  .\tools\run-tests.ps1
  .\tools\run-tests.ps1 -Filter movement
  .\tools\run-tests.ps1 -Filter "smoke.*,movement.ship_moves_to_target"
  .\tools\run-tests.ps1 -Filter "autobuy.*,defense_balance.*" -OneGame
  .\tools\run-tests.ps1 -CompileOnly
#>
param(
	# Comma separated names or wildcards, matched against "<file>.<test>" (without "test_").
	[string]$Filter = "*",
	[switch]$CompileOnly,
	# Run all matching tests in one game, in file and function order.
	[switch]$OneGame,
	# How many games run at the same time when the tests are in several files. All worktrees together: at most 4.
	[int]$Jobs = 2,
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
	# When the tests are in several files, each file gets the subfolder <file>.
	[string]$ProfileDir = "",
	[switch]$KeepProfile,
	# Load this save (a name in <ProfileDir>\saves) instead of starting a new game.
	[string]$LoadSave = "",
	# Real seconds before one engine process stops itself.
	[int]$Timeout = 1200,
	# Real seconds one test may run. The default is 300 with -SyncClock.
	[int]$TestTimeout = 120,
	# The game clock waits for the AI, the objects and the projectiles (engine option --sync-clock), so the
	# result does not depend on the load of the PC. The engine prints [CLOCK] lines at the end.
	[switch]$SyncClock,
	# With -SyncClock: game seconds per step of the clock, 0 = the default of the engine (1/16). A line
	# "// @clock-step <seconds>" in a test file sets it for this file.
	[double]$ClockStep = 0,
	# Folder for testScreenshot() images. Default: <repo>\.test-output\screenshots
	[string]$ScreenshotDir = "",
	# Print the whole engine output.
	[switch]$ShowLog,
	# Fail (exit code 5) if any window of the engine process becomes visible.
	[switch]$CheckWindows
)

$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
. "$PSScriptRoot\low-load.ps1"
if ($SyncClock -and -not $PSBoundParameters.ContainsKey("TestTimeout")) { $TestTimeout = 300 }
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

# The test files with a test that matches -Filter: Name, Tests (full names) and Steps (one game each)
function Get-TestFiles {
	$patterns = $Filter.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }
	foreach ($file in Get-ChildItem (Join-Path $TestsDir "scripts\server\tests") -Filter *.as | Sort-Object Name) {
		$text = Get-Content $file.FullName
		$all = @($text | Select-String -CaseSensitive '^\w+\s+test_(\w+)\s*\(' | ForEach-Object { "$($file.BaseName).$($_.Matches[0].Groups[1].Value)" })
		$names = @($all | Where-Object {
			$name = $_
			-not $patterns -or ($patterns | Where-Object { if ($_.Contains('*')) { $name -clike $_ } else { $name.Contains($_) } })
		})
		if ($names.Count -eq 0) { continue }
		$steps = @($text | Select-String -CaseSensitive '^//\s*@run\s+(\w+)(?:\s+-LoadSave\s+(\S+))?\s*$' | ForEach-Object {
			[pscustomobject]@{ Filter = "$($file.BaseName).$($_.Matches[0].Groups[1].Value)"; LoadSave = $_.Matches[0].Groups[2].Value }
		})
		if ($steps.Count -gt 0) {
			# A later game needs what the earlier ones saved, so all of them run
			$names = @($steps | ForEach-Object { $_.Filter })
		} else {
			# The file name must be in the filter, because the client parts look for it
			$fileFilter = if ($names.Count -eq $all.Count) { "$($file.BaseName).*" } else { $names -join ',' }
			$steps = @([pscustomobject]@{ Filter = $fileFilter; LoadSave = '' })
		}
		$clockLine = $text | Select-String -CaseSensitive '^//\s*@clock-step\s+([\d.]+)\s*$' | Select-Object -First 1
		$step = if ($ClockStep -gt 0 -or -not $clockLine) { $ClockStep } else { [double]::Parse($clockLine.Matches[0].Groups[1].Value, [cultureinfo]::InvariantCulture) }
		[pscustomobject]@{ Name = $file.BaseName; Tests = $names; Steps = $steps; ClockStep = $step }
	}
}

# Starts this script for one game. The output goes to $out.
function Start-Child([string[]]$extra, [string]$out) {
	$childArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"", "-OneGame",
		"-Engine", "`"$Engine`"", "-DataDir", "`"$DataDir`"", "-ModpackDir", "`"$ModpackDir`"", "-TestsDir", "`"$TestsDir`"",
		"-ScreenshotDir", "`"$ScreenshotDir`"", "-Timeout", "$Timeout", "-TestTimeout", "$TestTimeout")
	if ($PackageDir) { $childArgs += @("-PackageDir", "`"$((Resolve-Path $PackageDir).Path)`"") }
	if ($NoModpack) { $childArgs += "-NoModpack" }
	if ($ShowLog) { $childArgs += "-ShowLog" }
	if ($CheckWindows) { $childArgs += "-CheckWindows" }
	if ($SyncClock) { $childArgs += "-SyncClock" }
	$child = Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList ($childArgs + $extra) -WindowStyle Hidden `
		-RedirectStandardOutput $out -RedirectStandardError "$out.err" -PassThru
	$null = $child.Handle
	return $child
}

# Runs every file in its own game and returns the exit code for all of them.
function Invoke-TestFiles($files) {
	$temp = -not $ProfileDir
	$root = if ($temp) { Join-Path ([IO.Path]::GetTempPath()) ("osr-tests-" + [Guid]::NewGuid().ToString("N").Substring(0, 8)) } else { $ProfileDir }
	New-Item -ItemType Directory -Force $root | Out-Null
	$root = (Resolve-Path $root).Path
	$started = Get-Date

	# A compile error fails every file, so look for it once before the games start
	$out = Join-Path $root "compile.txt"
	$child = Start-Child @("-CompileOnly", "-ProfileDir", "`"$(Join-Path $root 'compile')`"") $out
	$child.WaitForExit()
	if ($child.ExitCode -ne 0) {
		Get-Content $out, "$out.err" | ForEach-Object { Write-Host $_ }
		return $child.ExitCode
	}

	Write-Host "$(($files | ForEach-Object { $_.Tests.Count } | Measure-Object -Sum).Sum) test(s) in $($files.Count) files, $Jobs at the same time, profiles in $root"
	$waiting = [Collections.Generic.Queue[object]]::new()
	$files | ForEach-Object { $waiting.Enqueue($_) }
	$running = @()
	$done = 0
	$passed = 0
	$failures = @()
	$codes = @()
	try {
		while ($waiting.Count -gt 0 -or $running.Count -gt 0) {
			while ($waiting.Count -gt 0 -and $running.Count -lt [Math]::Max(1, $Jobs)) {
				$running += [pscustomobject]@{ File = $waiting.Dequeue(); Step = 0; Child = $null; Out = ''; Since = Get-Date; StepSince = $null; Lines = @(); Code = 0 }
			}
			foreach ($run in $running) {
				if ($run.Child) {
					# The child stops its engine after -Timeout + 60 seconds. This is only for a child that hangs itself.
					# The time counts from the start of the engine, because the child can wait for other games before
					$idFile = Get-Item (Join-Path (Join-Path $root $run.File.Name) "engine-id.txt") -ErrorAction SilentlyContinue
					$engineSince = if ($idFile -and $idFile.LastWriteTime -gt $run.StepSince) { $idFile.LastWriteTime } else { Get-Date }
					if (-not $run.Child.HasExited -and (Get-Date) -gt $engineSince.AddSeconds($Timeout + 300)) {
						Stop-Process -Id $run.Child.Id -Force -Confirm:$false -ErrorAction SilentlyContinue
					}
					if (-not $run.Child.HasExited) { continue }
					$run.Child.WaitForExit()
					$run.Lines += @(Get-Content $run.Out) + @(Get-Content "$($run.Out).err")
					if ($run.Code -eq 0) { $run.Code = $run.Child.ExitCode }
					$run.Child = $null
					$run.Step += 1
				}
				if ($run.Code -eq 0 -and $run.Step -lt $run.File.Steps.Count) {
					$step = $run.File.Steps[$run.Step]
					$run.Out = Join-Path $root "$($run.File.Name)-$($run.Step).txt"
					$extra = @("-Filter", "`"$($step.Filter)`"", "-ProfileDir", "`"$(Join-Path $root $run.File.Name)`"")
					if ($run.File.ClockStep -gt 0) { $extra += @("-ClockStep", $run.File.ClockStep.ToString([cultureinfo]::InvariantCulture)) }
					if ($step.LoadSave) { $extra += @("-LoadSave", "`"$($step.LoadSave)`"") }
					$run.StepSince = Get-Date
					$run.Child = Start-Child $extra $run.Out
				}
			}
			foreach ($run in @($running | Where-Object { -not $_.Child })) {
				$ok = @($run.Lines | Select-String -CaseSensitive '^\[TEST\] PASS (\S+) \(' | ForEach-Object { $_.Matches[0].Groups[1].Value } | Select-Object -Unique)
				$bad = @($run.Lines | Select-String -CaseSensitive '^\[TEST\] FAILED (\S+) \(' | ForEach-Object { $_.Matches[0].Groups[1].Value } | Select-Object -Unique)
				$fileFailures = @($bad)
				# A crash or a timeout of the process: the tests without a result count as failed
				$fileFailures += @($run.File.Tests | Where-Object { $ok -notcontains $_ -and $bad -notcontains $_ } | ForEach-Object { "$_ (no result, exit code $($run.Code))" })
				if ($run.Code -eq 0 -and $fileFailures.Count -gt 0) { $run.Code = 1 }
				if ($run.Code -ne 0 -and $fileFailures.Count -eq 0) { $fileFailures += "$($run.File.Name) (exit code $($run.Code))" }
				$done += 1
				$passed += $ok.Count
				$failures += $fileFailures
				$codes += $run.Code
				Write-Host ""
				Write-Host "== [$done/$($files.Count)] $($run.File.Name): $($ok.Count) passed, $($fileFailures.Count) failed, $([int]((Get-Date) - $run.Since).TotalSeconds) s"
				$run.Lines | Where-Object { $_ -notmatch '^(Engine|Data|Modpack|Package|Tests|Profile):|^Exit code: 0$|^Log: |^\[TEST\] (SUMMARY|Running)' -or $ShowLog } | ForEach-Object { Write-Host $_ }
				$folder = Join-Path $root $run.File.Name
				if ($run.Code -ne 0) { Write-Host "Log: $(Join-Path $folder 'log.txt')" }
				elseif ($temp -and -not $KeepProfile) { Remove-Profile $folder }
				$running = @($running | Where-Object { $_ -ne $run })
			}
			Start-Sleep -Milliseconds 200
		}
	} finally {
		# Only after Ctrl+C or an error: stop the engines of this run. Their scripts then end by themselves
		foreach ($run in $running) {
			$idFile = Join-Path (Join-Path $root $run.File.Name) "engine-id.txt"
			if (-not $run.Child -or $run.Child.HasExited -or -not (Test-Path $idFile)) { continue }
			$id, $ticks = (Get-Content $idFile -TotalCount 1).Split(' ')
			$proc = Get-Process -Id $id -ErrorAction SilentlyContinue
			if ($proc -and "$($proc.StartTime.Ticks)" -eq $ticks) { Stop-Process -Id $id -Force -Confirm:$false -ErrorAction SilentlyContinue }
		}
	}

	# Compile errors, then timeouts, then crashes, then failed tests
	$code = 0
	if ($failures.Count -gt 0) {
		$code = 1
		$crash = @($codes | Where-Object { $_ -notin 0, 1, 2, 3, 4 })
		if ($crash.Count -gt 0) { $code = $crash[0] }
		if ($codes -contains 3) { $code = 3 }
		if ($codes -contains 4) { $code = 4 }
	}
	Write-Host ""
	$failures | ForEach-Object { Write-Host "FAILED $_" }
	Write-Host "[TEST] SUMMARY passed=$passed failed=$($failures.Count) files=$($files.Count) seconds=$([int]((Get-Date) - $started).TotalSeconds) exit_code=$code"
	if ($temp -and -not $KeepProfile -and $code -eq 0) { Remove-Profile $root }
	return $code
}

# Deletes a profile folder, but not while a mod folder is still linked in it: Remove-Item can delete the files of the link target
function Remove-Profile([string]$folder) {
	$links = Get-ChildItem $folder -Recurse -Depth 3 -Force -ErrorAction SilentlyContinue | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }
	if (-not $links) { Remove-Item -Recurse -Force $folder -ErrorAction SilentlyContinue }
}

if (-not $OneGame -and -not $CompileOnly -and -not $NoTestMod -and -not $LoadSave) {
	$files = @(Get-TestFiles)
	if ($files.Count -gt 1 -or ($files.Count -eq 1 -and $files[0].Steps.Count -gt 1)) {
		exit (Invoke-TestFiles $files)
	}
	if ($files.Count -eq 1) { $Filter = $files[0].Steps[0].Filter; $ClockStep = $files[0].ClockStep }
}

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

if ($SyncClock) {
	$argList += "--sync-clock"
	if ($ClockStep -gt 0) { $argList += $ClockStep.ToString([cultureinfo]::InvariantCulture) }
	$argList += "--clock-stats"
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
$place = if ($CompileOnly) { $null } else { Wait-TestGamePlace }
$proc = Invoke-LowLoad {
	Start-Process -FilePath $Engine -ArgumentList $argList -WorkingDirectory $DataDir `
		-WindowStyle Hidden -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru
}
# Without an open handle, ExitCode stays empty after the process exits
$null = $proc.Handle
Set-Content (Join-Path $ProfileDir "engine-id.txt") "$($proc.Id) $($proc.StartTime.Ticks)"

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
if ($place) { $place.ReleaseMutex() }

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
	$lines | Where-Object { $_ -match '^\[TEST\]|^\[CLOCK\] (mode|STUCK)|ERROR|Error \(|\.as:$|^ Compiling |Script Exception|Failed to build|Unhandled exception|Exception code|^\s+#\d+ |compile errors' } |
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
