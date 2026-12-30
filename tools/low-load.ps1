# Keeps the PC usable while games run: Set-LowLoad gives this process Idle priority and the last half of the logical
# processors. On a Ryzen with two chiplets this is one chiplet, so the user keeps the other one with its cores and its L3 cache.
# Processes that it starts afterwards inherit both. A process that already has fewer processors keeps them.
function Set-LowLoad {
	$me = Get-Process -Id $PID
	$me.PriorityClass = 'Idle'
	$all = [Math]::Min([Environment]::ProcessorCount, 62)
	$count = [Math]::Max(2, [Math]::Floor($all / 4) * 2)
	if ($all -le $count) { return }
	$mask = ((1L -shl $count) - 1) -shl ($all - $count)
	$allowed = [long]$me.ProcessorAffinity -band $mask
	if ($allowed -ne 0) { $me.ProcessorAffinity = [IntPtr]$allowed }
}
