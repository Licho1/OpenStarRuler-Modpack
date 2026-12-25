# Runs combat bench games without a window, at most -Max at a time, at low priority.
#   natural games (5 AIs, 45 game minutes):  run.ps1 -Arm base -Count 3 [-Aggressive]
#   staged fights (1 AI against a human stand-in, about one minute):  run.ps1 -Arm base -Count 3 -Scenario piecemeal,fortress
# -Behavior sets the AI option of the game setup for the staged fights
# -AiLog adds the messages of the AI about war, relations, military and fleets
# Raw output: C:\temp\osr-combat\<run>. The [CB] and [SC] lines go to .cache\combat\<natural|scenario>\<run>.txt
param([string]$Arm = 'base', [int]$Count = 3, [int]$First = 1, [int]$Max = 4, [int]$Timeout = 1200,
	[string[]]$Scenario = @(), [switch]$Aggressive, [ValidateSet('Aggressive','Default','Passive')][string]$Behavior = 'Aggressive', [string]$ModpackDir = '', [switch]$AiLog)
$repo = (Resolve-Path "$PSScriptRoot\..\..").Path
if (-not $ModpackDir) { $ModpackDir = "$repo\OpenSR" }
$Scenario = @($Scenario | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
(Get-Process -Id $PID).PriorityClass = 'BelowNormal'
# A copy of the test mod with the wanted game settings
$tests = "C:\temp\osr-combat\src-$PID"
Copy-Item -Recurse "$PSScriptRoot\tests" $tests
$file = "$tests\scripts\shared\settings\game_settings.as"
$text = Get-Content -Raw $file
if ($Scenario.Count) { $text = $text.Replace('STAGED = false', 'STAGED = true') }
if ($Behavior -ne 'Aggressive') { $text = $text.Replace('STAGED_FLAGS = AIF_Aggressive', $(if ($Behavior -eq 'Passive') { 'STAGED_FLAGS = AIF_Passive' } else { 'STAGED_FLAGS = 0' })) }
if ($Aggressive) { $text = $text.Replace('AI_FLAGS = 0', 'AI_FLAGS = AIF_Aggressive') }
[IO.File]::WriteAllText($file, $text)
if ($AiLog) {
	# A copy of the mod whose AI prints its war decisions
	$mod = "C:\temp\osr-combat\mod-$PID"
	Copy-Item -Recurse $ModpackDir $mod
	$ModpackDir = $mod
	$file = "$mod\scripts\server\empire_ai\weasel\WeaselAI.as"
	$text = [IO.File]::ReadAllText($file)
	$text = $text.Replace("`t`tlogCritical();", "`t`tlogCritical(); log(war); log(relations); log(military); log(fleets);")
	[IO.File]::WriteAllText($file, $text)
	$file = "$mod\scripts\server\empire_ai\weasel\War.as"
	$text = [IO.File]::ReadAllText($file)
	$text = $text.Replace("if(shouldRetreat) {", "if(shouldRetreat) {`n`t`t`t`t`tai.print(`"BATTLE: retreat, supplies `"+miss.fleet.supplies+`" fleet `"+miss.fleet.fleetHealth+`" flagship `"+miss.fleet.flagshipHealth+`" ours `"+int(ourStrength/1000)+`" theirs `"+int(enemyStrength/1000), miss.fleet.obj);")
	[IO.File]::WriteAllText($file, $text)
}
$jobs = foreach ($n in $First..($First + $Count - 1)) {
	if ($Scenario.Count) { foreach ($sc in $Scenario) { [pscustomobject]@{ Kind = $sc; Run = "$Arm-$n"; Filter = "staged.$sc" } } }
	else { [pscustomobject]@{ Kind = 'natural'; Run = "$Arm-$n"; Filter = 'combat.*' } }
}
$jobs | ForEach-Object -ThrottleLimit $Max -Parallel {
	$p = "C:\temp\osr-combat\$($_.Kind)-$($_.Run)"
	New-Item -ItemType Directory -Force $p | Out-Null
	& pwsh -NoProfile -File "$using:repo\tools\run-tests.ps1" -ModpackDir $using:ModpackDir -TestsDir $using:tests `
		-Filter $_.Filter -ProfileDir $p -KeepProfile -TestTimeout ($using:Timeout - 20) -Timeout $using:Timeout *> "$p\runner.txt"
	$code = $LASTEXITCODE
	$out = "$using:repo\.cache\combat\$($_.Kind)"
	New-Item -ItemType Directory -Force $out | Out-Null
	Select-String -Path "$p\stdout.txt" -Pattern '\[(CB|SC)\]| AI\] |TEST\].*(FAIL|xception)' -Raw | Set-Content "$out\$($_.Run).txt"
	"$($_.Kind) $($_.Run) exit=$code"
}
