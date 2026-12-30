// Saves the game when a test asks for it with testFocusCamera(). Works for the test files that are listed here, each has its own
// name for the save. Only the client can save, and not in tick(): saving waits until all ticks are finished.

const array<string> SAVE_TESTS = {"autoexplore_save", "ai_last_seen", "ai_planned_defences", "ai_speed"};
const array<string> SAVE_NAMES = {"autoexplore", "ai_last_seen", "ai_planned_defences", "ai_speed"};

void draw() {
	if(!isTestRun)
		return;
	int index = -1;
	for(uint i = 0, cnt = SAVE_TESTS.length; i < cnt; ++i) {
		if(testFilter.findFirst(SAVE_TESTS[i]) >= 0)
			index = i;
	}
	if(index < 0)
		return;
	double distance = 0;
	Object@ obj = testTakeCameraFocus(distance);
	if(obj is null)
		return;
	testCheck(saveGame(path_join(baseProfile["saves"], SAVE_NAMES[index] + ".sr2")), "the game is saved");
}
