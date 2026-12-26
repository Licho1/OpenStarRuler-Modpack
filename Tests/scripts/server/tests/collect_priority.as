// Auto-collect takes cargo in this order: parts of the Revenant, other artifacts,
// asteroids without ore, asteroids with ore. The nearest of a kind first.
import tractor_tow;
import artifacts;
import cargo;
import systems;
import tests.tractor_tow;
import scene;
from orders.TowOrder import TowOrder;
import int getTowPriority(Object@ obj) from "orders.TowOrder";
import Artifact@ createArtifact(const vec3d&, const ArtifactType@, Region@ region = null) from "objects.Artifact";
import Asteroid@ createAsteroid(const vec3d&, Region@ region = null, bool delay = false) from "objects.Asteroid";

const array<string> KIND_NAMES = {"Revenant part", "artifact", "asteroid with resources", "asteroid with ore"};

Region@ freeNeighbour(Region@ home) {
	auto@ sys = getSystem(home.SystemId);
	for(uint i = 0; i < sys.adjacent.length; ++i) {
		Region@ reg = getSystem(sys.adjacent[i]).object;
		if(reg.PlanetsMask == 0)
			return reg;
	}
	return null;
}

Asteroid@ resourceAsteroid(const vec3d& pos, Region@ reg) {
	Asteroid@ roid = createAsteroid(pos, reg, true);
	roid.addAvailable(getDistributedAsteroidResource().id, 10.0);
	roid.initMesh();
	return roid;
}

Ship@ prioShip;
array<Object@> placed;
double sceneAt = -1;
bool sceneReady = false;

//A tractor ship in a system next to home, with one cargo of each kind. The least wanted one is the
//nearest to the ship. Returns true when the ship can work and the empire sees all of them.
bool prepareScene(double elapsed) {
	if(sceneReady)
		return true;
	if(prioShip is null) {
		Region@ home = getHome().region;
		Region@ reg = freeNeighbour(home);
		if(reg is null) {
			testFail("there is no free system next to home");
			return false;
		}
		//Remnants destroy the ship
		removeForeignForces(reg);
		reg.ExploredMask |= playerEmpire.mask;
		//A line beside the star, so the star is not between the ship and the cargo
		vec3d dir = (home.position - reg.position).normalized();
		vec3d side(-dir.z, 0, dir.x);
		vec3d start = reg.position + dir * reg.radius * 0.6 + side * 450.0;
		@prioShip = spawnTractor(start);
		placed.insertLast(createArtifact(start - side * 900.0, getArtifactType("RevenantCore"), reg));
		placed.insertLast(createArtifact(start - side * 600.0, getArtifactType("Telescope"), reg));
		placed.insertLast(resourceAsteroid(start - side * 400.0 + dir * 50.0, reg));
		placed.insertLast(spawnAsteroid(start - side * 200.0, reg));
		sceneAt = elapsed;
		return false;
	}
	//Auto-collect only takes cargo the empire has seen
	string unseen;
	for(uint i = 0; i < placed.length; ++i) {
		if(!isSeen(placed[i]))
			unseen += " " + KIND_NAMES[i];
	}
	if(getTractorAbilityId(prioShip) != -1 && unseen.length == 0) {
		sceneReady = true;
		return true;
	}
	if(elapsed > sceneAt + 60.0)
		testFail("the ship has no tractor beam or does not see all placed cargo, not seen:" + unseen + describeShip());
	return false;
}

//The failure of prepareScene() ends the test
bool isSceneLost(double elapsed) {
	return !sceneReady && (prioShip is null || elapsed > sceneAt + 60.0);
}

bool isSeen(Object@ obj) {
	return obj.isVisibleTo(playerEmpire) || obj.isKnownTo(playerEmpire);
}

string describeShip() {
	if(prioShip is null)
		return "";
	bool disabled = false;
	Object@ held = getTractorHeld(prioShip, getTractorAbilityId(prioShip), disabled);
	Object@ target = prioShip.valid && prioShip.hasOrders ? prioShip.orderTarget[0] : null;
	Object@ part = placed[0];
	string text = " (ship: valid " + prioShip.valid + ", system " + nameOf(prioShip.region) + ", speed " + prioShip.velocity.length + ", in combat " + prioShip.inCombat
		+ ", orders " + prioShip.orderCount + ", goes for " + nameOf(target) + (target is null ? "" : " at " + int(target.position.distanceTo(prioShip.position)))
		+ ", holds " + nameOf(held) + ", beam off " + disabled
		+ "; Revenant part: valid " + part.valid + ", seen " + isSeen(part) + ", system " + nameOf(part.region) + ", at " + int(part.position.distanceTo(prioShip.position)) + ", speed " + part.velocity.length;
	if(part.region !is null)
		text += ", planets of empires " + part.region.PlanetsMask + ", trade of empires " + part.region.TradeMask;
	text += "; near:";
	array<Object@>@ objs = findInBox(prioShip.position - vec3d(1500), prioShip.position + vec3d(1500));
	uint count = 0;
	for(uint i = 0, cnt = objs.length; i < cnt && count < 8; ++i) {
		if((objs[i].isShip || objs[i].isOrbital) && objs[i] !is prioShip) {
			text += " " + objs[i].name + " of " + objs[i].owner.name + " at " + int(objs[i].position.distanceTo(prioShip.position)) + ";";
			++count;
		}
	}
	return text + ")";
}

