// Planets tab, "Production" mode: production numbers of 10 and more must be shown
// in full, not cut to "1...". Run it with: .\tools\run-tests.ps1 -Filter "planets_tab.*"
// The client part (open the Planets tab in production mode) is in
// Tests/scripts/client/test_camera.as and only runs when the filter names "planets_tab".
import tile_resources;

uint ptStep = 0;
double ptStepAt = 0.0;

bool test_production_numbers(double elapsed) {
	if(playerEmpire.planetCount == 0) {
		if(elapsed > 5.0) {
			testFail("player owns no planet");
			return true;
		}
		return false;
	}
	Planet@ home = playerEmpire.planetList[0];
	double inStep = elapsed - ptStepAt;
	switch(ptStep) {
		case 0:
			// Values with two and more digits, with and without decimals
			home.modResource(TR_Research, 12.5);
			home.modResource(TR_Energy, 24.0);
			home.modResource(TR_Influence, 3.5);
			home.modLaborIncome(18.0 / 60.0);
			testFocusCamera(home, home.radius * 8.0);
			ptStep = 1;
			ptStepAt = elapsed;
		break;
		case 1:
			if(inStep < 3.0)
				return false;
			testCheck(home.getResourceProduction(TR_Research) >= 12.5, "research production is at least 12.5");
			testScreenshot("planets_tab_production");
			ptStep = 2;
			ptStepAt = elapsed;
		break;
		case 2:
			return inStep >= 1.0;
	}
	return false;
}
