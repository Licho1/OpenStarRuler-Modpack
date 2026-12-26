// Auto-collect checks the cargo and the destination again while the ship is on its way:
// planets get a new owner, and the cargo or the destination changes with that.
import tractor_tow;
import artifacts;
import orders;
import systems;
import tests.tractor_tow;
import orders.tow_spots;
from regions.regions import getRegion;
import void removeTractors() from "tests.tow_autocollect";
import Artifact@ createArtifact(const vec3d&, const ArtifactType@, Region@ region = null) from "objects.Artifact";

//Game seconds in which the ship has to react. The order checks every 3 seconds.
const double REACT_TIME = 8.0;
//Game seconds for everything that needs only delayed calls (orders, new owners).
const double SETUP_TIME = 120.0;

class RecheckScenario {
	Ship@ ship;
	Object@ target;
	Object@ other;
	Region@ reg;
	Planet@ planet;
	Empire@ emp;
	uint phase = 0;
	double time = 0;
	double nextLog = 0;
	double angle = 0;
	bool sawHeld = false;

	void next(double elapsed) {
		phase += 1;
		time = elapsed;
	}

	Object@ get_held() {
		bool disabled = false;
		return getTractorHeld(ship, getTractorAbilityId(ship), disabled);
	}

	Object@ get_cargo() {
		return ship.orderCount == 0 ? null : ship.orderTarget[0];
	}

	vec3d get_dest() {
		return ship.orderCount == 0 ? vec3d() : ship.orderMoveDestination[0];
	}

	//Auto-collect only takes cargo the empire has seen
	void show() {
		if(target !is null && target.valid)
			target.donatedVision |= playerEmpire.mask;
		if(other !is null && other.valid)
			other.donatedVision |= playerEmpire.mask;
	}

	void hurry() {
		ship.modMass(-0.85 * ship.getBaseMass());
		gameSpeed = 10.0;
	}

	//Ends the test and removes its objects.
	bool finish() {
		if(ship !is null && ship.valid)
			ship.destroy();
		if(target !is null && target.valid)
			target.destroy();
		if(other !is null && other.valid)
			other.destroy();
		gameSpeed = 1.0;
		return true;
	}

	bool fail(const string& message) {
		testFail(message + " (phase " + phase + ", cargo " + (ship is null || cargo is null ? "none" : cargo.name)
			+ ", holds " + (ship is null || held is null ? "nothing" : held.name) + ")");
		return finish();
	}

	//Checks that hold for every test. Returns true when the test has to end.
	bool isBroken(double elapsed, double limit) {
		if(ship is null)
			return false;
		show();
		if(!ship.valid)
			return fail("the test ship was destroyed");
		if(elapsed >= nextLog) {
			nextLog = elapsed + 60.0;
			testLog("t=" + int(elapsed) + " phase " + phase + ", cargo " + (cargo is null ? "none" : cargo.name)
				+ ", holds " + (held is null ? "nothing" : held.name)
				+ ", ship-target " + int(ship.position.distanceTo(target.position))
				+ ", target-dest " + int(target.position.distanceTo(dest)));
		}
		if(elapsed > limit)
			return fail("timeout");
		return false;
	}
};

bool isOwn(Region@ reg) {
	return reg.PlanetsMask & playerEmpire.mask != 0;
}

Planet@ getFreePlanet(Region@ reg) {
	for(uint i = 0, cnt = reg.planetCount; i < cnt; ++i) {
		Planet@ pl = reg.planets[i];
		if(pl !is null && pl.valid && !pl.owner.valid)
			return pl;
	}
	return null;
}

//Systems without planets of any empire and without guards, nearest to home first.
array<Region@> getFreeRegions(uint jumps = 3) {
	array<Region@> found;
	array<int> open;
	set_int seen;
	open.insertLast(getHome().region.SystemId);
	seen.insert(open[0]);
	for(uint jump = 0; jump < jumps; ++jump) {
		array<int> next;
		for(uint i = 0; i < open.length; ++i) {
			auto@ sys = getSystem(open[i]);
			for(uint n = 0; n < sys.adjacent.length; ++n) {
				int id = sys.adjacent[n];
				if(seen.contains(id))
					continue;
				seen.insert(id);
				next.insertLast(id);
				Region@ reg = getSystem(id).object;
				if(reg.PlanetsMask == 0 && reg.TradeMask == 0 && !hasArmedShips(reg))
					found.insertLast(reg);
			}
		}
		open = next;
	}
	return found;
}

