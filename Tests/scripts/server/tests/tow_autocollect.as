// "Tow to..." also uses ships on Auto-collect. They deliver what they hold, do the tow,
// and go on with Auto-collect. The client part (filter "tow_autocollect") shows the lines.
import tractor_tow;
import artifacts;
import orders;
import systems;
import tests.tractor_tow;
import orders.tow_spots;
import Artifact@ createArtifact(const vec3d&, const ArtifactType@, Region@ region = null) from "objects.Artifact";

Ship@ acShip;
Object@ acRoid;
Object@ acArtifact;
Region@ acOutside;
vec3d acDest;
uint acPhase = 0;
double acTime = 0;
double acLog = 0;
double acHeldAt = 0;

string orderList(Ship@ ship) {
	string text;
	for(uint i = 0, cnt = ship.orderCount; i < cnt; ++i) {
		Object@ target = ship.orderTarget[i];
		text += (ship.orderType[i] == OT_AutoCollect ? "Auto" : "Tow") + "(" + (target is null ? "-" : target.name) + ") ";
	}
	return text;
}

string describeShip(Object@ obj) {
	Ship@ ship = cast<Ship>(obj);
	if(ship is null)
		return "none";
	return ship.name + " id " + ship.id + " valid " + ship.valid + " orders " + orderList(ship)
		+ (ship is acShip ? "(first test)" : "") + (ship is idleShip ? "(this test)" : "");
}

Object@ heldBy(Ship@ ship) {
	bool disabled = false;
	return getTractorHeld(ship, getTractorAbilityId(ship), disabled);
}

//Ships of earlier tests would also take the order
void removeTractors() {
	DataList@ objs = playerEmpire.getFlagships();
	Object@ obj;
	array<Object@> old;
	while(receive(objs, obj)) {
		if(hasTractorBeam(obj))
			old.insertLast(obj);
	}
	for(uint i = 0; i < old.length; ++i)
		old[i].destroy();
}

//Orders and destroy() arrive with a delay, which is long when the computer is busy
const double ORDER_WAIT = 60.0;

bool hasOtherTractors(Ship@ ship) {
	DataList@ objs = playerEmpire.getFlagships();
	Object@ obj;
	bool found = false;
	while(receive(objs, obj)) {
		if(obj !is ship && obj.valid && hasTractorBeam(obj))
			found = true;
	}
	return found;
}

