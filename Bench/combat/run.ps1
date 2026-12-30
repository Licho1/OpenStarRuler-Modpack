# Runs combat bench games without a window, at most -Max at a time (4 in all worktrees together), at Idle priority on half of the processors.
#   natural games (5 AIs, 45 game minutes):  run.ps1 -Arm base -Count 3 [-Aggressive]
#   late games (the same, 110 game minutes):  run.ps1 -Arm base -Count 3 -Late -AiLog -Timeout 3600
#   staged fights (1 AI against a human stand-in, about one minute):  run.ps1 -Arm base -Count 3 -Scenario piecemeal,fortress
# -Behavior sets the AI option of the game setup for the staged fights
# -Difficulty sets the difficulty of the AI: 0 Easy, 1 Normal, 2 Hard
# -Engine sets the exe of the headless engine. Use the same one for both sides of a comparison
# -AiLog adds the messages of the AI about war, relations, military and fleets
# The scenarios save and save_defend also load their save in a second run (scenarios loaded and loaded_defend), with the mod in -LoadModpackDir if it is set
# Raw output: C:\temp\osr-combat\<run>. The [CB] and [SC] lines go to .cache\combat\<natural|scenario>\<run>.txt
param([string]$Arm = 'base', [int]$Count = 3, [int]$First = 1, [int]$Max = 4, [int]$Timeout = 1200,
	[string[]]$Scenario = @(), [switch]$Aggressive, [ValidateSet('Aggressive','Default','Passive')][string]$Behavior = 'Aggressive', [string]$ModpackDir = '', [switch]$AiLog, [switch]$Late,
	[ValidateRange(0,3)][int]$Difficulty = 2, [string]$LoadModpackDir = '', [string]$Engine = '')
