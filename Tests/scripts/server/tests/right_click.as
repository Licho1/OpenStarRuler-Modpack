// Right-click with a planet or a fleet selected (gui/right_click_target.as).
// Run it with: .\tools\run-tests.ps1 -Filter "right_click.*"
// The clicks and the checks of the menus are in Tests/scripts/client/test_right_click.as and
// only run when the filter names "right_click". This part makes the scene, waits for the
// client part, takes the screenshots and checks what is really built.
import object_creation;
import orbitals;
import resources;
import cargo;
import systems;
import ship_groups;
import Asteroid@ createAsteroid(const vec3d&, Region@ region = null, bool delay = false) from "objects.Asteroid";

const double CLIENT_DONE = 1.01;
const int RICH = 1000000;

uint step = 0;
double stepAt = 0.0;

void next(double elapsed) {
	step += 1;
	stepAt = elapsed;
}

bool finish() {
	step = 0;
	stepAt = 0.0;
	gameSpeed = 1.0;
	return true;
}

Planet@ getHome() {
	return playerEmpire.planetCount == 0 ? null : playerEmpire.planetList[0];
}

void setMoney(int amount) {
	playerEmpire.modRemainingBudget(amount - playerEmpire.RemainingBudget);
}

void prepare() {
	Planet@ home = getHome();
	//A new homeworld can not build orbitals yet in the first seconds of the game
	home.canBuildOrbitals = true;
	home.canBuildAsteroids = true;
	for(uint i = 0, cnt = playerEmpire.fleetCount; i < cnt; ++i)
		playerEmpire.fleets[i].autoFillSupports = false;
	setMoney(RICH);
}

//Starts a view of the client part
void show(Object& obj, double distance, int view) {
	gameSpeed = 1.0;
	testFocusCamera(obj, floor(distance) + double(view) * 0.01);
}

bool clientDone() {
	return abs(gameSpeed - CLIENT_DONE) < 0.001;
}

const Design@ getSupportDesign(Empire& emp) {
	for(uint i = 0, cnt = emp.designCount; i < cnt; ++i) {
		const Design@ dsg = emp.designs[i];
		if(!dsg.obsolete && dsg.newest() is dsg && dsg.hasTag(ST_Support) && !dsg.hasTag(ST_Satellite))
			return dsg;
	}
	return null;
}

const Design@ getFlagshipDesign(Empire& emp) {
	const Design@ best;
	for(uint i = 0, cnt = emp.designCount; i < cnt; ++i) {
		const Design@ dsg = emp.designs[i];
		if(dsg.obsolete || dsg.hasTag(ST_Support) || dsg.hasTag(ST_Station) || dsg.total(SV_SupportCapacity) <= 0)
			continue;
		if(best is null || dsg.size > best.size)
			@best = dsg;
	}
	return best;
}

//One view with a screenshot at the end
bool runView(double elapsed, Object@ obj, double distance, int view, const string& shot) {
	double inStep = elapsed - stepAt;
	switch(step) {
		case 0:
			show(obj, distance, view);
			next(elapsed);
		break;
		case 1:
			if(!clientDone()) {
				if(inStep > 20.0) {
					testFail("the client part did not finish");
					return finish();
				}
				return false;
			}
			gameSpeed = 1.0;
			next(elapsed);
		break;
		case 2:
			if(inStep < 0.5)
				return false;
			if(shot.length != 0)
				testScreenshot(shot);
			next(elapsed);
		break;
		case 3:
			if(inStep < 0.5)
				return false;
			return finish();
	}
	return false;
}

bool prepared = false;
double preparedAt = 0;

//The first test that runs makes the scene
bool isReady(double elapsed) {
	if(prepared) {
		if(elapsed < preparedAt)
			return false;
		preparedAt = 0;
		return true;
	}
	if(elapsed < 3.0)
		return false;
	Planet@ home = getHome();
	prepare();
	const Design@ dsg = getSupportDesign(playerEmpire);
	home.modSupplyCapacity(200);
	for(uint i = 0; i < 12; ++i)
		createShip(home, dsg, playerEmpire, home, free=true);
	prepared = true;
	preparedAt = elapsed + 6.0;
	return false;
}

bool test_among_supports(double elapsed) {
	if(!isReady(elapsed))
		return false;
	return runView(elapsed, getHome(), 220.0, 1, "right_click_among_supports");
}

bool test_on_star(double elapsed) {
	if(!isReady(elapsed))
		return false;
	Object@ star = getHome().region.stars[0];
	return runView(elapsed, star, star.radius * 7.0, 2, "right_click_on_star");
}

bool test_far_icon(double elapsed) {
	if(!isReady(elapsed))
		return false;
	return runView(elapsed, getHome(), 6000.0, 4, "right_click_planet_icon");
}

// {{{ "Build here..." really builds a station next to the object
uint orbitalsBefore = 0;

array<Orbital@> getShipyards() {
	array<Orbital@> list;
	auto@ def = getOrbitalModule("Shipyard");
	DataList@ objs = playerEmpire.getOrbitals();
	Object@ obj;
	while(receive(objs, obj)) {
		Orbital@ orb = cast<Orbital>(obj);
		if(orb !is null && orb.valid && orb.coreModule == def.id)
			list.insertLast(orb);
	}
	return list;
}

Orbital@ built;