bool test_tow_interrupts_autocollect(double elapsed) {
	Planet@ home = getHome();
	if(acShip !is null && !acShip.valid) {
		testFail("the test ship was destroyed in phase " + acPhase);
		gameSpeed = 1.0;
		return true;
	}
	if(elapsed >= acLog) {
		acLog = elapsed + 200.0;
		if(acShip !is null)
			testLog("t=" + int(elapsed) + " phase " + acPhase + " " + orderList(acShip) + " speed " + acShip.velocity.length
				+ ", to drop point " + int(acShip.orderCount == 0 ? 0.0 : acShip.position.distanceTo(acShip.orderMoveDestination[0]))
				+ ", holds " + (heldBy(acShip) is null ? "nothing" : heldBy(acShip).name));
	}
	if(elapsed > 2500.0) {
		testFail("timeout in phase " + acPhase + ", orders: " + orderList(acShip));
		gameSpeed = 1.0;
		return true;
	}
	if(acPhase == 0) {
		removeTractors();
		//A system without own planets next to home: Auto-collect takes objects from there
		auto@ sys = getSystem(home.region.SystemId);
		for(uint i = 0; i < sys.adjacent.length && acOutside is null; ++i) {
			Region@ reg = getSystem(sys.adjacent[i]).object;
			if(reg.PlanetsMask == 0 && !hasArmedShips(reg))
				@acOutside = reg;
		}
		if(acOutside is null) {
			testLog("no free system without guards next to home, test skipped");
			return true;
		}
		acOutside.ExploredMask |= playerEmpire.mask;
		//On the side of home, away from the guards in the middle
		vec3d dir = (home.region.position - acOutside.position).normalized();
		vec3d start = acOutside.position + dir * acOutside.radius * 0.85;
		@acShip = spawnTractor(start);
		@acRoid = spawnAsteroid(start + vec3d(60.0, 0, 0), acOutside);
		acRoid.name = "Roid";
		@acArtifact = createArtifact(home.region.position + (home.position - home.region.position).normalized() * home.region.radius * 0.9,
			getArtifactType("Comet"), home.region);
		acArtifact.name = "Arti";
		gameSpeed = 5.0;
		acPhase = 1;
		return false;
	}
	if(acPhase == 1) {
		if(getTractorAbilityId(acShip) == -1)
			return false;
		//A fast ship, so the long way between two systems does not take too long
		acShip.modMass(-0.85 * acShip.getBaseMass());
		acShip.addAutoCollectOrder();
		acPhase = 2;
		return false;
	}
	if(acPhase == 2) {
		Object@ held = heldBy(acShip);
		if(held is null)
			return false;
		//It may prefer another object that is nearer
		@acRoid = held;
		testCheck(acShip.orderCount == 1 && isAutoCollecting(acShip), "ship is on Auto-collect: " + orderList(acShip));
		//Outside of own systems, so Auto-collect could take the artifact again afterwards
		acDest = findFreeDest(acArtifact, acOutside.position + (home.region.position - acOutside.position).normalized() * acOutside.radius * 0.7);
		Object@ best = findTowShip(playerEmpire, acArtifact, acDest);
		testCheck(best is acShip, "the auto-collecting ship is found for the tow order");
		acShip.addTowOrder(acArtifact, acDest);
		acTime = elapsed;
		acPhase = 3;
		return false;
	}
	if(acPhase == 3) {
		if(acShip.orderCount < 3 && elapsed - acTime < ORDER_WAIT)
			return false;
		testLog("orders after the tow order: " + orderList(acShip));
		testCheck(acShip.orderCount == 3 && acShip.orderTarget[0] is acRoid && acShip.orderTarget[1] is acArtifact
			&& acShip.orderType[2] == OT_AutoCollect, "delivery, tow, Auto-collect in this order");
		testCheck(heldBy(acShip) is acRoid, "the ship still holds the first object");
		vec3d shown;
		testCheck(findTowOf(playerEmpire, acArtifact, shown) is acShip && flatDistance(shown, acDest) < 1.0, "the waiting tow is found for the lines");
		//Tow the same object somewhere else: no second order
		acDest = findFreeDest(acArtifact, acDest + (home.region.position - acOutside.position).normalized() * 100.0);
		testCheck(findTowShip(playerEmpire, acArtifact, acDest) is acShip, "the same ship keeps the object");
		acShip.addTowOrder(acArtifact, acDest);
		testFocusCamera(acArtifact, 3500.0);
		acTime = elapsed;
		acPhase = 4;
		return false;
	}
	if(acPhase == 4) {
		if(elapsed - acTime < 10.0)
			return false;
		testCheck(acShip.orderCount == 3, "a new drop point does not add an order: " + orderList(acShip));
		testScreenshot("tow_lines_waiting");
		gameSpeed = 10.0;
		acPhase = 5;
		return false;
	}
	if(acPhase == 5) {
		//The drop spot is chosen one step after the beam has taken the object
		if(heldBy(acShip) !is acArtifact)
			return false;
		if(acTime >= 0) {
			acTime = -1.0;
			acHeldAt = elapsed;
		}
		if(elapsed - acHeldAt < 3.0)
			return false;
		testLog("t=" + int(elapsed) + " took the artifact, orders: " + orderList(acShip));
		testCheck(acRoid.region !is null && acRoid.region.PlanetsMask & playerEmpire.mask != 0, "the first object was delivered to an own system");
		//The order uses the asked point, or the nearest free point if something is there by now
		vec3d spot;
		findTowOf(playerEmpire, acArtifact, spot);
		TowObstacles obstacles;
		obstacles.find(acArtifact, acDest, 800.0);
		bool isFree = obstacles.isFree(acDest, 1.0) && getPlanetOrbitAt(acOutside, acDest) is null;
		testLog("asked point is " + (isFree ? "free" : "not free") + ", spot is " + int(flatDistance(spot, acDest)) + " from it");
		testCheck(!isFree || flatDistance(spot, acDest) < 1.0, "a free drop point is used as it is");
		testCheck(flatDistance(spot, acDest) < TOW_SPOT_RANGE, "the spot is near the asked point");
		acDest = spot;
		testFocusCamera(acArtifact, 2500.0);
		acTime = elapsed;
		acPhase = 6;
		return false;
	}
	if(acPhase == 6) {
		if(elapsed - acTime < 15.0)
			return false;
		testScreenshot("tow_lines_carrying");
		acPhase = 7;
		return false;
	}
	if(acPhase == 7) {
		if(acShip.orderCount != 1 || acShip.orderType[0] != OT_AutoCollect)
			return false;
		double d = flatDistance(acArtifact.position, acDest);
		testLog("t=" + int(elapsed) + " artifact is " + int(d) + " from the drop point, orders: " + orderList(acShip));
		testCheck(d < 60.0, "the artifact was brought to the drop point (distance " + int(d) + ")");
		acDest = acArtifact.position;
		acTime = elapsed;
		acPhase = 8;
		return false;
	}
	//Auto-collect goes on, but leaves the artifact where the player wanted it
	if(elapsed - acTime < 60.0)
		return false;
	testCheck(isAutoCollecting(acShip) && acShip.orderTarget[0] !is acArtifact && heldBy(acShip) !is acArtifact,
		"Auto-collect goes on and leaves the artifact alone: " + orderList(acShip));
	testCheck(flatDistance(acArtifact.position, acDest) < 15.0, "the artifact stays at the drop point");
	acShip.destroy();
	gameSpeed = 1.0;
	return true;
}

