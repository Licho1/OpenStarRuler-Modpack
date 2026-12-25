# Builds the harness from the AngelScript library of the engine sources. Output: .cache\harness\harness.exe
param([string]$EngineSource = 'C:\work\OpenStarRuler\wt\headless-engine\source')
$repo = (Resolve-Path "$PSScriptRoot\..\..").Path
$out = "$repo\.cache\harness"
New-Item -ItemType Directory -Force $out | Out-Null
$vs = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -property installationPath
$cl = "cl /nologo /EHsc /O2 /MT /std:c++17 /I`"$EngineSource\angelscript\include`" /I`"$EngineSource\as_addons\include`" /Fo`"$out\\`" /Fe`"$out\harness.exe`" `"$PSScriptRoot\host.cpp`" /link /LIBPATH:`"$EngineSource\lib\win64`" angelscript64.lib as_addons64.lib user32.lib"
[IO.File]::WriteAllText("$out\build.cmd", "@call `"$vs\VC\Auxiliary\Build\vcvars64.bat`" >nul`r`n@$cl`r`n")
& cmd /c "$out\build.cmd"
exit $LASTEXITCODE
