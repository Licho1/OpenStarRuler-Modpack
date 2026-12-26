// Orbitals limited to one per system, planet or empire also count while they are under
// construction (shared/orbital_limits.as). The server refuses a second order.
// Run it with: .\tools\run-tests.ps1 -Filter "orbital_limits.*"
import orbital_limits;
import empire_state;
import orbitals;
import systems;
import object_creation;
import regions.regions;
import int getUnlockTag(const string& ident, bool create = true) from "unlock_tags";

uint step = 0;
double stepAt = 0.0;
int moneyBefore = 0;
Region@ otherSystem;
vec3d far;
Orbital@ foreign;

void next(double elapsed) {
	step += 1;
	stepAt = elapsed;
}

bool finish() {
	step = 0;
	stepAt = 0.0;
	gameSpeed = 1.0;
	restoreEmpireState();
	return true;
}

Planet@ getHome() {
	if(playerEmpire.planetCount == 0)
		return null;
	return playerEmpire.planetList[0];
}

vec3d besideHome(double offset = 0.0) {
	Planet@ home = getHome();
	return home.position + vec3d(home.radius * 4.0 + offset, 0, offset);
}

void prepare() {
	Planet@ home = getHome();
	home.canBuildOrbitals = true;
	array<string> tags = {"SolarOrbitalUnlock", "DefenseSatelliteUnlock"};
	for(uint i = 0; i < tags.length; ++i)
		playerEmpire.setTagUnlocked(getUnlockTag(tags[i]), true);
	for(uint i = 0, cnt = playerEmpire.fleetCount; i < cnt; ++i)
		playerEmpire.fleets[i].autoFillSupports = false;
	takeEmpireState();
	playerEmpire.modEnergyStored(100000.0 - playerEmpire.EnergyStored);
	destroyOwnOrbitals("SolarOrbital");
	destroyOwnOrbitals("DefenseSatellite");
	destroyOwnOrbitals("SenatorialPalace");
}

Orbital@ findOrbital(const OrbitalModule@ def, Region@ region, bool finished = false) {
	DataList@ objs = playerEmpire.getOrbitals();
	Object@ obj;
	Orbital@ found;
	while(receive(objs, obj)) {
		Orbital@ orb = cast<Orbital>(obj);
		if(orb !is null && orb.valid && orb.coreModule == def.id && getRegion(orb.position) is region
				&& (!finished || !orb.isDisabled))
			@found = orb;
	}
	return found;
}

uint countOrbitals(const OrbitalModule@ def) {
	uint count = 0;
	DataList@ objs = playerEmpire.getOrbitals();
	Object@ obj;
	while(receive(objs, obj)) {
		Orbital@ orb = cast<Orbital>(obj);
		if(orb !is null && orb.valid && orb.coreModule == def.id)
			++count;
	}
	return count;
}

void checkQueue(const OrbitalModule@ def, uint expected, const string& text) {
	testCheck(getHome().constructionCount == expected && countOrbitals(def) == expected,
		text + ": " + getHome().constructionCount + " in the queue, " + countOrbitals(def) + " orbitals");
}

Empire@ getOtherEmpire() {
	for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
		Empire@ emp = getEmpire(i);
		if(emp.valid && emp.major && emp !is playerEmpire)
			return emp;
	}
	return null;
}

