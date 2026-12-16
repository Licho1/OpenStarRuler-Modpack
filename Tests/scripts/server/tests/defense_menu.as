// Right-click menu of an own planet offers "Start using defense" when the planet
// is not selected. Run it with: .\tools\run-tests.ps1 -Filter "defense_menu.*"
// The client part (clear the selection, open the menu, check its options) is in
// Tests/scripts/client/test_camera.as and only runs when the filter names "defense_menu".

uint defStep = 0;
double defStepAt = 0.0;

bool test_own_planet(double elapsed) {
	if(playerEmpire.planetCount == 0) {
		if(elapsed > 5.0) {
			testFail("player owns no planet");
			return true;
		}
		return false;
	}
	Planet@ home = playerEmpire.planetList[0];
	double inStep = elapsed - defStepAt;
	switch(defStep) {
		case 0:
			testFocusCamera(home, home.radius * 14.0);
			defStep = 1;
			defStepAt = elapsed;
		break;
		case 1:
			if(inStep < 2.0)
				return false;
			testScreenshot("defense_menu_own_planet");
			defStep = 2;
			defStepAt = elapsed;
		break;
		case 2:
			return inStep >= 1.0;
	}
	return false;
}
