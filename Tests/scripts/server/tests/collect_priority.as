// Auto-collect takes cargo in this order: parts of the Revenant, other artifacts,
// asteroids without ore, asteroids with ore. The nearest of a kind first.
import tractor_tow;
import artifacts;
import cargo;
import systems;
import tests.tractor_tow;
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
uint prioPhase = 0;

//The kinds are placed so that the least wanted one is the nearest to the ship
bool test_choice_order(double elapsed) {
	Planet@ home = getHome();
	if(prioPhase == 0) {
		Region@ reg = freeNeighbour(home.region);
		if(reg is null) {
			testLog("no free system next to home, test skipped");
			return true;
		}
		reg.ExploredMask |= playerEmpire.mask;
		vec3d dir = (home.region.position - reg.position).normalized();
		vec3d start = reg.position + dir * reg.radius * 0.6;
		@prioShip = spawnTractor(start);
		placed.insertLast(createArtifact(start - dir * 900.0, getArtifactType("RevenantCore"), reg));
		placed.insertLast(createArtifact(start - dir * 600.0, getArtifactType("Telescope"), reg));
		placed.insertLast(resourceAsteroid(start - dir * 400.0 + vec3d(50.0, 0, 0), reg));
		placed.insertLast(spawnAsteroid(start - dir * 200.0, reg));
		prioPhase = 1;
		return false;
	}
	if(getTractorAbilityId(prioShip) == -1)
		return elapsed > 60.0;
	//Auto-collect only takes cargo the empire has seen
	bool seen = true;
	for(uint i = 0; i < placed.length; ++i) {
		if(!placed[i].isVisibleTo(playerEmpire) && !placed[i].isKnownTo(playerEmpire))
			seen = false;
	}
	if(!seen) {
		if(elapsed < 60.0)
			return false;
		testFail("the ship does not see the placed cargo");
		return true;
	}

	for(uint i = 0; i < placed.length; ++i)
		testCheck(getTowPriority(placed[i]) == int(i), KIND_NAMES[i] + " has priority " + i + ", not " + getTowPriority(placed[i]));

	//Each search takes the best cargo that is left. Natural cargo of the map can come in between,
	//but the kinds of the picks never go back to a more wanted kind.
	array<TowOrder@> orders;
	int lastPriority = -1;
	uint nextPlaced = 0;
	for(uint n = 0; n < 60 && nextPlaced < placed.length; ++n) {
		//A typed null: a plain null makes the script compiler crash on the overloads
		Object@ none;
		TowOrder@ ord = TowOrder(none, vec3d(), false, true);
		orders.insertLast(ord);
		if(!ord.findWork(prioShip)) {
			testFail("search " + n + " found nothing");
			break;
		}
		Object@ cargo = ord.cargo;
		int priority = getTowPriority(cargo);
		testCheck(priority >= lastPriority, "search " + n + " took a " + KIND_NAMES[priority] + " after a " + KIND_NAMES[max(lastPriority, 0)]);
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

//A real Auto-collect order picks up the Revenant part first, although the ore asteroid is nearest
bool test_autocollect_takes_revenant_part_first(double elapsed) {
	if(prioPhase == 1) {
		prioShip.addAutoCollectOrder();
		gameSpeed = 5.0;
		prioPhase = 2;
		return false;
	}
	if(prioPhase != 2)
		return true;
	bool disabled = false;
	Object@ held = getTractorHeld(prioShip, getTractorAbilityId(prioShip), disabled);
	if(!prioShip.valid) {
		testFail("the test ship was destroyed");
		gameSpeed = 1.0;
		return true;
	}
	if(held is null) {
		if(elapsed > 600.0) {
			testFail("the ship did not pick up anything");
			gameSpeed = 1.0;
			return true;
		}
		return false;
	}
	testLog("picked up " + held.name + " at t=" + int(elapsed));
	testCheck(getTowPriority(held) == 0, "the first pickup is a Revenant part, not a " + KIND_NAMES[getTowPriority(held)]);
	prioShip.addMoveOrder(prioShip.position);
	gameSpeed = 1.0;
	return true;
}
