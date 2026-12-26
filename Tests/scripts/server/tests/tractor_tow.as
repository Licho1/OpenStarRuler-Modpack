// Towing with the Tractor Beam (TowOrder).
import object_creation;
import systems;
import artifacts;
import tractor_tow;
import orders.tow_spots;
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

//A drop point near the given one that is free and not on a planet's orbit, so the tow order
//uses exactly this point. The search goes away from the star.
vec3d findFreeDest(Object@ cargo, vec3d dest) {
	vec3d dir = dest - getHome().region.position;
	dir.y = 0;
	dir = dir.normalized();
	for(uint i = 0; i < 40; ++i) {
		TowSpot@ spot = reserveTowSpot(cargo, makeTowAim(dest));
		bool exact = spot.planet is null && flatDistance(spot.position, dest) < 0.1;
		freeTowSpot(spot);
		if(exact)
			return dest;
		dest += dir * 50.0;
	}
	testFail("no free drop point found");
	return dest;
}

//Guards of a system would destroy the test ship
bool hasArmedShips(Region@ reg) {
	array<Object@>@ objs = findInBox(reg.position - vec3d(reg.radius * 1.5), reg.position + vec3d(reg.radius * 1.5));
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		if((objs[i].isShip || objs[i].isOrbital) && objs[i].owner !is playerEmpire)
			return true;
	}
	return false;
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
		testCheck(d < 60.0, "cargo was brought to the destination (distance " + int(d) + ")");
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
		sc.dest = findFreeDest(sc.cargo, start + vec3d(-1200.0, 0, side * 400.0));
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
		sc.dest = findFreeDest(sc.cargo, start + vec3d(-300.0, 0, -1500.0));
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

//A comet artifact towed and released stays where it was dropped. Comets orbit the star,
//so without a stop they fly away from the drop point.
TowScenario dropScenario;
vec3d dropPos;
double dropTime = -1;
bool test_released_artifact_stays(double elapsed) {
	TowScenario@ sc = dropScenario;
	if(sc.phase == 0) {
		Planet@ home = getHome();
		if(home is null)
			return true;
		vec3d start = home.position + vec3d(home.radius + 300.0, 0, home.radius + 300.0);
		@sc.ship = spawnTractor(start);
		if(sc.ship is null)
			return true;
		//A fast ship arrives with more speed, which is when a dropped object kept drifting
		sc.ship.modMass(-0.85 * sc.ship.getBaseMass());
		@sc.cargo = createArtifact(start + vec3d(300.0, 0, 0), getArtifactType("Comet"), home.region);
		sc.dest = findFreeDest(sc.cargo, start + vec3d(300.0, 0, 2000.0));
		gameSpeed = 10.0;
		sc.phase = 1;
		return false;
	}
	if(sc.phase == 1) {
		sc.ablId = getTractorAbilityId(sc.ship);
		if(sc.ablId == -1)
			return elapsed > 60.0;
		sc.ship.addTowOrder(sc.cargo, sc.dest);
		sc.phase = 2;
		return false;
	}
	if(dropTime < 0) {
		trackHeld(sc, elapsed);
		if(sc.ship.hasOrders)
			sc.phase = 3;
		if(sc.phase == 3 && !sc.ship.hasOrders && held(sc) is null) {
			dropPos = sc.cargo.position;
			dropTime = elapsed;
			testLog("released at t=" + int(elapsed) + ", cargo speed " + sc.cargo.velocity.length);
			testCheck(dropPos.distanceTo(sc.dest) < 60.0, "artifact was brought to the destination (distance " + int(dropPos.distanceTo(sc.dest)) + ")");
			testFocusCamera(sc.cargo, 600.0);
		}
		else if(elapsed > 1500.0) {
			testFail("tow did not finish");
			gameSpeed = 1.0;
			return true;
		}
		return false;
	}
	if(elapsed - dropTime < 60.0)
		return false;
	double drift = sc.cargo.position.distanceTo(dropPos);
	testLog("drift 60 s after release: " + drift);
	testCheck(drift < 15.0, "released artifact stays where it was dropped (drift " + int(drift) + ")");
	gameSpeed = 1.0;
	testScreenshot("tow_artifact_released");
	return true;
}

