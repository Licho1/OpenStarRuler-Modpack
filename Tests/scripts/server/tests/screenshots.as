// Saves a screenshot of the player's homeworld. Shows how to use
// testFocusCamera() and testScreenshot().

bool focused = false;

bool test_homeworld_screenshot(double elapsed) {
	if(playerEmpire.planetCount == 0) {
		if(elapsed > 5.0) {
			testFail("player owns no planet");
			return true;
		}
		return false;
	}

	Planet@ home = playerEmpire.planetList[0];
	if(!focused) {
		// Camera at 8 planet radii from the homeworld
		testFocusCamera(home, home.radius * 8.0);
		focused = true;
		return false;
	}
	// Give the camera time to move before the picture
	if(elapsed < 3.0)
		return false;
	testScreenshot("homeworld");
	return true;
}