$repo = (Resolve-Path "$PSScriptRoot\..\..").Path
if (-not $ModpackDir) { $ModpackDir = "$repo\OpenSR" }
$Scenario = @($Scenario | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
(Get-Process -Id $PID).PriorityClass = 'Idle'
# A copy of the test mod with the wanted game settings
# One process can call this script several times
$id = "$PID-$(Get-Date -Format HHmmssfff)"
$tests = "C:\temp\osr-combat\src-$id"
Copy-Item -Recurse "$PSScriptRoot\tests" $tests
$file = "$tests\scripts\shared\settings\game_settings.as"
$text = Get-Content -Raw $file
if ($Scenario.Count) { $text = $text.Replace('STAGED = false', 'STAGED = true') }
if ($Behavior -ne 'Aggressive') { $text = $text.Replace('STAGED_FLAGS = AIF_Aggressive', $(if ($Behavior -eq 'Passive') { 'STAGED_FLAGS = AIF_Passive' } else { 'STAGED_FLAGS = 0' })) }
if ($Difficulty -ne 2) { $text = $text.Replace('difficulty = 2', "difficulty = $Difficulty") }
if ($Aggressive) { $text = $text.Replace('AI_FLAGS = 0', 'AI_FLAGS = AIF_Aggressive') }
[IO.File]::WriteAllText($file, $text)
# A copy of the mod whose AI prints its war decisions
function Add-AiLog([string]$dir, [string]$name) {
	$mod = "C:\temp\osr-combat\$name-$id"
	Copy-Item -Recurse $dir $mod
	$file = "$mod\scripts\server\empire_ai\weasel\WeaselAI.as"
	$text = [IO.File]::ReadAllText($file)
	$text = $text.Replace("`t`tlogCritical();", "`t`tlogCritical(); log(war); log(relations); log(military); log(fleets);$(if ($Late) { ' log(research); log(energy); log(diplomacy); log(budget); log(development);' })")
	[IO.File]::WriteAllText($file, $text)
	$file = "$mod\scripts\server\empire_ai\weasel\War.as"
	$text = [IO.File]::ReadAllText($file)
	$text = $text.Replace("if(shouldRetreat) {", "if(shouldRetreat) {`n`t`t`t`t`tai.print(`"BATTLE: retreat, supplies `"+miss.fleet.supplies+`" fleet `"+miss.fleet.fleetHealth+`" flagship `"+miss.fleet.flagshipHealth+`" ours `"+int(ourStrength/1000)+`" theirs `"+int(enemyStrength/1000), miss.fleet.obj);")
	[IO.File]::WriteAllText($file, $text)
	if ($Late) {
		# Every 15 minutes: the resources that planets have waited for longer than 10 minutes to reach their next level
		$file = "$mod\scripts\server\empire_ai\weasel\Resources.as"
		$text = [IO.File]::ReadAllText($file)
		$text = $text.Replace("`tuint checkIdx = 0;", "`tdouble nextMissing = 900.0;`n`tuint checkIdx = 0;")
		$text = $text.Replace("`t`t//Do a check to make sure our resource export setup is still correct", "`t`tif(gameTime > nextMissing) {`n`t`t`tnextMissing += 900.0;`n`t`t`tfor(uint i = 0, cnt = requested.length; i < cnt; ++i) {`n`t`t`t`tauto@ req = requested[i];`n`t`t`t`tif(req.obj !is null && req.forLevel && !req.beingMet && gameTime > req.idleSince + 600.0)`n`t`t`t`t`tai.print(`"MISSING: `"+req.spec.dump()+`" level `"+(req.obj.hasSurfaceComponent ? int(req.obj.level) : -1)+`" colonizing `"+req.isColonizing, req.obj);`n`t`t`t}`n`t`t}`n`t`t//Do a check to make sure our resource export setup is still correct")
		[IO.File]::WriteAllText($file, $text)
	}
	return $mod
}
if ($AiLog) {
	$ModpackDir = Add-AiLog $ModpackDir 'mod'
	if ($LoadModpackDir) { $LoadModpackDir = Add-AiLog $LoadModpackDir 'modload' }
}
if (-not $LoadModpackDir) { $LoadModpackDir = $ModpackDir }
$jobs = foreach ($n in $First..($First + $Count - 1)) {
	if ($Scenario.Count) { foreach ($sc in $Scenario) { [pscustomobject]@{ Kind = $sc; Run = "$Arm-$n"; Filter = "staged.$sc" } } }
	elseif ($Late) { [pscustomobject]@{ Kind = 'late'; Run = "$Arm-$n"; Filter = 'late.*' } }
	else { [pscustomobject]@{ Kind = 'natural'; Run = "$Arm-$n"; Filter = 'combat.*' } }
}
$jobs | ForEach-Object -ThrottleLimit $Max -Parallel {
	$p = "C:\temp\osr-combat\$($_.Kind)-$($_.Run)"
	New-Item -ItemType Directory -Force $p | Out-Null
	$steps = @(@{ Kind = $_.Kind; Filter = $_.Filter; Mod = $using:ModpackDir; Save = '' })
	if ($_.Kind -like 'save*') { $steps += @{ Kind = $_.Kind.Replace('save', 'loaded'); Filter = 'staged.loaded'; Mod = $using:LoadModpackDir; Save = 'staged' } }
	foreach ($step in $steps) {
		& pwsh -NoProfile -File "$using:repo\tools\run-tests.ps1" -ModpackDir $step.Mod -TestsDir $using:tests -LoadSave $step.Save -SyncClock -Engine $using:Engine `
			-Filter $step.Filter -ProfileDir $p -KeepProfile -TestTimeout ($using:Timeout - 20) -Timeout $using:Timeout *> "$p\runner.txt"
		$code = $LASTEXITCODE
		$out = "$using:repo\.cache\combat\$($step.Kind)"
		New-Item -ItemType Directory -Force $out | Out-Null
		Copy-Item "$p\stdout.txt" "$p\stdout-$($step.Kind).txt"
		Select-String -Path "$p\stdout.txt" -Pattern '\[(CB|SC|LATE|CLOCK)\]| AI\] |TEST\].*(FAIL|xception)' -Raw | Set-Content "$out\$($_.Run).txt"
		"$($step.Kind) $($_.Run) exit=$code"
	}
}
