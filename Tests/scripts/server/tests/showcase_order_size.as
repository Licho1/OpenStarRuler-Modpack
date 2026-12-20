// Screenshot for the Steam Workshop page: build list of the homeworld with the dialog
// that orders a flagship in another size. It only makes a picture. Run it with:
//   .\tools\run-tests.ps1 -Filter "showcase_order_size.*"
// The client part (open the planet and the dialog) is in
// Tests/scripts/client/test_order_size.as and only runs when the filter names
// "showcase_order_size".

uint osStep = 0;
double osStepAt = 0.0;

bool test_dialog(double elapsed) {
	if(testFilter.findFirst("showcase_order_size") < 0)
		return true;
	Planet@ home = playerEmpire.planetCount == 0 ? null : playerEmpire.planetList[0];
	if(home is null || !home.canBuildShips) {
		if(elapsed > 30.0) {
			testFail("no planet that can build ships");
			return true;
		}
		return false;
	}
	double inStep = elapsed - osStepAt;
	switch(osStep) {
		case 0:
			playerEmpire.addBonusBudget(3000);
			home.buildFlagshipSized(playerEmpire.getDesign("Dreadnaught"), 120);
			home.buildFlagship(playerEmpire.getDesign("Scout"));
			testFocusCamera(home, home.radius * 8.0);
			osStep = 1;
			osStepAt = elapsed;
		break;
		case 1:
			if(inStep < 6.0)
				return false;
			testScreenshot("showcase_order_size");
			osStep = 2;
			osStepAt = elapsed;
		break;
		case 2:
			return inStep >= 1.0;
	}
	return false;
}