//Finds a system without an owner that has a planet.
bool findFreePlanet(RecheckScenario& sc) {
	array<Region@> free = getFreeRegions();
	for(uint i = 0; i < free.length; ++i) {
		@sc.reg = free[i];
		@sc.planet = getFreePlanet(free[i]);
		if(sc.planet !is null)
			return true;
	}
	return false;
}

vec3d getSide(Region@ reg, double part) {
	vec3d dir = (getHome().region.position - reg.position).normalized();
	return reg.position + vec3d(dir.z, 0, -dir.x) * reg.radius * part;
}

//Places a part of the Revenant, the most wanted cargo, and a ship. A far ship needs some time to get there.
void place(RecheckScenario& sc, Region@ reg, bool far) {
	removeTractors();
	removeKnownForeignArtifacts();
	@sc.reg = reg;
	reg.ExploredMask |= playerEmpire.mask;
	vec3d pos = getSide(reg, 0.7);
	@sc.target = createArtifact(pos, getArtifactType("RevenantCore"), reg);
	sc.target.name = "Target";
	@sc.ship = spawnTractor(far ? getSide(reg, -0.7) : pos + (pos - reg.position).normalized() * 150.0);
	sc.show();
}

//Gives the order. Returns true when the ship has chosen the target and a destination.
bool startCollect(RecheckScenario& sc) {
	if(getTractorAbilityId(sc.ship) == -1)
		return false;
	if(!sc.target.isVisibleTo(playerEmpire) && !sc.target.isKnownTo(playerEmpire))
		return false;
	if(sc.ship.orderCount == 0) {
		sc.ship.addAutoCollectOrder();
		return false;
	}
	return sc.cargo is sc.target && !(sc.dest.distanceTo(sc.target.position) < 1.0);
}

Planet@ getNearestOwnPlanet(const vec3d& pos) {
	Planet@ best;
	double bestDist = INFINITY;
	for(uint i = 0, cnt = playerEmpire.planetCount; i < cnt; ++i) {
		Planet@ pl = playerEmpire.planetList[i];
		double d = pl.position.distanceTo(pos);
		if(d < bestDist) {
			bestDist = d;
			@best = pl;
		}
	}
	return best;
}

//A drop point next to a planet: outside its gravity well, on its orbit.
bool isDestAt(RecheckScenario& sc, Planet@ pl) {
	return flatDistance(sc.dest, pl.position) < pl.OrbitSize + 400.0;
}

double getDestAngle(RecheckScenario& sc) {
	vec3d center = sc.planet.region.position;
	return flatAngle(sc.planet.position - center, sc.dest - center);
}

Empire@ getPeacefulAI() {
	for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
		Empire@ emp = getEmpire(i);
		if(emp.valid && emp.major && emp !is playerEmpire && !emp.isHostile(playerEmpire) && !playerEmpire.isHostile(emp))
			return emp;
	}
	return null;
}

//Nothing changes: the ship keeps the artifact and the drop point and delivers it.
RecheckScenario control;
bool test_unchanged_delivery(double elapsed) {
	RecheckScenario@ sc = control;
	if(sc.phase == 0) {
		array<Region@> free = getFreeRegions();
		if(free.length == 0) {
			testLog("no free system near home, test skipped");
			return true;
		}
		place(sc, free[0], true);
		sc.next(elapsed);
		return false;
	}
	if(sc.isBroken(elapsed, 1500.0))
		return true;
	if(sc.phase == 1) {
		if(!startCollect(sc))
			return elapsed > SETUP_TIME ? sc.fail("the ship did not choose the artifact") : false;
		@sc.planet = getNearestOwnPlanet(sc.dest);
		testCheck(isDestAt(sc, sc.planet), "the drop point is at " + sc.planet.name);
		sc.angle = getDestAngle(sc);
		sc.next(elapsed);
		gameSpeed = 3.0;
		return false;
	}
	if(sc.phase == 2) {
		if(sc.held is sc.target) {
			testLog("t=" + int(elapsed) + " picked up after " + int(elapsed - sc.time) + " s");
			testCheck(elapsed - sc.time > REACT_TIME, "the way was long enough for a few checks");
			sc.hurry();
			sc.next(elapsed);
			return false;
		}
		if(sc.cargo !is sc.target)
			return sc.fail("the ship left the artifact without a reason");
		if(abs(getDestAngle(sc) - sc.angle) > 0.0001)
			return sc.fail("the drop point changed without a reason");
		return false;
	}
	if(sc.held is sc.target)
		return false;
	testLog("t=" + int(elapsed) + " delivered " + int(flatDistance(sc.target.position, sc.planet.position)) + " from " + sc.planet.name);
	testCheck(sc.target.region is sc.planet.region && flatDistance(sc.target.position, sc.planet.position) < 1000.0,
		"the artifact is at the planet");
	return sc.finish();
}