//Collect brings an asteroid to the nearest own planet that can build mining bases,
//not to a nearer own planet without construction.
TowScenario buildScenario;
Planet@ colony;
double shotTime = 0;
bool test_collect_asteroid_to_construction_planet(double elapsed) {
	TowScenario@ sc = buildScenario;
	Planet@ home = getHome();
	if(home is null)
		return true;
	if(sc.phase == 0) {
		Region@ reg = home.region;
		for(uint i = 0, cnt = reg.planetCount; i < cnt; ++i) {
			Planet@ pl = reg.planets[i];
			if(pl !is null && pl !is home && !pl.owner.valid) {
				@colony = pl;
				break;
			}
		}
		if(colony is null) {
			testLog("no free planet in the home system, test skipped");
			return true;
		}
		colony.takeoverPlanet(playerEmpire);
		gameSpeed = 10.0;
		sc.phase = 1;
		return false;
	}
	if(sc.phase == 1) {
		if(colony.owner !is playerEmpire) {
			if(elapsed > 30.0) {
				testFail("could not take over a planet for the test");
				return true;
			}
			return false;
		}
		//The homeworld gets construction (labor) a short time after the game starts
		if(!home.canBuildAsteroids || colony.canBuildAsteroids) {
			if(elapsed > 120.0) {
				testFail("planet setup does not fit the test: home canBuildAsteroids=" + home.canBuildAsteroids
					+ ", colony canBuildAsteroids=" + colony.canBuildAsteroids);
				gameSpeed = 1.0;
				return true;
			}
			return false;
		}
		//Start on the far side of the colony, so the colony is clearly the nearest own planet
		vec3d away = colony.position - home.position;
		away.y = 0;
		vec3d start = colony.position + away.normalized(colony.radius + 250.0);
		@sc.ship = spawnTractor(start);
		@sc.cargo = spawnAsteroid(start + vec3d(0, 0, 150.0), colony.region);
		sc.phase = 2;
		return false;
	}
	if(sc.phase == 2) {
		sc.ablId = getTractorAbilityId(sc.ship);
		if(sc.ablId == -1)
			return false;
		sc.ship.addCollectOrder(sc.cargo);
		sc.dest = home.position;
		sc.phase = 3;
		return false;
	}
	trackHeld(sc, elapsed);
	if(sc.phase == 3 && sc.ship.hasOrders)
		sc.phase = 4;
	if(sc.phase == 4 && !sc.ship.hasOrders && held(sc) is null) {
		double toHome = sc.cargo.position.distanceTo(home.position);
		double toColony = sc.cargo.position.distanceTo(colony.position);
		testLog("asteroid dropped " + int(toHome) + " from home, " + int(toColony) + " from the colony");
		testCheck(toHome < home.radius + 300.0 && toHome < toColony, "asteroid was brought to the planet with construction");
		testCheck(toHome > home.radius + 20.0, "asteroid was dropped next to the planet, not inside it");
		gameSpeed = 1.0;
		testFocusCamera(sc.cargo, home.radius * 6.0);
		shotTime = elapsed;
		sc.phase = 5;
		return false;
	}
	if(sc.phase == 5) {
		if(elapsed - shotTime < 3.0)
			return false;
		testScreenshot("tow_asteroid_at_construction_planet");
		return true;
	}
	if(elapsed > 2000.0) {
		testFail("collect did not finish");
		gameSpeed = 1.0;
		return true;
	}
	return false;
}

//Auto-collect wants artifacts more than asteroids and also takes them from far systems.
//Whether the player knows such an artifact depends on the map and on earlier tests.
void removeKnownForeignArtifacts() {
	uint removed = 0;
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		Region@ reg = getSystem(i).object;
		if(reg.PlanetsMask & playerEmpire.mask != 0)
			continue;
		array<Object@>@ objs = findInBox(reg.position - vec3d(reg.radius), reg.position + vec3d(reg.radius));
		for(uint n = 0; n < objs.length; ++n) {
			if(objs[n].isArtifact && (objs[n].isVisibleTo(playerEmpire) || objs[n].isKnownTo(playerEmpire))) {
				objs[n].destroy();
				removed += 1;
			}
		}
	}
	if(removed != 0)
		testLog("removed " + removed + " known artifacts in other systems");
}

