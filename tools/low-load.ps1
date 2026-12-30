# Keeps the PC usable while test games run. tools/run-tests.ps1 and Bench/harness/run.ps1 use it, so all tests and benchmarks have these limits.

# At most this many test games at the same time, over all worktrees together
$maxTestGames = 4

# Runs $block with Idle priority on the last half of the logical processors. Processes that it starts inherit both.
# On a Ryzen with two chiplets this half is one chiplet: the user keeps the other one with its cores and its L3 cache.
# Afterwards this process has its old priority and processors again, because it can be the PowerShell window of the user.
function Invoke-LowLoad([scriptblock]$block) {
	$me = Get-Process -Id $PID
	$oldPriority = $me.PriorityClass
	$oldProcessors = $me.ProcessorAffinity
	$all = [Math]::Min([Environment]::ProcessorCount, 62)
	$count = [Math]::Max(1, [Math]::Floor($all / 2))
	$half = ((1L -shl $count) - 1) -shl ($all - $count)
	# A caller that has fewer processors keeps them
	$processors = [long]$oldProcessors -band $half
	try {
		$me.PriorityClass = 'Idle'
		if ($processors -ne 0) { $me.ProcessorAffinity = [IntPtr]$processors }
		& $block
	} finally {
		$me.ProcessorAffinity = $oldProcessors
		$me.PriorityClass = $oldPriority
	}
}

# Waits until fewer than $maxTestGames games run, and returns the place as a mutex. Give it back with ReleaseMutex().
# Windows frees the place when the process that holds it ends in any other way.
function Wait-TestGamePlace {
	$places = 1..$maxTestGames | ForEach-Object { [Threading.Mutex]::new($false, "Local\OpenStarRulerTestGame$_") }
	$told = $false
	while ($true) {
		foreach ($place in $places) {
			try { $free = $place.WaitOne(0) } catch [Threading.AbandonedMutexException] { $free = $true }
			if ($free) { return $place }
		}
		if (-not $told) { Write-Host "Waiting: $maxTestGames test games are running already."; $told = $true }
		Start-Sleep -Milliseconds 500
	}
}