//A drop point at one planet never counts as a drop point at the other one (isDestAt).
bool isApart(Planet@ a, Planet@ b) {
	return flatDistance(a.position, b.position) > a.OrbitSize + b.OrbitSize + 800.0;
}

bool isApartFromOwnPlanets(Planet@ pl) {
	for(uint i = 0, cnt = playerEmpire.planetCount; i < cnt; ++i) {
		if(!isApart(pl, playerEmpire.planetList[i]))
			return false;
	}
	return true;
}

//Finds a free system for the artifact and a planet next to it that is nearer than all own planets.
bool findNearerPlanet(RecheckScenario& sc, bool alone) {
	array<Region@> free = getFreeRegions();
	for(uint i = 0; i < free.length; ++i) {
		vec3d pos = getSide(free[i], 0.7);
		auto@ sys = getSystem(free[i]);
		double ownDist = INFINITY, bestDist = INFINITY;
		Planet@ best;
		for(uint n = 0; n < sys.adjacent.length; ++n) {
			Region@ reg = getSystem(sys.adjacent[n]).object;
			for(uint p = 0, pcnt = reg.planetCount; p < pcnt; ++p) {
				Planet@ pl = reg.planets[p];
				if(pl is null || !pl.valid)
					continue;
				double d = pl.position.distanceTo(pos);
				if(pl.owner is playerEmpire)
					ownDist = min(ownDist, d);
				else if(!pl.owner.valid && d < bestDist && (isOwn(reg) ? !alone : free.find(reg) >= 0) && isApartFromOwnPlanets(pl)) {
					bestDist = d;
					@best = pl;
				}
			}
		}
		if(best !is null && bestDist < ownDist - 200.0) {
			@sc.reg = free[i];
			@sc.planet = best;
			return true;
		}
	}
	return false;
}

//A nearer planet is colonized before the pickup: the artifact goes there.
RecheckScenario nearer;
bool test_nearer_planet_before_pickup(double elapsed) {
	RecheckScenario@ sc = nearer;
	if(sc.phase == 0) {
		if(!findNearerPlanet(sc, false)) {
			testLog("no fitting planet on this map, test skipped");
			return true;
		}
		place(sc, sc.reg, true);
		sc.next(elapsed);
		return false;
	}
	if(sc.isBroken(elapsed, 1500.0))
		return true;
	if(sc.phase == 1) {
		if(!startCollect(sc))
			return elapsed > SETUP_TIME ? sc.fail("the ship did not choose the artifact") : false;
		testCheck(!isDestAt(sc, sc.planet), "the first drop point is at another planet");
		sc.planet.takeoverPlanet(playerEmpire);
		sc.next(elapsed);
		return false;
	}
	if(sc.phase == 2) {
		if(sc.held !is null)
			return sc.fail("setup: the pickup came before the new owner");
		if(sc.planet.owner is playerEmpire && isOwn(sc.planet.region))
			sc.next(elapsed);
		return false;
	}
	if(sc.phase == 3) {
		if(sc.cargo !is sc.target)
			return sc.fail("the ship left the artifact");
		if(isDestAt(sc, sc.planet)) {
			testLog("t=" + int(elapsed) + " new drop point at " + sc.planet.name + " after " + (elapsed - sc.time) + " s");
			testCheck(sc.held is null, "the destination changed before the pickup");
			sc.hurry();
			sc.next(elapsed);
		}
		else if(elapsed - sc.time > REACT_TIME)
			return sc.fail("the drop point is not at the nearer planet");
		return false;
	}
	if(sc.held is sc.target)
		sc.sawHeld = true;
	//The beam can lose the artifact on the way. The ship keeps it as its cargo then and takes it again.
	if(!sc.sawHeld || sc.held is sc.target || sc.cargo is sc.target)
		return false;
	testLog("t=" + int(elapsed) + " delivered " + int(flatDistance(sc.target.position, sc.planet.position)) + " from " + sc.planet.name);
	testCheck(sc.target.region is sc.planet.region && flatDistance(sc.target.position, sc.planet.position) < 1000.0,
		"the artifact is at the nearer planet");
	return sc.finish();
}