Ship@ idleShip;
Object@ idleRoid;
Object@ idleOther;
uint idlePhase = 0;
double idleTime = 0;
//An auto-collecting ship that only flies to an object leaves it and does the tow order first.
//A ship with other orders is not used.
bool test_tow_before_next_collect(double elapsed) {
	Planet@ home = getHome();
	if(idlePhase == 0) {
		removeTractors();
		vec3d dir = (home.position - home.region.position).normalized();
		@idleShip = spawnTractor(home.position + dir * 400.0);
		@idleRoid = spawnAsteroid(home.position + dir * 900.0, home.region);
		@idleOther = createArtifact(home.position + dir * 1000.0 + vec3d(100.0, 0, 0), getArtifactType("Comet"), home.region);
		gameSpeed = 5.0;
		idlePhase = 1;
		return false;
	}
	if(idlePhase == 1) {
		if(getTractorAbilityId(idleShip) == -1)
			return false;
		idleShip.addMoveOrder(home.position + vec3d(0, 0, 3000.0));
		idleTime = elapsed;
		idlePhase = 2;
		return false;
	}
	if(idlePhase == 2) {
		bool ready = idleShip.orderCount == 1 && idleShip.orderType[0] == OT_Move && !hasOtherTractors(idleShip);
		if(!ready && elapsed - idleTime < ORDER_WAIT)
			return false;
		Object@ found = findTowShip(playerEmpire, idleOther, home.position);
		testCheck(found is null, "a ship with a move order is not used, found " + describeShip(found));
		idleShip.addAutoCollectOrder();
		idleTime = elapsed;
		idlePhase = 3;
		return false;
	}
	if(idlePhase == 3) {
		//Give the order while the ship flies to its next object and does not hold it yet
		if((!isAutoCollecting(idleShip) || idleShip.orderTarget[0] is null) && elapsed - idleTime < ORDER_WAIT)
			return false;
		testLog("before: " + orderList(idleShip));
		testCheck(heldBy(idleShip) is null, "the ship holds nothing");
		Object@ found = findTowShip(playerEmpire, idleOther, home.position);
		testCheck(found is idleShip, "the ship on Auto-collect is used, found " + describeShip(found));
		idleShip.addTowOrder(idleRoid, getTowDropPoint(home, idleRoid.position));
		idleShip.addTowOrder(idleOther, getTowDropPoint(home, idleOther.position));
		idleTime = elapsed;
		idlePhase = 4;
		return false;
	}
	if(idlePhase == 4) {
		if(idleShip.orderCount < 3 && elapsed - idleTime < ORDER_WAIT)
			return false;
		testLog("after two tow orders: " + orderList(idleShip));
		testCheck(idleShip.orderCount == 3 && idleShip.orderTarget[0] is idleRoid && idleShip.orderTarget[1] is idleOther
			&& idleShip.orderType[2] == OT_AutoCollect, "both tows wait before Auto-collect");
		//Client: the lines while the player picks a drop point
		testFocusCamera(idleOther, 1501.0);
		idlePhase = 5;
		return false;
	}
	if(idlePhase == 5) {
		if(elapsed - idleTime < 18.0)
			return false;
		testScreenshot("tow_lines_targeting");
		idlePhase = 6;
		return false;
	}
	if(elapsed > 1500.0) {
		testFail("tows did not finish: " + orderList(idleShip));
		gameSpeed = 1.0;
		return true;
	}
	if(idleShip.orderCount != 1)
		return false;
	double a = flatDistance(idleRoid.position, home.position), b = flatDistance(idleOther.position, home.position);
	testLog("t=" + int(elapsed) + " delivered at " + int(a) + " and " + int(b) + " from home");
	testCheck(a < 500.0 && b < 500.0 && flatDistance(idleRoid.position, idleOther.position) > 80.0, "both objects are at the planet");
	testCheck(isAutoCollecting(idleShip), "Auto-collect is still on");
	idleShip.destroy();
	gameSpeed = 1.0;
	return true;
}
