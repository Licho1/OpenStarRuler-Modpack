// Saves the game when a staged scenario asks for it with testFocusCamera(). Only the client can save.
// Not in tick(): saving waits until all ticks are finished.

void draw() {
	if(!isTestRun)
		return;
	double distance = 0;
	Object@ obj = testTakeCameraFocus(distance);
	if(obj is null)
		return;
	bool saved = saveGame(path_join(baseProfile["saves"], "staged.sr2"));
	testLog("[SC] SAVED "+(saved ? "yes" : "no"));
}