//The destination planet is lost while the ship carries the artifact: it goes to another own system.
RecheckScenario lost;
bool test_destination_lost_while_carrying(double elapsed) {
	RecheckScenario@ sc = lost;
	if(sc.phase == 0) {
		@sc.emp = getPeacefulAI();
		if(sc.emp is null || !findNearerPlanet(sc, true)) {
			testLog("no fitting planet on this map, test skipped");
			return true;
		}
		sc.planet.takeoverPlanet(playerEmpire);
		sc.next(elapsed);
		return false;
	}
	if(sc.isBroken(elapsed, 600.0))
		return true;
	if(sc.phase == 1) {
		if(sc.planet.owner !is playerEmpire || !isOwn(sc.planet.region))
			return elapsed > SETUP_TIME ? sc.fail("setup: no new owner") : false;
		place(sc, sc.reg, false);
		sc.next(elapsed);
		return false;
	}
	if(sc.phase == 2) {
		if(!startCollect(sc))
			return elapsed > SETUP_TIME ? sc.fail("the ship did not choose the artifact") : false;
		testCheck(isDestAt(sc, sc.planet), "the drop point is at the planet that will be lost");
		sc.next(elapsed);
		return false;
	}
	if(sc.phase == 3) {
		if(sc.held !is sc.target)
			return false;
		sc.planet.takeoverPlanet(sc.emp);
		sc.next(elapsed);
		return false;
	}
	if(sc.phase == 4) {
		if(!isOwn(sc.planet.region))
			sc.next(elapsed);
		return false;
	}
	Region@ destReg = getRegion(sc.dest);
	if(destReg !is null && isOwn(destReg)) {
		testLog("t=" + int(elapsed) + " new destination " + destReg.name + " after " + (elapsed - sc.time) + " s");
		testCheck(sc.held is sc.target, "the ship still carries the artifact");
		return sc.finish();
	}
	if(elapsed - sc.time > REACT_TIME)
		return sc.fail("the ship still goes to the lost planet");
	return false;
}

//Another empire colonizes a planet in the artifact's system before the pickup: the ship leaves the artifact.
RecheckScenario claimed;
bool test_claimed_before_pickup(double elapsed) {
	RecheckScenario@ sc = claimed;
	if(sc.phase == 0) {
		@sc.emp = getPeacefulAI();
		if(sc.emp is null || !findFreePlanet(sc)) {
			testLog("no fitting planet or empire on this map, test skipped");
			return true;
		}
		place(sc, sc.reg, true);
		sc.next(elapsed);
		return false;
	}
	if(sc.isBroken(elapsed, 600.0))
		return true;
	if(sc.phase == 1) {
		if(!startCollect(sc))
			return elapsed > SETUP_TIME ? sc.fail("the ship did not choose the artifact") : false;
		sc.planet.takeoverPlanet(sc.emp);
		sc.next(elapsed);
		return false;
	}
	if(sc.phase == 2) {
		if(sc.reg.TradeMask & sc.emp.mask != 0)
			sc.next(elapsed);
		return false;
	}
	if(sc.cargo !is sc.target) {
		testLog("t=" + int(elapsed) + " left the artifact " + (elapsed - sc.time) + " s after the system got an owner");
		testCheck(sc.held !is sc.target, "the ship does not hold the artifact");
		return sc.finish();
	}
	if(elapsed - sc.time > REACT_TIME)
		return sc.fail("the ship still goes to the artifact in the system of another empire");
	return false;
}

