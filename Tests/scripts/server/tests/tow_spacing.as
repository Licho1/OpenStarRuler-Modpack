// Dropped asteroids and artifacts keep their distance from planets and from each other.
import tractor_tow;
import artifacts;
import tests.tractor_tow;
import orders.tow_spots;
import Artifact@ createArtifact(const vec3d&, const ArtifactType@, Region@ region = null) from "objects.Artifact";

const uint SPACING_SHIPS = 3;
const uint SPACING_CARGO = 9;

array<Ship@> spacingShips;
array<Object@> spacingCargo;
Planet@ spacingPlanet;
uint spacingPhase = 0;
double spacingDone = 0;
bool spacingShot = false;

double flatGap(Object@ a, Object@ b) {
	return flatDistance(a.position, b.position);
}

//Checks every delivered object against the planets of the system and against each other.
void checkSpacing(const string& when, double minGap) {
	Region@ reg = spacingPlanet.region;
	double closest = INFINITY, closestPlanet = INFINITY;
	for(uint i = 0; i < spacingCargo.length; ++i) {
		Object@ obj = spacingCargo[i];
		testLog(when + ": " + obj.name + " is " + int(flatGap(obj, spacingPlanet)) + " from the planet");
		testCheck(obj.region is reg, when + ": " + obj.name + " is in the planet's system");
		testCheck(flatGap(obj, spacingPlanet) > spacingPlanet.OrbitSize,
			when + ": " + obj.name + " is outside the gravity well (" + int(flatGap(obj, spacingPlanet)) + ")");
		testCheck(flatGap(obj, spacingPlanet) < 1000.0,
			when + ": " + obj.name + " is still near the planet (" + int(flatGap(obj, spacingPlanet)) + ")");
		for(uint n = 0, ncnt = reg.planetCount; n < ncnt; ++n) {
			Planet@ pl = reg.planets[n];
			closestPlanet = min(closestPlanet, flatGap(obj, pl) - pl.radius - obj.radius);
		}
		for(uint n = i + 1; n < spacingCargo.length; ++n)
			closest = min(closest, flatGap(obj, spacingCargo[n]));
	}
	testLog(when + ": smallest distance between dropped objects " + int(closest) + ", to a planet surface " + int(closestPlanet));
	testCheck(closest > minGap, when + ": dropped objects are apart (" + int(closest) + ")");
	testCheck(closestPlanet > 40.0, when + ": no dropped object is at a planet (" + int(closestPlanet) + ")");
}

//Three ships tow nine objects from the same direction to the same point next to one planet.
bool test_objects_at_one_planet_do_not_overlap(double elapsed) {
	if(spacingPhase == 0) {
		@spacingPlanet = getHome();
		if(spacingPlanet is null)
			return true;
		Region@ reg = spacingPlanet.region;
		vec3d dir = (spacingPlanet.position - reg.position).normalized();
		vec3d start = spacingPlanet.position + dir * 500.0;
		for(uint i = 0; i < SPACING_SHIPS; ++i) {
			Ship@ ship = spawnTractor(start + vec3d(double(i) * 60.0, 0, 0));
			if(ship is null)
				return true;
			ship.modMass(-0.85 * ship.getBaseMass());
			spacingShips.insertLast(ship);
		}
		for(uint i = 0; i < SPACING_CARGO; ++i) {
			vec3d pos = start + dir * (100.0 + 50.0 * double(i / 3)) + vec3d(double(i % 3) * 60.0, 0, 0);
			if(i % 2 == 0)
				spacingCargo.insertLast(spawnAsteroid(pos, reg));
			else
				spacingCargo.insertLast(createArtifact(pos, getArtifactType("Comet"), reg));
		}
		gameSpeed = 10.0;
		spacingPhase = 1;
		return false;
	}
	if(spacingPhase == 1) {
		for(uint i = 0; i < spacingShips.length; ++i) {
			if(getTractorAbilityId(spacingShips[i]) == -1) {
				testCheck(elapsed < 60.0, "ships have a tractor beam");
				return elapsed >= 60.0;
			}
		}
		for(uint i = 0; i < spacingCargo.length; ++i) {
			vec3d dest = getTowDropPoint(spacingPlanet, spacingCargo[i].position);
			spacingShips[i % SPACING_SHIPS].addTowOrder(spacingCargo[i], dest, i >= SPACING_SHIPS);
		}
		spacingPhase = 2;
		spacingDone = elapsed;
		return false;
	}
	if(spacingPhase == 2) {
		if(elapsed - spacingDone < 10.0)
			return false;
		for(uint i = 0; i < spacingShips.length; ++i) {
			if(!spacingShips[i].hasOrders)
				continue;
			if(elapsed > 4000.0) {
				testFail("tows did not finish");
				gameSpeed = 1.0;
				return true;
			}
			return false;
		}
		testLog("all delivered at t=" + int(elapsed));
		spacingPhase = 3;
		spacingDone = elapsed;
		return false;
	}
	if(spacingPhase == 3) {
		if(elapsed - spacingDone < 10.0)
			return false;
		checkSpacing("after delivery", 80.0);
		testFocusCamera(spacingPlanet, 1400.0);
		spacingPhase = 4;
		return false;
	}
	if(!spacingShot && elapsed - spacingDone > 60.0) {
		testScreenshot("tow_spacing_planet");
		spacingShot = true;
		//From here on nothing happens except that the planet moves on its orbit
		gameSpeed = 30.0;
	}
	//The planet moves several hundred units in this time
	if(elapsed - spacingDone < 1500.0)
		return false;
	checkSpacing("1500 s later", 80.0);
	gameSpeed = 1.0;
	return true;
}