//Auto-collect moves a free asteroid from an own system without labor to the own planet
//with the most labor, and does not move it again after delivery.
Ship@ autoShip;
Planet@ outpost;
Object@ autoFirst;
uint autoPhase = 0;
double autoDropTime = 0;
bool autoShot = false;
vec3d autoDropPos;
bool test_autocollect_brings_own_asteroid_to_labor_planet(double elapsed) {
	Planet@ home = getHome();
	if(home is null)
		return true;
	if(autoShip !is null && !autoShip.valid) {
		testFail("the test ship was destroyed in phase " + autoPhase);
		gameSpeed = 1.0;
		return true;
	}
	if(autoPhase == 0) {
		//An unowned planet in a system next to home becomes an own planet without labor
		auto@ sys = getSystem(home.region.SystemId);
		for(uint i = 0, cnt = sys.adjacent.length; i < cnt && outpost is null; ++i) {
			Region@ reg = getSystem(sys.adjacent[i]).object;
			if(hasArmedShips(reg))
				continue;
			for(uint n = 0, ncnt = reg.planetCount; n < ncnt; ++n) {
				Planet@ pl = reg.planets[n];
				if(pl !is null && !pl.owner.valid) {
					@outpost = pl;
					break;
				}
			}
		}
		if(outpost is null) {
			testLog("no free planet in a system without guards next to the home system, test skipped");
			return true;
		}
		outpost.takeoverPlanet(playerEmpire);
		gameSpeed = 10.0;
		autoPhase = 1;
		return false;
	}
	if(autoPhase == 1) {
		if(outpost.owner !is playerEmpire || !home.canBuildAsteroids || outpost.canBuildAsteroids) {
			if(elapsed > 120.0) {
				testFail("setup: outpost owner ok=" + (outpost.owner is playerEmpire) + ", home canBuild="
					+ home.canBuildAsteroids + ", outpost canBuild=" + outpost.canBuildAsteroids);
				gameSpeed = 1.0;
				return true;
			}
			return false;
		}
		vec3d start = outpost.position + vec3d(outpost.radius + 200.0, 0, 0);
		@autoShip = spawnTractor(start);
		spawnAsteroid(start + vec3d(0, 0, 120.0), outpost.region);
		autoPhase = 2;
		return false;
	}
	if(autoPhase == 2) {
		if(getTractorAbilityId(autoShip) == -1)
			return false;
		removeKnownForeignArtifacts();
		autoShip.addAutoCollectOrder();
		autoPhase = 3;
		return false;
	}
	bool dis = false;
	Object@ h = getTractorHeld(autoShip, getTractorAbilityId(autoShip), dis);
	if(autoPhase == 3) {
		if(h !is null) {
			@autoFirst = h;
			testLog("picked up " + h.name + " in " + (h.region is null ? "space" : h.region.name));
			testCheck(h.isAsteroid && h.region is outpost.region, "first cargo is an asteroid from the outpost system");
			autoPhase = 4;
		}
		else if(elapsed > 600.0) {
			testFail("auto-collect did not pick up an asteroid in the own system");
			gameSpeed = 1.0;
			return true;
		}
		return false;
	}
	if(autoPhase == 4) {
		if(h is null) {
			double toHome = autoFirst.position.distanceTo(home.position);
			testLog("dropped " + int(toHome) + " from the labor planet " + home.name);
			testCheck(autoFirst.region is home.region && toHome < home.radius + 300.0, "asteroid was brought to the planet with labor");
			autoDropPos = autoFirst.position;
			autoDropTime = elapsed;
			autoPhase = 5;
			testFocusCamera(home, home.radius * 10.0);
		}
		else if(elapsed > 3000.0) {
			testFail("auto-collect did not deliver the asteroid");
			gameSpeed = 1.0;
			return true;
		}
		return false;
	}
	//The delivered asteroid is not picked up again. It orbits the star like other asteroids.
	if(h is autoFirst) {
		testFail("delivered asteroid was picked up again");
		autoShip.addMoveOrder(autoShip.position);
		gameSpeed = 1.0;
		return true;
	}
	if(!autoShot && elapsed - autoDropTime >= 3.0) {
		testScreenshot("autocollect_asteroid_at_labor_planet");
		autoShot = true;
	}
	if(elapsed - autoDropTime < 120.0)
		return false;
	testLog("delivered asteroid moved " + int(autoFirst.position.distanceTo(autoDropPos)) + " on its orbit in 120 s, now "
		+ int(autoFirst.position.distanceTo(home.position)) + " from " + home.name);
	testCheck(autoFirst.region is home.region, "delivered asteroid stays in the labor planet's system");
	autoShip.addMoveOrder(autoShip.position);
	gameSpeed = 1.0;
	return true;
}