//A planet in the artifact's system is colonized before the pickup, so the artifact is home:
//the ship leaves it there and takes the next one.
RecheckScenario settled;
bool test_colonized_before_pickup(double elapsed) {
	RecheckScenario@ sc = settled;
	if(sc.phase == 0) {
		array<Region@> free = getFreeRegions();
		Region@ reg;
		Region@ otherReg;
		for(uint i = 0; i < free.length; ++i) {
			if(reg is null && getFreePlanet(free[i]) !is null)
				@reg = free[i];
			else if(otherReg is null)
				@otherReg = free[i];
		}
		if(reg is null || otherReg is null) {
			testLog("no fitting systems on this map, test skipped");
			return true;
		}
		@sc.planet = getFreePlanet(reg);
		place(sc, reg, true);
		otherReg.ExploredMask |= playerEmpire.mask;
		@sc.other = createArtifact(getSide(otherReg, 0.7), getArtifactType("Telescope"), otherReg);
		sc.other.name = "Other";
		sc.next(elapsed);
		return false;
	}
	if(sc.isBroken(elapsed, 1500.0))
		return true;
	if(sc.held is sc.target)
		return sc.fail("the ship picked up the artifact in the own system");
	if(sc.phase == 1) {
		if(!startCollect(sc))
			return elapsed > SETUP_TIME ? sc.fail("the ship did not choose the artifact") : false;
		sc.planet.takeoverPlanet(playerEmpire);
		sc.next(elapsed);
		return false;
	}
	if(sc.phase == 2) {
		if(isOwn(sc.reg))
			sc.next(elapsed);
		return false;
	}
	if(sc.phase == 3) {
		//On without REACT_TIME here, so an order that never checks again shows the pickup
		if(sc.cargo is sc.target)
			return false;
		testLog("t=" + int(elapsed) + " left the artifact " + (elapsed - sc.time) + " s after the planet was colonized");
		testCheck(elapsed - sc.time < REACT_TIME, "the ship left the artifact soon");
		sc.next(elapsed);
		return false;
	}
	if(sc.phase == 4) {
		//The next search does not wait for the search interval of 10 seconds
		if(sc.cargo is null)
			return elapsed - sc.time > 3.0 ? sc.fail("the ship did not choose new cargo at once") : false;
		testLog("t=" + int(elapsed) + " next cargo: " + sc.cargo.name);
		testCheck(sc.cargo is sc.other, "the next cargo is the other artifact");
		sc.hurry();
		sc.next(elapsed);
		return false;
	}
	if(sc.held !is sc.other)
		return false;
	testLog("t=" + int(elapsed) + " picked up the other artifact");
	testCheck(sc.target.region is sc.reg, "the first artifact is still in its system");
	return sc.finish();
}

//A planet in the artifact's system is colonized just after the pickup: the artifact stays in this system.
RecheckScenario carried;
bool test_colonized_after_pickup(double elapsed) {
	RecheckScenario@ sc = carried;
	if(sc.phase == 0) {
		if(!findFreePlanet(sc)) {
			testLog("no free planet near home, test skipped");
			return true;
		}
		place(sc, sc.reg, false);
		sc.next(elapsed);
		return false;
	}
	if(sc.isBroken(elapsed, 1500.0))
		return true;
	if(sc.phase == 1) {
		if(!startCollect(sc))
			return elapsed > SETUP_TIME ? sc.fail("the ship did not choose the artifact") : false;
		testCheck(getRegion(sc.dest) !is sc.reg, "the first drop point is in another system");
		sc.next(elapsed);
		return false;
	}
	if(sc.phase == 2) {
		if(sc.held !is sc.target)
			return false;
		sc.planet.takeoverPlanet(playerEmpire);
		sc.next(elapsed);
		return false;
	}
	if(sc.phase == 3) {
		if(isOwn(sc.reg))
			sc.next(elapsed);
		return false;
	}
	if(sc.phase == 4) {
		if(isDestAt(sc, sc.planet)) {
			testLog("t=" + int(elapsed) + " new drop point at " + sc.planet.name + " after " + (elapsed - sc.time) + " s");
			testCheck(sc.held is sc.target, "the ship still carries the artifact");
			gameSpeed = 5.0;
			sc.next(elapsed);
		}
		else if(elapsed - sc.time > REACT_TIME)
			return sc.fail("the ship takes the artifact out of the own system");
		return false;
	}
	if(sc.held is sc.target)
		return false;
	testLog("t=" + int(elapsed) + " delivered " + int(flatDistance(sc.target.position, sc.planet.position)) + " from " + sc.planet.name);
	testCheck(sc.target.region is sc.reg && flatDistance(sc.target.position, sc.planet.position) < 1000.0,
		"the artifact is at the new planet");
	return sc.finish();
}