bool test_one_per_system(double elapsed) {
	Planet@ home = getHome();
	if(home is null)
		return elapsed > 30.0;
	auto@ def = getOrbitalModule("SolarOrbital");
	double inStep = elapsed - stepAt;
	switch(step) {
		case 0: {
			const SystemDesc@ sys = getSystem(home.region);
			for(uint i = 0, cnt = sys.adjacent.length; i < cnt; ++i)
				getSystem(sys.adjacent[i]).object.grantVision(playerEmpire);
			if(elapsed < 3.0 || !hasBudgetTime(40.0))
				return false;
			prepare();
			for(uint i = 0, cnt = sys.adjacent.length; i < cnt && otherSystem is null; ++i) {
				Region@ reg = getSystem(sys.adjacent[i]).object;
				far = reg.position + vec3d(reg.radius * 0.7, 0, 0);
				if(canBuildOrbital(home, far, true))
					@otherSystem = reg;
			}
			testCheck(otherSystem !is null, "there is a second system to build in");
			if(otherSystem is null)
				return finish();
			//Two orders in the same frame
			moneyBefore = playerEmpire.RemainingBudget;
			home.buildOrbital(def.id, besideHome());
			home.buildOrbital(def.id, besideHome(20.0));
			next(elapsed);
		} break;
		case 1: {
			if(inStep < 2.0)
				return false;
			checkQueue(def, 1, "two orders in one frame give one engine");
			int paid = moneyBefore - playerEmpire.RemainingBudget;
			testCheck(paid > 0 && paid < def.buildCost * 1.5, "only one engine is paid: " + paid);
			home.modLaborIncome(+0.2);
			next(elapsed);
		} break;
		case 2:
			if(home.constructionProgress <= 0.05) {
				if(inStep < 30.0)
					return false;
				testFail("the construction makes no progress");
				return finish();
			}
			moneyBefore = playerEmpire.RemainingBudget;
			home.buildOrbital(def.id, besideHome(20.0));
			next(elapsed);
		break;
		case 3:
			if(inStep < 1.0)
				return false;
			checkQueue(def, 1, "refused while the first is under construction");
			testCheck(moneyBefore == playerEmpire.RemainingBudget, "a refused order costs nothing");
			home.modLaborIncome(-0.2);
			//An unfinished engine of another empire is not our limit
			@foreign = createOrbital(far + vec3d(30, 0, 30), def, getOtherEmpire(), disabled=true);
			home.buildOrbital(def.id, far);
			next(elapsed);
		break;
		case 4:
			if(inStep < 1.0)
				return false;
			checkQueue(def, 2, "allowed in another system, beside an unfinished engine of another empire");
			home.cancelConstruction(home.constructionID[0]);
			next(elapsed);
		break;
		case 5:
			if(inStep < 1.0)
				return false;
			checkQueue(def, 1, "the first one is canceled");
			home.buildOrbital(def.id, besideHome());
			next(elapsed);
		break;
		case 6: {
			if(inStep < 1.0)
				return false;
			checkQueue(def, 2, "allowed again after the first is canceled");
			Orbital@ orb = findOrbital(def, home.region);
			if(orb is null)
				return finish();
			orb.destroy();
			next(elapsed);
		} break;
		case 7:
			if(inStep < 1.0)
				return false;
			//The destroyed one waits in the queue behind the engine in the other system
			testCheck(countOrbitals(def) == 1, "the unfinished engine is destroyed");
			home.buildOrbital(def.id, besideHome());
			next(elapsed);
		break;
		case 8:
			if(inStep < 1.0)
				return false;
			testCheck(countOrbitals(def) == 2 && findOrbital(def, home.region) !is null, "allowed again after the first is destroyed");
			home.modLaborIncome(+500.0);
			next(elapsed);
		break;
		case 9:
			if(home.constructionCount != 0 || findOrbital(def, home.region, true) is null || findOrbital(def, otherSystem, true) is null) {
				if(inStep < 30.0)
					return false;
				testFail("the engines are not finished: " + home.constructionCount + " in the queue");
				return finish();
			}
			checkEngines(def);
			//A repeating queue does not start a second one
			findOrbital(def, home.region).destroy();
			next(elapsed);
		break;
		case 10:
			if(inStep < 2.0)
				return false;
			home.setRepeating(true);
			home.buildOrbital(def.id, besideHome());
			next(elapsed);
		break;
		case 11:
			if(inStep < 5.0)
				return false;
			testCheck(home.constructionCount == 0, "nothing is repeated: " + home.constructionCount);
			checkEngines(def);
			home.setRepeating(false);
			home.modLaborIncome(-500.0);
			findOrbital(def, home.region).destroy();
			findOrbital(def, otherSystem).destroy();
			foreign.destroy();
			return finish();
	}
	return false;
}

