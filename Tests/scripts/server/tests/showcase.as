// Screenshots for the Steam Workshop page. They only make pictures.
// Run them with: .\tools\run-tests.ps1 -Filter "showcase.*"
// (or .\tools\test-mod.ps1 -Filter "showcase.*").
// The client part (select the object, open the station menu) is in
// Tests/scripts/client/test_camera.as and only runs when the filter names "showcase".
import object_creation;
import cargo;
import Asteroid@ createAsteroid(const vec3d&, Region@ region = null, bool delay = false) from "objects.Asteroid";

uint showStep = 0;
double showStepAt = 0.0;
Ship@ showTractor;
Object@ showCargo;

void showNext(double elapsed) {
	showStep += 1;
	showStepAt = elapsed;
}

// Homeworld selected, station build menu opened next to it
bool test_station_menu(double elapsed) {
	if(playerEmpire.planetCount == 0) {
		if(elapsed > 5.0) {
			testFail("player owns no planet");
			return true;
		}
		return false;
	}
	Planet@ home = playerEmpire.planetList[0];
	double inStep = elapsed - showStepAt;
	switch(showStep) {
		case 0:
			// A new homeworld can not build orbitals yet in the first seconds of the game
			home.canBuildOrbitals = true;
			testFocusCamera(home, home.radius * 14.0);
			showNext(elapsed);
		break;
		case 1:
			if(inStep < 4.0)
				return false;
			testScreenshot("showcase_station_menu");
			showNext(elapsed);
		break;
		case 2:
			if(inStep < 1.0)
				return false;
			showStep = 0;
			showStepAt = elapsed;
			return true;
	}
	return false;
}

// A selected tractor ship tows an asteroid; the info bar shows the Auto-collect button
bool test_tractor_towing(double elapsed) {
	double inStep = elapsed - showStepAt;
	switch(showStep) {
		case 0: {
			Planet@ home = playerEmpire.planetList[0];
			const Design@ dsg = playerEmpire.getDesign("Tractor");
			if(dsg is null) {
				testFail("player has no Tractor design");
				return true;
			}
			vec3d dir = (home.position - home.region.position).normalized();
			vec3d start = home.position + dir * 1600.0;
			@showTractor = createShip(start, dsg, playerEmpire, free=true);
			// An asteroid without cargo or resources removes itself, so give it ore
			Asteroid@ roid = createAsteroid(start + vec3d(40, 0, 40), home.region);
			auto@ ore = getCargoType("Ore");
			if(ore !is null)
				roid.addCargo(ore.id, 1000.0);
			@showCargo = roid;
			showNext(elapsed);
		} break;
		case 1:
			// A new ship has its abilities after its first ticks
			if(inStep < 1.0)
				return false;
			showTractor.addTowOrder(showCargo, playerEmpire.planetList[0].position);
			gameSpeed = 3.0;
			showNext(elapsed);
		break;
		case 2:
			// Wait until the beam holds the asteroid and the ship is on its way
			if(inStep < 30.0)
				return false;
			gameSpeed = 1.0;
			testFocusCamera(showTractor, 90.0);
			showNext(elapsed);
		break;
		case 3:
			if(inStep < 2.5)
				return false;
			testScreenshot("showcase_tractor_towing");
			showNext(elapsed);
		break;
		case 4:
			if(inStep < 1.0)
				return false;
			showStep = 0;
			showStepAt = elapsed;
			return true;
	}
	return false;
}