string nameOf(Object@ obj) {
	return obj is null ? "nothing" : obj.name;
}

//IDs of all cargo that Auto-collect may choose from now
void getSeenCargo(set_int& ids) {
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		Region@ reg = getSystem(i).object;
		if(reg.ExploredMask & playerEmpire.mask == 0)
			continue;
		array<Object@>@ objs = findInBox(reg.position - vec3d(reg.radius), reg.position + vec3d(reg.radius));
		for(uint n = 0, ncnt = objs.length; n < ncnt; ++n) {
			if((objs[n].isArtifact || objs[n].isAsteroid) && isSeen(objs[n]))
				ids.insert(objs[n].id);
		}
	}
}

bool test_choice_order(double elapsed) {
	if(!prepareScene(elapsed))
		return isSceneLost(elapsed);

	for(uint i = 0; i < placed.length; ++i)
		testCheck(getTowPriority(placed[i]) == int(i), KIND_NAMES[i] + " has priority " + i + ", not " + getTowPriority(placed[i]));

	//Each search takes the best cargo that is left. Natural cargo of the map can come in between,
	//but the kinds of the picks never go back to a more wanted kind.
	//The game runs on while this function works, and the ship has just arrived. Natural cargo that
	//it sees for the first time between two searches can be of any kind.
	set_int seen;
	getSeenCargo(seen);
	array<TowOrder@> orders;
	int lastPriority = -1;
	uint nextPlaced = 0;
	for(uint n = 0; n < 60 && nextPlaced < placed.length; ++n) {
		//A typed null: a plain null makes the script compiler crash on the overloads
		Object@ none;
		TowOrder@ ord = TowOrder(none, vec3d(), false, true);
		orders.insertLast(ord);
		if(!ord.findWork(prioShip)) {
			testFail("search " + n + " found nothing" + describeShip());
			break;
		}
		Object@ cargo = ord.cargo;
		int priority = getTowPriority(cargo);
		if(!seen.contains(cargo.id)) {
			testLog("search " + n + ": " + KIND_NAMES[priority] + " " + cargo.name + ", seen only after the first search");
			continue;
		}
		testCheck(priority >= lastPriority, "search " + n + " took a " + KIND_NAMES[priority] + " after a " + KIND_NAMES[max(lastPriority, 0)]
			+ ": " + cargo.name + " in " + nameOf(cargo.region) + ", " + int(cargo.position.distanceTo(prioShip.position)) + " from the ship");
		lastPriority = priority;
		int index = placed.find(cargo);
		if(index >= 0) {
			testLog("search " + n + ": " + KIND_NAMES[index] + " " + cargo.name + ", " + int(cargo.position.distanceTo(prioShip.position)) + " from the ship");
			testCheck(index == int(nextPlaced), "placed cargo taken in order: got " + KIND_NAMES[index] + ", want " + KIND_NAMES[nextPlaced]);
			nextPlaced = index + 1;
		}
	}
	testCheck(nextPlaced == placed.length, "all placed cargo was taken");
	for(uint i = 0; i < orders.length; ++i)
		orders[i].destroy();
	return true;
}

double collectAt = -1;

bool endCollect() {
	if(prioShip.valid)
		prioShip.addMoveOrder(prioShip.position);
	gameSpeed = 1.0;
	return true;
}

//A real Auto-collect order picks up the Revenant part first, although the ore asteroid is nearest
bool test_autocollect_takes_revenant_part_first(double elapsed) {
	if(!prepareScene(elapsed))
		return isSceneLost(elapsed);
	if(collectAt < 0) {
		prioShip.addAutoCollectOrder();
		gameSpeed = 5.0;
		collectAt = elapsed;
		return false;
	}
	if(!prioShip.valid) {
		testFail("the test ship was destroyed after " + int(elapsed - collectAt) + " s" + describeShip());
		return endCollect();
	}
	bool disabled = false;
	Object@ held = getTractorHeld(prioShip, getTractorAbilityId(prioShip), disabled);
	if(held is null) {
		if(elapsed < collectAt + 500.0)
			return false;
		testFail("the ship did not pick up anything" + describeShip());
		return endCollect();
	}
	testLog("picked up " + held.name + " at t=" + int(elapsed - collectAt));
	testCheck(getTowPriority(held) == 0, "the first pickup is a Revenant part, not a " + KIND_NAMES[getTowPriority(held)]);
	return endCollect();
}
