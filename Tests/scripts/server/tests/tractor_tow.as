// Towing with the Tractor Beam (TowOrder).
import object_creation;
import artifacts;
import tractor_tow;
import cargo;
import Artifact@ createArtifact(const vec3d&, const ArtifactType@, Region@ region = null) from "objects.Artifact";
import Asteroid@ createAsteroid(const vec3d&, Region@ region = null, bool delay = false) from "objects.Asteroid";

//Shared state of the scenario that is running.
class TowScenario {
	Ship@ ship;
	Object@ first;
	Object@ cargo;
	vec3d dest;
	int ablId = -1;
	uint phase = 0;
	uint grabs = 0;
	Object@ lastHeld;
	double nextLog = 0;
};

//Asteroids without cargo or resources destroy themselves, so give the test asteroid some ore.
Object@ spawnAsteroid(const vec3d& pos, Region@ region) {
	Asteroid@ roid = createAsteroid(pos, region);
	auto@ ore = getCargoType("Ore");
	if(ore !is null)
		roid.addCargo(ore.id, 1000.0);
	return roid;
}

Planet@ getHome() {
	if(playerEmpire.planetCount == 0)
		return null;
	return playerEmpire.planetList[0];
}

Ship@ spawnTractor(const vec3d& pos) {
	const Design@ dsg = playerEmpire.getDesign("Tractor");
	testCheck(dsg !is null, "player has the Tractor design");
	if(dsg is null)
		return null;
	Ship@ ship = createShip(pos, dsg, playerEmpire, free=true);
	return ship;
}

Object@ held(TowScenario& sc) {
	bool disabled = false;
	return getTractorHeld(sc.ship, sc.ablId, disabled);
}

//Count how often the beam picks up the cargo. More than a few pickups means
//the ship lost the cargo and went back for it.
void trackHeld(TowScenario& sc, double elapsed) {
	Object@ h = held(sc);
	if(h !is sc.lastHeld) {
		if(h is sc.cargo) {
			sc.grabs += 1;
			//The beam must be engaged when the ship has stopped next to the cargo
			double rel = (sc.ship.velocity - sc.cargo.velocity).length;
			testCheck(rel < 3.0, "ship stopped before engaging the beam (relative speed " + rel + ")");
		}
		testLog("t=" + int(elapsed) + " held " + (h is null ? "nothing" : h.name)
			+ ", ship-dest=" + int(sc.ship.position.distanceTo(sc.dest))
			+ ", cargo-dest=" + int(sc.cargo.position.distanceTo(sc.dest)));
		@sc.lastHeld = h;
	}
}

bool finish(TowScenario& sc, double elapsed, uint maxGrabs) {
	trackHeld(sc, elapsed);
	if(sc.ship.hasOrders)
		sc.phase = 3;
	if(sc.phase == 3 && !sc.ship.hasOrders && held(sc) is null) {
		double d = sc.cargo.position.distanceTo(sc.dest);
		testLog("done after " + int(elapsed) + " s, cargo-dest=" + int(d) + ", grabs=" + sc.grabs);
		testCheck(d < 400.0, "cargo was brought near the destination (distance " + int(d) + ")");
		testCheck(sc.grabs >= 1 && sc.grabs <= maxGrabs, "cargo was picked up " + sc.grabs + " times");
		gameSpeed = 1.0;
		return true;
	}
	if(sc.grabs > maxGrabs + 3) {
		testFail("ship keeps losing the cargo: " + sc.grabs + " pickups");
		gameSpeed = 1.0;
		return true;
	}
	if(elapsed > 1500.0) {
		testFail("tow did not finish, ship-dest=" + int(sc.ship.position.distanceTo(sc.dest))
			+ ", cargo-dest=" + int(sc.cargo.position.distanceTo(sc.dest)) + ", grabs=" + sc.grabs);
		gameSpeed = 1.0;
		return true;
	}
	return false;
}

//A ship that already holds one object is told to tow another one.
//It must drop the first object, take the cargo and bring it to the destination.
bool runHeldScenario(TowScenario& sc, double elapsed, bool holdArtifact, double side) {
	if(sc.phase == 0) {
		Planet@ home = getHome();
		testCheck(home !is null, "player owns a planet");
		if(home is null)
			return true;
		vec3d start = home.position + vec3d(0, 0, side * (home.radius + 300.0));
		@sc.ship = spawnTractor(start);
		if(sc.ship is null)
			return true;
		sc.ablId = getTractorAbilityId(sc.ship);
		testCheck(sc.ablId != -1, "Tractor design has the tractor beam");
		Object@ ast = spawnAsteroid(start + vec3d(0, 0, side * 60.0), home.region);
		Object@ art = createArtifact(start + vec3d(400.0, 0, side * 60.0), getArtifactType(0), home.region);
		@sc.first = holdArtifact ? art : ast;
		@sc.cargo = holdArtifact ? ast : art;
		sc.dest = start + vec3d(-1200.0, 0, side * 400.0);
		sc.ship.addAbilityOrder(sc.ablId, sc.first);
		gameSpeed = 10.0;
		sc.phase = 1;
		return false;
	}
	if(sc.phase == 1) {
		if(held(sc) is sc.first) {
			testLog("holds " + sc.first.name + ", ordering tow of " + sc.cargo.name);
			sc.ship.addTowOrder(sc.cargo, sc.dest);
			sc.phase = 2;
		}
		else if(elapsed > 120.0) {
			testFail("ship did not pick up the first object");
			gameSpeed = 1.0;
			return true;
		}
		return false;
	}
	bool done = finish(sc, elapsed, 2);
	if(done) {
		double firstMoved = sc.first.position.distanceTo(sc.dest);
		testCheck(firstMoved > 600.0, "first object was dropped, not carried along (distance to dest " + int(firstMoved) + ")");
	}
	return done;
}

TowScenario heldAsteroid;
bool test_tow_artifact_while_holding_asteroid(double elapsed) {
	return runHeldScenario(heldAsteroid, elapsed, false, 1.0);
}

TowScenario heldArtifact;
bool test_tow_asteroid_while_holding_artifact(double elapsed) {
	return runHeldScenario(heldArtifact, elapsed, true, -1.0);
}

//A free ship tows an asteroid over a long distance.
TowScenario longScenario;
bool test_tow_asteroid_long(double elapsed) {
	TowScenario@ sc = longScenario;
	if(sc.phase == 0) {
		Planet@ home = getHome();
		if(home is null)
			return true;
		vec3d start = home.position + vec3d(-(home.radius + 300.0), 0, 0);
		@sc.ship = spawnTractor(start);
		if(sc.ship is null)
			return true;
		@sc.cargo = spawnAsteroid(start + vec3d(-300.0, 0, 0), home.region);
		sc.dest = start + vec3d(-300.0, 0, -1500.0);
		gameSpeed = 10.0;
		sc.phase = 1;
		return false;
	}
	if(sc.phase == 1) {
		//The ship's abilities exist only after its first ticks
		sc.ablId = getTractorAbilityId(sc.ship);
		if(sc.ablId == -1) {
			if(elapsed > 60.0) {
				testFail("ship has no tractor beam");
				return true;
			}
			return false;
		}
		sc.ship.addTowOrder(sc.cargo, sc.dest);
		sc.phase = 2;
		return false;
	}
	return finish(sc, elapsed, 2);
}