void checkEngines(const OrbitalModule@ def) {
	testCheck(countOrbitals(def) == 2 && findOrbital(def, getHome().region, true) !is null
		&& findOrbital(def, otherSystem, true) !is null, "one finished engine in each system: " + countOrbitals(def));
}

bool test_one_per_planet_and_empire(double elapsed) {
	Planet@ home = getHome();
	if(home is null)
		return elapsed > 30.0;
	auto@ def = getOrbitalModule("DefenseSatellite");
	auto@ palace = getOrbitalModule("SenatorialPalace");
	double inStep = elapsed - stepAt;
	switch(step) {
		case 0:
			if(elapsed < 2.0)
				return false;
			prepare();
			testCheck(home.region.getOrbitObject(besideHome()) is home, "the point is in the orbit of the homeworld");
			home.buildOrbital(def.id, besideHome());
			home.buildOrbital(def.id, besideHome(20.0));
			testCheck(!isEmpireLimitReached(playerEmpire, palace), "the empire can have a palace");
			@foreign = createOrbital(besideHome(40.0), palace, playerEmpire, disabled=true);
			testCheck(!isEmpireLimitReached(getOtherEmpire(), palace), "another empire can still have a palace");
			next(elapsed);
		break;
		case 1:
			if(inStep < 2.0)
				return false;
			checkQueue(def, 1, "two satellites at one planet give one");
			testCheck(isEmpireLimitReached(playerEmpire, palace), "a palace under construction reaches the limit");
			home.cancelConstruction(home.constructionID[0]);
			foreign.destroy();
			next(elapsed);
		break;
		case 2:
			if(inStep < 2.0)
				return false;
			testCheck(!isEmpireLimitReached(playerEmpire, palace), "a destroyed palace frees the limit");
			home.buildOrbital(def.id, besideHome());
			next(elapsed);
		break;
		case 3:
			if(inStep < 1.0)
				return false;
			checkQueue(def, 1, "a new satellite after the first is canceled");
			home.cancelConstruction(home.constructionID[0]);
			return finish();
	}
	return false;
}

uint rounds = 0;
uint doubled = 0;

//Orders that reach the server at once. A new orbital gets its module a moment after it is created.
bool test_orders_at_once(double elapsed) {
	Planet@ home = getHome();
	if(home is null)
		return elapsed > 30.0;
	auto@ def = getOrbitalModule("SolarOrbital");
	double inStep = elapsed - stepAt;
	if(step == 0) {
		Region@ reg = getSystem(getSystem(home.region).adjacent[0]).object;
		reg.grantVision(playerEmpire);
		if(elapsed < 3.0)
			return false;
		prepare();
		far = reg.position + vec3d(reg.radius * 0.7, 0, 0);
		testCheck(canBuildOrbital(home, far, true), "the homeworld can build in the other system");
		gameSpeed = 5.0;
		next(elapsed);
	}
	else if(step == 1) {
		for(uint i = 0; i < 5; ++i)
			home.buildOrbital(def.id, rounds % 2 == 0 ? besideHome(20.0 * i) : far + vec3d(20.0 * i, 0, 0));
		next(elapsed);
	}
	else if(step == 2) {
		if(inStep < 1.0)
			return false;
		if(home.constructionCount != 1 || countOrbitals(def) != 1)
			++doubled;
		while(home.constructionCount != 0)
			home.cancelConstruction(home.constructionID[0]);
		next(elapsed);
	}
	else if(inStep >= 1.0) {
		if(++rounds >= 30) {
			testCheck(doubled == 0, "only one of five orders is accepted, wrong in " + doubled + " of " + rounds + " rounds");
			return finish();
		}
		step = 1;
	}
	return false;
}
