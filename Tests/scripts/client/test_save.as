// Saves the game as "autoexplore" when tests/autoexplore_save.as asks for it with
// testFocusCamera(). Only the client can save, and not in tick(): saving waits until
// all ticks are finished.

void draw() {
	if(!isTestRun || testFilter.findFirst("autoexplore_save") < 0)
		return;
	double distance = 0;
	Object@ obj = testTakeCameraFocus(distance);
	if(obj is null)
		return;
	testCheck(saveGame(path_join(baseProfile["saves"], "autoexplore.sr2")), "the game is saved");
}
