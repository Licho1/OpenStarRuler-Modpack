# Runs a harness script together with the decision files of the mod. Example: run.ps1 decisions
param([string]$Script = 'decisions', [string]$Function = 'main', [string]$ModDir)
$repo = (Resolve-Path "$PSScriptRoot\..\..").Path
if(!$ModDir) { $ModDir = "$repo\OpenSR" }
$exe = "$repo\.cache\harness\harness.exe"
if(!(Test-Path $exe) -or (Get-Item $exe).LastWriteTime -lt (Get-Item "$PSScriptRoot\host.cpp").LastWriteTime) {
	& "$PSScriptRoot\build.ps1" | Out-Host
	if($LASTEXITCODE) { exit 2 }
}
$ai = "$ModDir\scripts\server\empire_ai\weasel"
& $exe $Function "$PSScriptRoot\stubs.as" "$ai\CombatRules.as" "$ai\BattleJudge.as" "$ai\CaptureTeam.as" "$PSScriptRoot\$Script.as"
exit $LASTEXITCODE
