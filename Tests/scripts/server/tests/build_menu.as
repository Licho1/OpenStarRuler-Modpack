// The right-click build menus offer only what can be built and paid now
// (shared/build_options.as), and orbitals show the energy that they really give
// (shared/orbital_energy.as).
// Run it with: .\tools\run-tests.ps1 -Filter "build_menu.*"
// The GUI part (open the menus and panels, read their text) is in
// Tests/scripts/client/test_build_menu.as and only runs when the filter names "build_menu".
import build_options;
import empire_state;
import orbital_energy;
import orbitals;
import resources;
import cargo;
import attributes;
import systems;
import object_creation;
import regions.regions;
import util.design_export;
import util.design_resize;
import design_settings;
import int getUnlockTag(const string& ident, bool create = true) from "unlock_tags";
import Asteroid@ createAsteroid(const vec3d&, Region@ region = null, bool delay = false) from "objects.Asteroid";

const string ENGINE = "SolarOrbital";
const int RICH = 1000000;

//Views of the client part, see test_build_menu.as
const double VIEW_ENGINE_OFFERED = 201.0;
const double VIEW_ENGINE_HIDDEN = 202.0;
const double VIEW_NO_MENU = 203.0;
const double VIEW_ENERGY = 204.0;
const double VIEW_BASE_OFFERED = 205.0;
const double VIEW_BASE_HIDDEN = 206.0;
const double VIEW_IN_DEBT = 207.0;
const double VIEW_TAB_IN_DEBT = 208.0;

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
	restoreEmpireState();
	return true;
}

Planet@ getHome() {
	if(playerEmpire.planetCount == 0)
		return null;
	return playerEmpire.planetList[0];
}

vec3d besideHome() {
	Planet@ home = getHome();
	return home.position + vec3d(home.radius * 4.0, 0, 0);
}

void setMoney(int amount) {
	playerEmpire.modRemainingBudget(amount - playerEmpire.RemainingBudget);
}

void setEnergy(double amount) {
	playerEmpire.modEnergyStored(amount - playerEmpire.EnergyStored);
}

void setFTL(double amount) {
	playerEmpire.modFTLStored(amount - playerEmpire.FTLStored);
}

void setInfluence(int amount) {
	playerEmpire.modInfluence(amount - playerEmpire.Influence);
}

void setOre(double amount) {
	Planet@ home = getHome();
	auto@ ore = getCargoType("Ore");
	double have = home.getCargoStored(ore.id);
	if(have > amount)
		home.consumeCargo(ore.id, have - amount, partial=true);
	else if(have < amount)
		home.addCargo(ore.id, amount - have);
}

void unlock(const string& tag) {
	playerEmpire.setTagUnlocked(getUnlockTag(tag), true);
}

//Orders that the fleets make themselves would change the budget during a test
void stopAutoBuy() {
	for(uint i = 0, cnt = playerEmpire.fleetCount; i < cnt; ++i)
		playerEmpire.fleets[i].autoFillSupports = false;
}

void prepare() {
	Planet@ home = getHome();
	//A new homeworld can not build orbitals yet in the first seconds of the game
	home.canBuildOrbitals = true;
	home.canBuildAsteroids = true;
	unlock("SolarOrbitalUnlock");
	stopAutoBuy();
	takeEmpireState();
	destroyOwnOrbitals(ENGINE);
}

void clearQueue(Object& yard) {
	while(yard.constructionCount != 0)
		yard.cancelConstruction(yard.constructionID[0]);
}

