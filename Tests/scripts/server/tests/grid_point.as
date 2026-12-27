// The point under the cursor in the galaxy view (gui/navigation/elevation.as): build menu, move
// orders and "Tow to..." go to the clicked point, everywhere on the screen and in every system.
// Run it with: .\tools\run-tests.ps1 -Filter "grid_point.*"
// The clicks and the checks are in Tests/scripts/client/test_grid_point.as. This part makes the
// ships and waits for the client part.
import object_creation;
import resources;
import tests.tractor_tow;

const double CLIENT_DONE = 1.01;

double startedAt = -1;
Ship@ mover;
Object@ roid;

//Starts a view of the client part and waits until it is finished
bool runView(double elapsed, Object@ obj, int view) {
	if(startedAt < 0) {
		gameSpeed = 1.0;
		testFocusCamera(obj, 900.0 + double(view) * 0.01);
		startedAt = elapsed;
		return false;
	}
	if(abs(gameSpeed - CLIENT_DONE) >= 0.001) {
		if(elapsed < startedAt + 60.0)
			return false;
		testFail("the client part did not finish");
	}
	startedAt = -1;
	gameSpeed = 1.0;
	return true;
}

//On the other side of the star than the homeworld, so no planet is near
vec3d getFreePlace(double distance) {
	Region@ reg = getHome().region;
	return reg.position - (getHome().position - reg.position).normalized() * distance;
}

bool test_points(double elapsed) {
	if(elapsed < 3.0)
		return false;
	return runView(elapsed, getHome().region.stars[0], 1);
}

//Pixels all over the screen with the camera at every system of the galaxy
bool test_every_system(double elapsed) {
	return runView(elapsed, getHome().region.stars[0], 5);
}

//The same at the highest system, with a height that the grid of the engine rounds up
bool test_rounded_height(double elapsed) {
	return runView(elapsed, getHome().region.stars[0], 6);
}

//Lines that start under the plane and go down
bool test_under_the_plane(double elapsed) {
	return runView(elapsed, getHome().region.stars[0], 7);
}

//Lines to the sky have no point, so a click or a zoom there does not go to a far system
bool test_sky(double elapsed) {
	return runView(elapsed, getHome().region.stars[0], 8);
}

bool test_move_order(double elapsed) {
	if(mover is null) {
		@mover = spawnTractor(getFreePlace(1300.0));
		return false;
	}
	if(elapsed < 2.0)
		return false;
	if(!runView(elapsed, mover, 2))
		return false;
	mover.destroy();
	return true;
}

bool test_tow(double elapsed) {
	if(roid is null) {
		@mover = spawnTractor(getFreePlace(1300.0));
		//Far enough from the ship that it does not hold the asteroid before the last click
		@roid = spawnAsteroid(getFreePlace(1700.0), getHome().region);
		return false;
	}
	if(elapsed < 2.0)
		return false;
	if(!runView(elapsed, roid, 3))
		return false;
	mover.destroy();
	roid.destroy();
	return true;
}

bool test_build_menu(double elapsed) {
	Planet@ home = getHome();
	if(startedAt < 0) {
		home.canBuildOrbitals = true;
		playerEmpire.modRemainingBudget(1000000 - playerEmpire.RemainingBudget);
	}
	return runView(elapsed, home, 4);
}
