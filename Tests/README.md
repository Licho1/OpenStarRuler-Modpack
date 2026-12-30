# OpenSR Tests

Script tests for the OpenSR Modpack. This folder is a separate mod ("OpenSR Tests",
derives from "OpenSR Modpack"). It is not part of the gameplay mod in `OpenSR/`, and
the gameplay mod does not need it.

The tests need an engine with headless test support (Licho1/OpenStarRuler, branch
`feature/headless-testing`). A build is in `C:\work\OpenStarRuler\headless-bin\win64`.
With that engine nothing becomes visible: the game window is created hidden, and
there is no sound, Steam, autosave or mouse capture.

## Run

From the repository root (any Modpack worktree):

```powershell
.\tools\run-tests.ps1                      # all tests
.\tools\run-tests.ps1 -Filter movement     # tests whose name contains "movement"
.\tools\run-tests.ps1 -Filter "smoke.*"    # wildcards, comma separated
.\tools\run-tests.ps1 -CompileOnly         # only compile all scripts (about 3 s)
.\tools\run-tests.ps1 -CompileOnly -NoTestMod   # compile the Modpack without the tests
```

Every test file runs in its own new game, in its own process. Two games run at the same time;
`-Jobs <n>` changes that. Games have Idle priority and use only half of the logical processors, and at most 4 of them run
in all worktrees together; the next one waits for a free place (`tools/low-load.ps1`). The last lines of the output list the failed tests of all files. A test
without a result, because its game crashed or ran too long, counts as failed.

`-OneGame` runs all matching tests in one game, in file and function order. Use it to look at how
tests of different files disturb each other. Tests with a client part (see below) fail or do nothing
there unless the filter contains their file name.

Each run uses a new profile folder in `%TEMP%` (settings, log, script cache), so runs
from different worktrees can run at the same time and `Documents\My Games\Star Ruler 2`
is not touched. The script links `OpenSR\` and `Tests\` of this repository into that
profile; `<Data>\mods` is not used.

Exit codes: 0 passed, 1 a test failed, 2 no test matched the filter, 3 timeout,
4 script compile errors, 5 a window became visible (`-CheckWindows`), other values
are engine crashes (the log path is printed; a crash prints a native stack trace).

To test the built Workshop mod (`dist/LichosEdition` on top of the Workshop version of the
Modpack) instead of `OpenSR/`, use `.\tools\test-mod.ps1` with the same options. It calls this
runner with `-ModpackDir <parent Modpack> -PackageDir <built mod>`; see `Mod/README.md`.

`-SyncClock` makes the result independent of the load of the PC: the game clock waits until the AI, the objects and the
projectiles are done with the current time. A busy PC then only makes the tests slower. Tests at speed 20 or 30 can take
longer than without it, so one test may run for 300 real seconds.
The clock moves in steps of 1/16 second. A test file that measures shorter times sets its own step with a line
`// @clock-step <seconds>` (example: `autobuy.as`), and `-ClockStep <seconds>` sets it for all files.
It needs an engine with `--sync-clock` (Licho1/OpenStarRuler, branch `feature/sync-clock`).

Useful options: `-ShowLog` (full engine output), `-KeepProfile`, `-CheckWindows`,
`-TestTimeout <s>`, `-Timeout <s>` (for one game), `-ModpackDir`, `-TestsDir`, `-DataDir`, `-Engine`.

## Write a test

Put a `.as` file in `Tests/scripts/server/tests/`. It is a normal server script module
(module name `tests.<file>`), so it can `import` anything server scripts can.
Every global function whose name starts with `test_` is a test. The test name is
`<file>.<function without test_>`.

Two forms:

```angelscript
// Runs once, after the new game has started.
void test_galaxy_generated() {
	testCheck(systemCount > 0, "galaxy has systems");
}

// Runs every frame until it returns true. 'elapsed' is game time since the test began.
bool test_ship_arrives(double elapsed) {
	if(elapsed > 60.0) {
		testFail("ship did not arrive");
		return true;
	}
	return ship.position.distanceTo(target) < 20.0;
}
```

