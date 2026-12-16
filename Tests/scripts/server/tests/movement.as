// A spawned ship reaches a point it was ordered to move to.
import object_creation;

Ship@ ship;
vec3d target;
double arrivedAt = -1;

bool test_ship_moves_to_target(double elapsed) {
	if(ship is null) {
		testCheck(playerEmpire.planetCount > 0, "player owns a planet");
		if(playerEmpire.planetCount == 0)
			return true;
		Planet@ home = playerEmpire.planetList[0];
		const Design@ dsg = playerEmpire.getDesign("Scout");
		testCheck(dsg !is null, "player has the Scout design");
		if(dsg is null)
			return true;

		vec3d start = home.position + vec3d(home.radius + 200.0, 0, 0);
		@ship = createShip(start, dsg, playerEmpire, free=true);
		target = start + vec3d(1500.0, 0, 0);
		ship.addMoveOrder(target);
		gameSpeed = 10.0;
		testLog("ship spawned, moving 1500 units");
		return false;
	}

	if(arrivedAt >= 0) {
		// Wait for the camera to move, then take the picture
		if(elapsed < arrivedAt + 2.0)
			return false;
		testScreenshot("movement_ship_arrived");
		return true;
	}

	double dist = ship.position.distanceTo(target);
	if(dist < 20.0) {
		testLog("arrived after " + elapsed + " game seconds, ship radius " + ship.radius);
		gameSpeed = 1.0;
		testFocusCamera(ship, ship.radius * 12.0);
		arrivedAt = elapsed;
		return false;
	}
	if(elapsed > 600.0) {
		testFail("ship did not arrive, distance left=" + dist);
		gameSpeed = 1.0;
		return true;
	}
	return false;
}
