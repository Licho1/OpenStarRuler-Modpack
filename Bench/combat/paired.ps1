# Fights on the same map with the same fleets for every version of the AI:
#   paired.ps1 -Arms "m=C:\old\OpenSR","st=C:\new\OpenSR" -Scenario multi_one,multi_two -First 1 -Count 5 -Engine <headless exe>
# The first version plays until all fleets are there, before the war. The game is saved then, and every version continues it.
# Results go to .cache/combat/<scenario>/<version>-<number>.txt, read them with multi.py. -Max: games at once
param([string[]]$Arms, [string[]]$Scenario, [int]$First = 1, [int]$Count = 1, [ValidateRange(0,3)][int]$Difficulty = 2, [string]$Engine = '', [int]$Timeout = 900, [ValidateRange(1,4)][int]$Max = 2)
$repo = (Resolve-Path "$PSScriptRoot\..\..").Path
$Scenario = @($Scenario | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
$Arms = @($Arms | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
. "$repo\tools\low-load.ps1"
Set-LowLoad
$work = "C:\temp\osr-combat\paired-$PID"
New-Item -ItemType Directory -Force $work | Out-Null
$tests = "$work\tests"
Copy-Item -Recurse "$PSScriptRoot\tests" $tests
$file = "$tests\scripts\shared\settings\game_settings.as"
$text = [IO.File]::ReadAllText($file).Replace('STAGED = false', 'STAGED = true').Replace('difficulty = 2', "difficulty = $Difficulty")
[IO.File]::WriteAllText($file, $text)
$mods = foreach ($arm in $Arms) {
	$name, $dir = $arm -split '=', 2
	$mod = "$work\mod-$name"
	Copy-Item -Recurse $dir $mod
	$file = "$mod\scripts\server\empire_ai\weasel\WeaselAI.as"
	$text = [IO.File]::ReadAllText($file).Replace("`t`tlogCritical();", "`t`tlogCritical(); log(war); log(relations); log(military); log(fleets);")
	[IO.File]::WriteAllText($file, $text)
	[pscustomobject]@{ Name = $name; Mod = $mod }
}
foreach ($n in $First..($First + $Count - 1)) { foreach ($sc in $Scenario) {
	$start = "$work\start"
	if (Test-Path $start) { Remove-Item -Recurse -Force $start }
	New-Item -ItemType Directory -Force $start | Out-Null
	& pwsh -NoProfile -File "$repo\tools\run-tests.ps1" -ModpackDir $mods[0].Mod -TestsDir $tests -SyncClock -Engine $Engine -Filter "staged.save_$sc" -ProfileDir $start -KeepProfile `
		-TestTimeout 280 -Timeout 300 *> "$work\save.txt"
	if (-not (Get-ChildItem -Recurse $start -Filter 'staged.sr2')) { "$sc $n no save"; Copy-Item "$start\stdout.txt" "$work\nosave-$sc-$n.txt"; continue }
	$mods | ForEach-Object -ThrottleLimit $Max -Parallel {
		$p = "$using:work\play-$($_.Name)"
		if (Test-Path $p) { Remove-Item -Recurse -Force $p }
		Copy-Item -Recurse $using:start $p
		& pwsh -NoProfile -File "$using:repo\tools\run-tests.ps1" -ModpackDir $_.Mod -TestsDir $using:tests -LoadSave staged -SyncClock -Engine $using:Engine -Filter 'staged.multi_loaded' `
			-ProfileDir $p -KeepProfile -TestTimeout ($using:Timeout - 20) -Timeout $using:Timeout *> "$p\runner.txt"
		$code = $LASTEXITCODE
		$out = "$using:repo\.cache\combat\$using:sc"
		New-Item -ItemType Directory -Force $out | Out-Null
		Select-String -Path "$p\stdout.txt" -Pattern '\[(CB|SC|CLOCK)\]| AI\] |TEST\].*(FAIL|xception)' -Raw | Set-Content "$out\$($_.Name)-$using:n.txt"
		"$using:sc $($_.Name)-$using:n exit=$code"
	}
} }
Remove-Item -Recurse -Force $work