Available functions (only in the test engine; do not use them in `OpenSR/`):

- `testCheck(bool condition, const string& message)`: records a failure if false. The test continues.
- `testFail(const string& message)`: records a failure.
- `testLog(const string& message)`: prints a line to the output.
- `isTestRun`, `isHeadless`, `testFilter`: read-only globals.
- `testScreenshot(const string& name)`: saves the screen (1280x720, with the GUI) as
  `<name>.png` after the next rendered frame. The runner puts the images in
  `.test-output/screenshots/` of the repository (option `-ScreenshotDir`). Use them in PRs.
- `testFocusCamera(Object@ obj, double distance = 0)`: moves the galaxy camera to `obj`.
  `distance > 0` also sets the camera distance (for example `planet.radius * 8`).
  The camera moves over a few frames: wait about 2 seconds of game time before
  `testScreenshot`. The camera goes to the object's position at that moment; it does
  not follow a moving object.

The client part of these helpers is `Tests/scripts/client/test_camera.as`.

Notes:

- The game is a quick-start game with default settings (one galaxy, AI empires).
- The tests of one file run one after another in the same game, in function order. Other files
  run in other games. See "Independent tests" below.
- A test that needs a known budget, energy or labor calls `takeEmpireState()` and
  `restoreEmpireState()` from `Tests/scripts/server/empire_state.as`.
- A test that puts objects into a system uses `Tests/scripts/server/scene.as`:
  `removeForeignForces(region)` destroys the ships and stations of others there, for example
  Remnants that would shoot, and `findFreePlace(region, awayFrom, distance)` gives a point with
  nothing near it.
- Game time follows real time multiplied by `gameSpeed`. To wait for something, raise
  `gameSpeed` and check a condition with a game-time limit, not a fixed number of frames.
  Set `gameSpeed` back to 1 at the end.
- Only the client can save a game. `tests/autoexplore_save.as` and `client/test_save.as` show how to
  test a saved game: the lines `// @run <test>` and `// @run <test> -LoadSave <name>` at the top of
  the file start one game after another with the same profile folder.
- A script exception fails the test and prints the exception and line.
- Test functions run on the main thread while the game simulation runs on other threads.

## Independent tests

A test must give the same result alone, after the other tests of its file, and on every map.

- Put tests that need the same kind of start into one file. A test that needs an untouched game
  gets its own file.
- A test sets up what it needs and checks that it is there: budget, labor, supports, a free system.
  Do not expect that an earlier test made it, and do not expect that it is still the start of the game.
- At the end, also after a failure, a test removes its objects and sets `gameSpeed`, relations,
  budget and labor back.
- The map, the AI empires and the anomalies are different in every game. A test makes the
  objects that it needs, or it searches for a place that fits and does not take the first one.
- The simulation goes on while a test function runs. Objects can move, become visible or be destroyed
  between two lines of the test.
- A failure message says what the test saw: the distance, the name of the other object, the state of
  the queue. A rare failure can not be explained from "not found" alone.
- A scout on Auto-explore has more to do than new systems: it scans anomalies that the empire knows
  (one scan takes 60 to 360 game seconds) and searches nebulas. `finishOtherWork()` in
  `tests/autoexplore.as` ends all of that except one anomaly.
- In the first moments of a game the ships of the map have no region yet, so a test that looks for
  a system without enemies waits until `gameTime` is 5.
- Support ships without a flagship live for only 180 game seconds. A test that needs one for longer
  makes a new one.
- A test has to finish well within 120 real seconds on a busy PC. When it only waits for game time
  to pass, raise `gameSpeed`.
- The client has only one camera request at a time (`testFocusCamera`). The client part of a GUI test
  runs when the filter contains the name of its file, so two GUI tests never run in the same game.