Orbital@ findOrbital(const OrbitalModule@ def, bool finished) {
	DataList@ objs = playerEmpire.getOrbitals();
	Object@ obj;
	Orbital@ found;
	while(receive(objs, obj)) {
		Orbital@ orb = cast<Orbital>(obj);
		if(orb !is null && orb.valid && orb.coreModule == def.id && (!finished || !orb.isDisabled))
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

bool near(double a, double b, double tolerance) {
	return abs(a - b) <= tolerance;
}

// {{{ Energy of the Solar Engine
Orbital@ engine;
double incomeBefore = 0.0;
double storedAt = 0.0;
double storedTime = 0.0;
double shownRate = 0.0;
double shownRaw = 0.0;
double lastStored = 0.0;

//The empire adds its income in larger steps than one tick of the test. Measuring from one
//step to another gives the exact rate. True in the first tick after a step.
bool energyChanged() {
	double stored = playerEmpire.EnergyStored;
	bool changed = lastStored > 0 && stored != lastStored;
	lastStored = stored;
	return changed;
}
array<double> temperatures;
array<double> amounts;
uint starIndex = 0;

//The income of the empire rises by exactly the shown amount, in systems with different stars
bool test_energy_equals_income(double elapsed) {
	if(getHome() is null)
		return elapsed > 30.0;
	const OrbitalModule@ def = getOrbitalModule(ENGINE);
	double inStep = elapsed - stepAt;
	switch(step) {
		case 0:
			//The homeworld gets its own energy in the first seconds
			gameSpeed = 5.0;
			if(elapsed < 15.0)
				return false;
			next(elapsed);
		break;
		case 1: {
			Region@ region;
			for(; starIndex < systemCount; ++starIndex) {
				Region@ check = getSystem(starIndex).object;
				bool known = check.starCount == 0;
				for(uint i = 0; i < temperatures.length; ++i) {
					if(near(temperatures[i], check.starTemperature, 1500.0))
						known = true;
				}
				if(!known) {
					@region = check;
					break;
				}
			}
			if(region is null || temperatures.length >= 5) {
				testCheck(temperatures.length >= 3, "engines at " + temperatures.length + " different stars");
				bool differs = false;
				for(uint i = 1; i < amounts.length; ++i) {
					for(uint j = 0; j < i; ++j) {
						//A system without a star temperature gives the maximum, like the hottest star
						double first = temperatures[j] > 0 ? temperatures[j] : INFINITY;
						double second = temperatures[i] > 0 ? temperatures[i] : INFINITY;
						testCheck(first > second ? amounts[j] >= amounts[i] : amounts[j] <= amounts[i], "a hotter star gives more energy");
					}
					if(!near(amounts[i], amounts[0], 0.02))
						differs = true;
				}
				testCheck(differs, "the energy depends on the star");
				return finish();
			}
			temperatures.insertLast(region.starTemperature);
			incomeBefore = playerEmpire.EnergyIncome;
			@engine = createOrbital(region.position + vec3d(region.radius * 0.7, 0, 0), def, playerEmpire, disabled=true);
			testCheck(getOrbitalEnergy(engine) == 0.0, "an engine under construction shows no energy");
			next(elapsed);
		} break;
		case 2:
			if(inStep < 2.0)
				return false;
			testCheck(near(playerEmpire.EnergyIncome, incomeBefore, 0.0001), "an engine under construction adds no income");
			incomeBefore = playerEmpire.EnergyIncome;
			engine.setDisabled(false);
			next(elapsed);
		break;
		case 3: {
			if(inStep < 3.0)
				return false;
			double shown = getOrbitalEnergy(engine);
			double added = (playerEmpire.EnergyIncome - incomeBefore) / playerEmpire.EnergyGenerationFactor;
			testLog("star " + temperatures.last + " K: shown " + shown + ", added " + added);
			testCheck(shown > 0.2 && near(shown, added, 0.0001), "shown energy " + shown + " is the added income " + added);
			testCheck(near(shown, getOrbitalEnergy(def, engine.region), 0.0001), "the menu shows the same energy before building");
			amounts.insertLast(shown);
			engine.destroy();
			next(elapsed);
		} break;
		case 4:
			if(inStep < 2.0)
				return false;
			testCheck(near(playerEmpire.EnergyIncome, incomeBefore, 0.0001), "a destroyed engine adds nothing");
			++starIndex;
			step = 1;
			stepAt = elapsed;
		break;
	}
	return false;
}

//With a large storage and an income bonus, the stored energy grows by exactly the shown rate
bool test_energy_equals_stored(double elapsed) {
	if(getHome() is null)
		return elapsed > 30.0;
	double inStep = elapsed - stepAt;
	switch(step) {
		case 0:
			if(elapsed < 5.0)
				return false;
			playerEmpire.modAttribute(EA_EnergyGenerationFactor, AC_Multiply, 1.5);
			setEnergy(playerEmpire.FreeEnergyStorage + 400.0);
			@engine = createOrbital(besideHome(), getOrbitalModule(ENGINE), playerEmpire);
			gameSpeed = 5.0;
			next(elapsed);
		break;
		case 1:
			if(inStep < 5.0) {
				lastStored = 0.0;
				return false;
			}
			if(!energyChanged())
				return false;
			storedAt = lastStored;
			storedTime = gameTime;
			shownRaw = getOrbitalEnergy(engine);
			shownRate = shownRaw * getEnergyFactor(playerEmpire);
			next(elapsed);
		break;
		case 2: {
			if(!energyChanged() || inStep < 40.0)
				return false;
			//The homeworld has no other energy income, so everything comes from the engine
			testCheck(near(playerEmpire.EnergyIncome, shownRaw * playerEmpire.EnergyGenerationFactor, 0.0001) && playerEmpire.EnergyUse == 0, "the engine is the only source of energy");
			double measured = (lastStored - storedAt) / (gameTime - storedTime);
			double shownAfter = shownRaw * getEnergyFactor(playerEmpire);
			testLog("raw " + shownRaw + ", shown " + shownRate + " to " + shownAfter + ", measured " + measured);
			testCheck(!near(shownRate, shownRaw * 1.5, 0.02), "the storage penalty changes the number");
			//The penalty grows a little while the energy is stored
			testCheck(measured <= shownRate * 1.01 && measured >= shownAfter * 0.99, "stored energy grows by " + measured
				+ ", shown " + shownRate + " to " + shownAfter);
			engine.destroy();
			playerEmpire.modAttribute(EA_EnergyGenerationFactor, AC_Multiply, 1.0 / 1.5);
			setEnergy(0);
			return finish();
		}
	}
	return false;
}
// }}}

// {{{ Second generator
Region@ otherSystem;
int moneyBefore = 0;

bool offered(const string& ident, const vec3d& position) {
	Planet@ home = getHome();
	return canBuildOrbital(home, position, true) && canOfferOrbital(home, getOrbitalModule(ident), position);
}

bool test_second_generator(double elapsed) {
	Planet@ home = getHome();
	if(home is null)
		return elapsed > 30.0;
	const OrbitalModule@ def = getOrbitalModule(ENGINE);
	double inStep = elapsed - stepAt;
	switch(step) {
		case 0:
			if(elapsed < 2.0 || !hasBudgetTime(40.0))
				return false;
			prepare();
			clearQueue(home);
			for(uint i = 0, cnt = getSystem(home.region).adjacent.length; i < cnt; ++i)
				getSystem(getSystem(home.region).adjacent[i]).object.grantVision(playerEmpire);
			testCheck(offered(ENGINE, besideHome()), "the first engine is offered");
			testFocusCamera(home, VIEW_ENGINE_OFFERED);
			next(elapsed);
		break;
		case 1:
			if(inStep < 4.0)
				return false;
			testScreenshot("build_menu_station_menu");
			next(elapsed);
		break;
		case 2:
			if(inStep < 1.0)
				return false;
			moneyBefore = playerEmpire.RemainingBudget;
			home.buildOrbital(def.id, besideHome());
			next(elapsed);
		break;
		case 3: {
			if(home.constructionCount == 0) {
				if(inStep > 5.0) {
					testFail("the first engine is not queued");
					return finish();
				}
				return false;
			}
			testCheck(moneyBefore - playerEmpire.RemainingBudget == getOrbitalPrice(home, def), "the menu shows the price that is paid");
			testCheck(def.canBuildAt(home, besideHome()), "the limit of the game does not see an engine under construction");
			testCheck(!offered(ENGINE, besideHome()), "a queued engine hides the second one");

			vec3d far;
			const SystemDesc@ sys = getSystem(home.region);
			for(uint i = 0, cnt = sys.adjacent.length; i < cnt && otherSystem is null; ++i) {
				Region@ reg = getSystem(sys.adjacent[i]).object;
				far = reg.position + vec3d(reg.radius * 0.7, 0, 0);
				if(canBuildOrbital(home, far, true))
					@otherSystem = reg;
			}
			testCheck(otherSystem !is null && offered(ENGINE, far), "an engine in another system is still offered");

			//The server refuses what the menu does not offer
			moneyBefore = playerEmpire.RemainingBudget;
			home.buildOrbital(def.id, besideHome() + vec3d(20, 0, 20));
			testFocusCamera(home, VIEW_ENGINE_HIDDEN);
			next(elapsed);
		} break;
		case 4:
			if(inStep < 4.0)
				return false;
			testCheck(home.constructionCount == 1 && countOrbitals(def) == 1, "the server refuses the second order: " + home.constructionCount);
			testCheck(playerEmpire.RemainingBudget == moneyBefore, "a refused order costs nothing");
			home.modLaborIncome(+5.0);
			gameSpeed = 5.0;
			next(elapsed);
		break;
		case 5:
			//A finished engine starts to work a moment later
			if(home.constructionCount != 0 || findOrbital(def, true) is null) {
				if(inStep > 60.0) {
					testFail("the engine is not finished");
					return finish();
				}
				return false;
			}
			testCheck(countOrbitals(def) == 1 && findOrbital(def, true) !is null, "one engine is built");
			home.modLaborIncome(-5.0);
			gameSpeed = 1.0;
			next(elapsed);
		break;
		case 6:
			if(inStep < 2.0)
				return false;
			testCheck(!offered(ENGINE, besideHome()), "a finished engine hides the second one");
			@engine = findOrbital(def, true);
			testFocusCamera(engine, VIEW_ENERGY);
			next(elapsed);
		break;
		case 7:
			if(inStep < 4.0)
				return false;
			testScreenshot("build_menu_engine_energy");
			next(elapsed);
		break;
		case 8:
			if(inStep < 1.0)
				return false;
			engine.destroy();
			next(elapsed);
		break;
		case 9:
			if(inStep < 2.0)
				return false;
			testCheck(offered(ENGINE, besideHome()), "a destroyed engine can be replaced");
			setMoney(-RICH);
			testCheck(!offered(ENGINE, besideHome()), "an engine that cannot be paid is not offered");
			testFocusCamera(home, VIEW_NO_MENU);
			next(elapsed);
		break;
		case 10:
			if(inStep < 3.0)
				return false;
			return finish();
	}
	return false;
}
// }}}

// {{{ An empire in debt that can still borrow
int nextBefore = 0;
int maintenanceBefore = 0;

bool test_menu_in_debt(double elapsed) {
	Planet@ home = getHome();
	if(home is null)
		return elapsed > 30.0;
	const OrbitalModule@ yard = getOrbitalModule("Shipyard");
	double inStep = elapsed - stepAt;
	switch(step) {
		case 0:
			//The income of a new homeworld still grows in the first seconds of the game
			if(elapsed < 10.0 || !hasBudgetTime(20.0))
				return false;
			prepare();
			//3000 without the debt of 1000 is a next budget of 2000
			takeEmpireState(3000);
			setMoney(-1000);
			testCheck(playerEmpire.EstNextBudget == 2000 && getOrbitalPrice(home, yard) == 500,
				"next budget " + playerEmpire.EstNextBudget + ", price " + getOrbitalPrice(home, yard));
			testFocusCamera(home, VIEW_IN_DEBT);
			next(elapsed);
		break;
		case 1:
			if(inStep < 4.0)
				return false;
			testScreenshot("build_menu_in_debt");
			next(elapsed);
		break;
		case 2:
			if(inStep < 1.0)
				return false;
			testFocusCamera(home, VIEW_TAB_IN_DEBT);
			next(elapsed);
		break;
		case 3:
			if(inStep < 4.0)
				return false;
			testScreenshot("build_menu_tab_in_debt");
			next(elapsed);
		break;
		case 4:
			if(inStep < 1.0)
				return false;
			nextBefore = playerEmpire.EstNextBudget;
			maintenanceBefore = playerEmpire.MaintenanceBudget;
			home.buildOrbital(yard.id, besideHome());
			next(elapsed);
		break;
		case 5:
			if(inStep < 2.0)
				return false;
			testCheck(home.constructionCount == 1 && playerEmpire.RemainingBudget == -1500,
				"the server accepts the shipyard: " + home.constructionCount + " in the queue, remaining " + playerEmpire.RemainingBudget);
			//500 borrowed at the rate 1.5 costs 750. The shipyard also has maintenance.
			nextBefore -= 750 + playerEmpire.MaintenanceBudget - maintenanceBefore;
			testCheck(playerEmpire.EstNextBudget == nextBefore,
				"the next budget pays the new debt and its interest: " + playerEmpire.EstNextBudget + ", expected " + nextBefore);
			clearQueue(home);
			return finish();
	}
	return false;
}
// }}}

// {{{ The menu offers exactly what the server accepts
class Order {
	uint state;
	bool nearStar;
	const OrbitalModule@ module;
	const Design@ design;
};

array<string> stateNames = {"rich", "no money", "no energy", "no influence", "no FTL", "no ore"};
array<Order@> orders;
uint orderIndex = 0;
uint orderPhase = 0;
double orderAt = 0.0;
bool expected = false;
int price = 0;
int cycle = 0;
uint planetsBefore = 0;
uint offeredCount = 0;
uint refusedCount = 0;
uint builtCount = 0;

//Every module and station design, in every state, beside the homeworld and close to the star
void makeOrders() {
	Planet@ home = getHome();
	array<const Design@> designs;
	{
		ReadLock lock(playerEmpire.designMutex);
		for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
			const Design@ dsg = playerEmpire.designs[i];
			if(!dsg.obsolete && dsg.newer is null && dsg.hasTag(ST_Station) && !dsg.hasTag(ST_Satellite))
				designs.insertLast(dsg);
		}
	}
	testCheck(designs.length != 0, "the player has station designs");
	for(uint s = 0; s < stateNames.length; ++s) {
		for(uint n = 0; n < uint(s == 0 ? 2 : 1); ++n) {
			for(uint i = 0, cnt = getOrbitalModuleCount(); i < cnt; ++i) {
				auto@ def = getOrbitalModule(i);
				if(def.ident == "DryDock")
					continue;
				//The other states only change what can be paid
				if((s != 0 || n != 0) && !def.canBuildBy(home))
					continue;
				Order order;
				order.state = s;
				order.nearStar = n == 1;
				@order.module = def;
				orders.insertLast(order);
			}
			for(uint i = 0; n == 0 && i < designs.length; ++i) {
				Order order;
				order.state = s;
				@order.design = designs[i];
				orders.insertLast(order);
			}
		}
	}
}

Object@ findStation(const Design@ design) {
	for(uint i = 0, cnt = playerEmpire.fleetCount; i < cnt; ++i) {
		Ship@ ship = cast<Ship>(playerEmpire.fleets[i]);
		if(ship !is null && ship.valid && ship.blueprint.design.name == design.name)
			return ship;
	}
	return null;
}

void setState(uint state) {
	setMoney(state == 1 ? -RICH : RICH);
	setEnergy(state == 2 ? 0.0 : 100000.0);
	setInfluence(state == 3 ? 0 : 100);
	setFTL(state == 4 ? 0.0 : 5000.0);
	setOre(state == 5 ? 0.0 : 100000.0);
}

void nextOrder(double elapsed) {
	orderIndex += 1;
	orderPhase = 0;
	orderAt = elapsed;
}

bool test_offer_matches_server(double elapsed) {
	Planet@ home = getHome();
	if(home is null)
		return elapsed > 30.0;
	if(step == 0) {
		if(elapsed < 2.0)
			return false;
		prepare();
		clearQueue(home);
		array<string> tags = {"DefenseSatelliteUnlock", "HydroponicsSatelliteUnlock", "RingHabitatUnlock", "SolarSatelliteUnlock",
			"ArtificialPlanetoidUnlock", "StarForgeUnlock", "VacuumTelescopeUnlock", "RingworldUnlock"};
		for(uint i = 0; i < tags.length; ++i)
			unlock(tags[i]);
		playerEmpire.modFTLCapacity(+10000.0);
		makeOrders();
		gameSpeed = 10.0;
		next(elapsed);
		return false;
	}

	if(orderIndex >= orders.length) {
		testLog(orders.length + " orders: " + offeredCount + " offered, " + refusedCount + " not offered, " + builtCount + " built to the end");
		testCheck(offeredCount >= 30 && refusedCount >= 30 && builtCount >= 8, "enough orders of each kind");
		playerEmpire.modFTLCapacity(-10000.0);
		setOre(0.0);
		return finish();
	}

	Order@ order = orders[orderIndex];
	string name = (order.module !is null ? order.module.name : order.design.name) + " (" + stateNames[order.state]
		+ (order.nearStar ? ", near the star" : "") + ")";
	Region@ region = home.region;
	vec3d pos = besideHome();
	if(order.nearStar)
		pos = region.position + (home.position - region.position).normalized(region.starRadius + 60.0);

	switch(orderPhase) {
		case 0: {
			setState(order.state);
			expected = canBuildOrbital(home, pos, true);
			if(order.module !is null) {
				expected = expected && canOfferOrbital(home, order.module, pos);
				price = getOrbitalPrice(home, order.module);
			}
			else {
				expected = expected && canOfferStation(home, order.design);
				price = getStationPrice(home, order.design);
			}
			cycle = playerEmpire.BudgetCycleId;
			moneyBefore = playerEmpire.RemainingBudget;
			planetsBefore = playerEmpire.planetCount;
			if(order.module !is null)
				home.buildOrbital(order.module.id, pos);
			else
				home.buildStation(order.design, pos);
			orderPhase = 1;
			orderAt = elapsed;
		} break;
		case 1: {
			//A refused order leaves no trace, so give the server some time
			int paid = moneyBefore - playerEmpire.RemainingBudget;
			bool queued = home.constructionCount != 0;
			if(!queued && elapsed - orderAt < (expected ? 5.0 : 0.7))
				return false;
			if(cycle != playerEmpire.BudgetCycleId) {
				//A new budget came in between: do it again
				clearQueue(home);
				orderPhase = 0;
				return false;
			}
			testCheck(queued == expected, name + (expected ? " is offered but the server refuses it" : " is not offered but the server accepts it"));
			if(expected)
				++offeredCount;
			else
				++refusedCount;
			if(queued)
				testCheck(paid == price, name + " costs " + paid + ", the menu shows " + price);
			//These turn into a planet or change the star
			bool special = order.module !is null && (order.module.ident == "Ringworld"
				|| order.module.ident == "ArtificialPlanetoid" || order.module.ident == "StarForge");
			if(!queued || order.state != 0 || special) {
				clearQueue(home);
				orderPhase = 3;
				orderAt = elapsed;
				return false;
			}
			home.modLaborIncome(+500.0);
			orderPhase = 2;
			orderAt = elapsed;
		} break;
		case 2: {
			//What the menu offers is really built. A finished orbital starts to work a little later.
			Object@ built;
			if(home.constructionCount == 0) {
				if(order.module !is null)
					@built = findOrbital(order.module, true);
				else
					@built = findStation(order.design);
			}
			if(built is null && elapsed - orderAt < 20.0)
				return false;
			home.modLaborIncome(-500.0);
			testCheck(built !is null, name + " is built to the end");
			if(built !is null) {
				++builtCount;
				built.destroy();
			}
			clearQueue(home);
			orderPhase = 3;
			orderAt = elapsed;
		} break;
		case 3:
			//Wait until the old orbital and its limits are gone
			if(elapsed - orderAt < 0.7)
				return false;
			nextOrder(elapsed);
		break;
	}
	return false;
}
// }}}

// {{{ Prices of terraforming and retrofits
Planet@ target;
Empire@ targetOwner;
const ResourceType@ cheapest;
int limitPrice = 0;

//Finds the smallest budget that is enough for this price, with everything that the empire can
//borrow. Sets this budget, or one that is 1 too small.
void setPayable(int amount, bool enough) {
	int low = -RICH, high = RICH;
	while(low < high) {
		int mid = low + (high - low) / 2;
		setMoney(mid);
		if(playerEmpire.canPay(amount))
			high = mid;
		else
			low = mid + 1;
	}
	setMoney(enough ? low : low - 1);
	testCheck(playerEmpire.canPay(amount) == enough, "budget " + playerEmpire.RemainingBudget + " for the price " + amount);
}

Object@ getFlagship() {
	for(uint i = 0, cnt = playerEmpire.fleetCount; i < cnt; ++i) {
		Ship@ ship = cast<Ship>(playerEmpire.fleets[i]);
		if(ship !is null && ship.valid && ship.region is getHome().region)
			return ship;
	}
	return null;
}

//The menu and the server draw the line at the same price
bool test_prices_match_server(double elapsed) {
	Planet@ home = getHome();
	if(home is null)
		return elapsed > 30.0;
	Region@ region = home.region;
	double inStep = elapsed - stepAt;
	switch(step) {
		case 0: {
			if(elapsed < 2.0 || !hasBudgetTime(40.0))
				return false;
			prepare();
			clearQueue(home);
			home.canTerraform = true;
			home.multConstructionCostMod(0.7);
			home.modTerraformCostMod(0.3);
			for(uint i = 0, cnt = region.planetCount; i < cnt && target is null; ++i) {
				if(region.planets[i] !is home)
					@target = region.planets[i];
			}
			testCheck(target !is null, "a second planet in the home system");
			if(target is null)
				return finish();
			@targetOwner = target.owner;
			@target.owner = playerEmpire;
			next(elapsed);
		} break;
		case 1:
			if(inStep < 2.0)
				return false;
			for(uint i = 0, cnt = getResourceCount(); i < cnt; ++i) {
				auto@ type = getResource(i);
				if(type.terraformLabor <= 0 || !type.canTerraform(home, target))
					continue;
				if(cheapest is null || type.terraformCost < cheapest.terraformCost)
					@cheapest = type;
			}
			testCheck(cheapest !is null, "a resource for terraforming");
			if(cheapest is null)
				return finish();
			limitPrice = getTerraformPrice(home, cheapest, 1.0);
			testLog("terraforming to " + cheapest.name + " costs " + limitPrice + ", the base price is " + cheapest.terraformCost);
			setPayable(limitPrice, false);
			testCheck(!canOfferTerraform(home, target, 1.0), "terraforming is not offered with 1 too little");
			home.startTerraform(target, cheapest.id);
			next(elapsed);
		break;
		case 2:
			if(inStep < 1.0)
				return false;
			testCheck(home.constructionCount == 0, "the server refuses terraforming with 1 too little");
			clearQueue(home);
			setPayable(limitPrice, true);
			testCheck(canOfferTerraform(home, target, 1.0), "terraforming is offered with the exact price");
			home.startTerraform(target, cheapest.id);
			next(elapsed);
		break;
		case 3: {
			if(inStep < 1.0)
				return false;
			testCheck(home.constructionCount == 1, "the server accepts terraforming with the exact price");
			clearQueue(home);

			//A larger version of the design of the flagship
			Object@ fleet = getFlagship();
			testCheck(fleet !is null, "a flagship in the home system");
			if(fleet is null)
				return finish();
			const Design@ old = cast<Ship>(fleet).blueprint.design.mostUpdated();
			testCheck(!canOfferRetrofit(home, fleet), "no retrofit without a newer design");
			DesignDescriptor desc;
			resizeDesign(old, int(old.size) * 2, desc);
			desc.name = old.name;
			testCheck(playerEmpire.changeDesign(old, makeDesign(desc), old.cls), "design " + old.name + " edited");
			next(elapsed);
		} break;
		case 4: {
			if(inStep < 1.0)
				return false;
			Object@ fleet = getFlagship();
			limitPrice = getRetrofitPrice(home, fleet);
			testLog("the retrofit costs " + limitPrice + ", without the cost bonus " + fleet.getRetrofitCost());
			testCheck(limitPrice > 0 && limitPrice != fleet.getRetrofitCost(), "the planet changes the price of a retrofit");
			setPayable(limitPrice, false);
			testCheck(!canOfferRetrofit(home, fleet), "a retrofit is not offered with 1 too little");
			fleet.retrofitFleetAt(home);
			next(elapsed);
		} break;
		case 5: {
			if(inStep < 1.0)
				return false;
			Object@ fleet = getFlagship();
			testCheck(home.constructionCount == 0, "the server refuses a retrofit with 1 too little");
			clearQueue(home);
			setPayable(limitPrice, true);
			testCheck(canOfferRetrofit(home, fleet), "a retrofit is offered with the exact price");
			fleet.retrofitFleetAt(home);
			next(elapsed);
		} break;
		case 6:
			if(inStep < 1.0)
				return false;
			testCheck(home.constructionCount == 1, "the server accepts a retrofit with the exact price");
			clearQueue(home);
			home.multConstructionCostMod(1.0 / 0.7);
			home.modTerraformCostMod(-0.3);
			@target.owner = targetOwner;
			return finish();
	}
	return false;
}
// }}}

// {{{ Mining base
Asteroid@ roid;

bool test_second_mining_base(double elapsed) {
	Planet@ home = getHome();
	if(home is null)
		return elapsed > 30.0;
	double inStep = elapsed - stepAt;
	switch(step) {
		case 0: {
			if(elapsed < 2.0 || !hasBudgetTime(40.0))
				return false;
			prepare();
			clearQueue(home);
			@roid = createAsteroid(besideHome() + vec3d(0, 0, 60), home.region);
			roid.addAvailable(getResource("Titanium").id, 20.0);
			roid.addAvailable(getResource("Water").id, 20.0);
			next(elapsed);
		} break;
		case 1:
			if(inStep < 2.0)
				return false;
			testCheck(!isMiningBaseQueued(playerEmpire, roid), "no mining base is queued");
			testFocusCamera(roid, VIEW_BASE_OFFERED);
			next(elapsed);
		break;
		case 2:
			if(inStep < 3.0)
				return false;
			home.buildAsteroid(roid, roid.getAvailable(0));
			next(elapsed);
		break;
		case 3:
			if(inStep < 1.0)
				return false;
			testCheck(home.constructionCount == 1, "the mining base is queued");
			testCheck(roid.canDevelop(playerEmpire), "the asteroid itself does not know about the queued base");
			testCheck(isMiningBaseQueued(playerEmpire, roid), "the queued base is found");
			testFocusCamera(roid, VIEW_BASE_HIDDEN);
			next(elapsed);
		break;
		case 4:
			if(inStep < 3.0)
				return false;
			clearQueue(home);
			testCheck(!isMiningBaseQueued(playerEmpire, roid), "a cancelled base does not count");
			roid.destroy();
			return finish();
	}
	return false;
}
// }}}