bool buildBeside(double elapsed, Object@ obj, double distance, int view, const string& shot) {
	double inStep = elapsed - stepAt;
	switch(step) {
		case 0:
			orbitalsBefore = getShipyards().length;
			@built = null;
			show(obj, distance, view);
			next(elapsed);
		break;
		case 1:
			//The object menu is open for 2 seconds from second 2.5 on
			if(inStep < 3.5)
				return false;
			testScreenshot(shot);
			next(elapsed);
		break;
		case 2: {
			if(!clientDone() && inStep < 20.0)
				return false;
			testCheck(clientDone(), "the client part finished");
			gameSpeed = 1.0;
			next(elapsed);
		} break;
		case 3: {
			auto@ list = getShipyards();
			if(list.length == orbitalsBefore && inStep < 10.0)
				return false;
			testCheck(list.length == orbitalsBefore + 1, "one shipyard was ordered");
			for(uint i = 0, cnt = list.length; i < cnt; ++i) {
				if(built is null || list[i].position.distanceTo(obj.position) < built.position.distanceTo(obj.position))
					@built = list[i];
			}
			if(built is null)
				return finish();
			double dist = built.position.distanceTo(obj.position);
			testLog("shipyard at distance " + dist + " from " + obj.name + " with radius " + obj.radius);
			testCheck(dist > obj.radius + built.radius && dist < obj.radius + 120.0, "the shipyard is next to the object, not in it");
			getHome().modLaborIncome(+20.0);
			gameSpeed = 5.0;
			next(elapsed);
		} break;
		case 4:
			if(built.valid && built.isDisabled && inStep < 120.0)
				return false;
			getHome().modLaborIncome(-20.0);
			testCheck(built.valid && !built.isDisabled, "the shipyard is finished");
			testCheck(built.position.distanceTo(obj.position) < obj.radius + 130.0, "the shipyard stays next to the object");
			return finish();
	}
	return false;
}

Planet@ otherPlanet;
bool test_other_planet(double elapsed) {
	if(!isReady(elapsed))
		return false;
	if(otherPlanet is null) {
		Region@ reg = getHome().region;
		for(uint i = 0, cnt = reg.planetCount; i < cnt; ++i) {
			if(reg.planets[i] !is getHome())
				@otherPlanet = reg.planets[i];
		}
		if(otherPlanet is null) {
			testFail("the home system has only one planet");
			return true;
		}
	}
	return buildBeside(elapsed, otherPlanet, otherPlanet.radius * 14.0, 3, "right_click_other_planet");
}

Asteroid@ roid;
bool test_asteroid(double elapsed) {
	if(!isReady(elapsed))
		return false;
	if(roid is null) {
		Region@ reg = getHome().region;
		vec3d dir = (getHome().position - reg.position).normalized();
		@roid = createAsteroid(reg.position + vec3d(dir.z, 0, -dir.x) * 900.0, reg);
		roid.addAvailable(getResource("Titanium").id, 20.0);
	}
	return buildBeside(elapsed, roid, 200.0, 5, "right_click_asteroid");
}

Orbital@ station;
bool test_station(double elapsed) {
	if(!isReady(elapsed))
		return false;
	if(station is null) {
		Region@ reg = getHome().region;
		vec3d dir = (getHome().position - reg.position).normalized();
		@station = createOrbital(reg.position - vec3d(dir.z, 0, -dir.x) * 900.0, getOrbitalModule("TradeStation"), playerEmpire);
	}
	return buildBeside(elapsed, station, 300.0, 6, "right_click_station");
}

//A station that is made from a ship design
Ship@ platform;
bool test_platform(double elapsed) {
	if(!isReady(elapsed))
		return false;
	if(platform is null) {
		const Design@ design;
		for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
			const Design@ dsg = playerEmpire.designs[i];
			if(!dsg.obsolete && dsg.hasTag(ST_Station) && !dsg.hasTag(ST_Satellite))
				@design = dsg;
		}
		Region@ reg = getHome().region;
		vec3d dir = (getHome().position - reg.position).normalized();
		@platform = createShip(reg.position - dir * 1200.0, design, playerEmpire, free=true);
	}
	return buildBeside(elapsed, platform, 200.0, 11, "right_click_platform");
}
// }}}

bool test_selected_planet(double elapsed) {
	if(!isReady(elapsed))
		return false;
	return runView(elapsed, getHome(), 350.0, 10, "");
}

bool test_no_money(double elapsed) {
	if(!isReady(elapsed))
		return false;
	if(step == 0)
		setMoney(-RICH);
	if(!runView(elapsed, getHome(), 350.0, 7, "right_click_no_money"))
		return false;
	setMoney(RICH);
	return true;
}

Ship@ ownFleet;
Ship@ enemyFleet;
double fleetsAt = 0;
bool test_fleet(double elapsed) {
	if(!isReady(elapsed))
		return false;
	if(ownFleet is null) {
		Region@ reg = getHome().region;
		Empire@ enemy;
		for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
			if(getEmpire(i).major && getEmpire(i) !is playerEmpire)
				@enemy = getEmpire(i);
		}
		vec3d dir = (getHome().position - reg.position).normalized();
		vec3d at = reg.position - dir * 1500.0;
		@ownFleet = createShip(at, getFlagshipDesign(playerEmpire), playerEmpire, free=true);
		@enemyFleet = createShip(at + vec3d(130.0, 0, 0), getFlagshipDesign(enemy), enemy, free=true);
		for(uint i = 0; i < 6; ++i) {
			createShip(ownFleet, getSupportDesign(playerEmpire), playerEmpire, ownFleet, free=true);
			createShip(enemyFleet, getSupportDesign(enemy), enemy, enemyFleet, free=true);
		}
		ownFleet.autoFillSupports = false;
		fleetsAt = elapsed + 5.0;
	}
	if(elapsed < fleetsAt)
		return false;
	return runView(elapsed, ownFleet, 350.0, 8, "right_click_enemy_support");
}

bool test_nothing_selected(double elapsed) {
	if(!isReady(elapsed))
		return false;
	return runView(elapsed, getHome(), 350.0, 9, "");
}