//A point in open space is used as it is. If something is there, the nearest free point is used.
void test_open_space_spot() {
	Region@ reg = getHome().region;
	vec3d dest = reg.position + vec3d(0, 0, reg.radius * 3.0);
	Object@ first = spawnAsteroid(dest + vec3d(0, 0, 5000.0), null);
	Object@ second = spawnAsteroid(dest + vec3d(0, 0, 5200.0), null);
	TowSpot@ a = reserveTowSpot(first, makeTowAim(dest));
	TowSpot@ b = reserveTowSpot(second, makeTowAim(dest));
	testCheck(a.planet is null && flatDistance(a.position, dest) < 0.1, "free point is used as it is");
	double gap = flatDistance(a.position, b.position);
	testCheck(gap >= TOW_SPACING - 0.1 && gap < TOW_SPACING + 40.0, "second object gets the next free point (" + int(gap) + ")");
	freeTowSpot(a);
	freeTowSpot(b);
	testCheck(towSpots.find(a) < 0 && towSpots.find(b) < 0, "spots are free again");
	first.destroy();
	second.destroy();
}

//An object dropped into a system without a planet as target goes onto a planet's orbit,
//and a full orbit still gives a spot outside the planet's gravity well.
void test_system_and_full_orbit_spots() {
	Region@ reg = getHome().region;
	vec3d dest = getTowDropPoint(reg, reg.position + vec3d(reg.radius * 2.0, 0, 0));
	TowSpot@ aim = makeTowAim(dest);
	testCheck(aim.planet !is null, "drop point of a system is on a planet's orbit");
	if(aim.planet is null)
		return;

	array<Object@> roids;
	array<TowSpot@> spots;
	for(uint i = 0; i < 60; ++i) {
		Object@ roid = spawnAsteroid(reg.position + vec3d(double(i) * 50.0, 0, reg.radius * 4.0), null);
		roids.insertLast(roid);
		spots.insertLast(reserveTowSpot(roid, aim));
	}
	double closest = INFINITY, closestPlanet = INFINITY;
	for(uint i = 0; i < spots.length; ++i) {
		closestPlanet = min(closestPlanet, flatDistance(spots[i].position, aim.planet.position));
		for(uint n = i + 1; n < spots.length; ++n)
			closest = min(closest, flatDistance(spots[i].position, spots[n].position));
	}
	testLog("60 spots on an orbit of " + int(aim.orbitRadius) + ": smallest distance " + int(closest)
		+ ", nearest to the planet " + int(closestPlanet));
	testCheck(closestPlanet > aim.planet.OrbitSize, "no spot is in the gravity well");
	testCheck(closest > 25.0, "spots do not overlap on a full orbit (" + int(closest) + ")");
	for(uint i = 0; i < spots.length; ++i) {
		freeTowSpot(spots[i]);
		roids[i].destroy();
	}
}
