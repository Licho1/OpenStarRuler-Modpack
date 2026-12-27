// The fleets of an AI gathered outside a system where the enemy takes a planet. They fly to the orbit of the planet without a stop, because
// only a fleet in orbit stops the capture, and they are there when the AI expects it.
// The test runs its own AI for the empire of the player with real fleets, a real siege and the real battle code.
import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.War;
import empire_ai.weasel.Fleets;
import empire_ai.weasel.Systems;
import empire_ai.weasel.Movement;
import systems;
import object_creation;
import settings.game_settings;

final class ReliefStage {
	AI@ ai;
	War@ war;
	Battle@ battle;
	Planet@ planet;
	Empire@ enemy;
	array<Ship@> ships;
	array<Ship@> hostile;
	// Lowest speed of every fleet between the edge of the system and the planet
	array<double> slowest;
	double readyAt = 0, go = -1, expected = 0;
	int phase = 0;

	Ship@ fleet(Empire@ emp, const vec3d& pos, bool full) {
		const Design@ support = emp.getDesign("Heavy Gunship");
		Ship@ ship = createShip(pos, emp.getDesign("Dreadnaught"), emp, free=true);
		ship.autoFillSupports = false;
		for(uint n = 0, cnt = full ? uint(ship.blueprint.design.total(SV_SupportCapacity) / support.size) : 0; n < cnt; ++n)
			createShip(pos, support, emp, ship, free=true);
		return ship;
	}

	bool begin() {
		for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
			Empire@ emp = getEmpire(i);
			if(emp.major && emp !is playerEmpire)
				@enemy = emp;
		}
		Region@ home = playerEmpire.Homeworld.region;
		for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
			Region@ reg = getSystem(i).object;
			if(reg is home || reg.PlanetsMask != 0)
				continue;
			for(uint n = 0, ncnt = reg.planetCount; n < ncnt; ++n) {
				Planet@ pl = reg.planets[n];
				if(pl !is null && !pl.owner.valid && (planet is null || pl.position.distanceTo(home.position) < planet.position.distanceTo(home.position)))
					@planet = pl;
			}
		}
		if(enemy is null || planet is null)
			return false;
		Region@ reg = planet.region;
		// Remnants would join the fight
		array<Object@>@ guards = findInBox(reg.position - vec3d(reg.radius), reg.position + vec3d(reg.radius), ~0);
		for(uint i = 0, cnt = guards.length; i < cnt; ++i) {
			if(guards[i].valid && guards[i].isShip && !guards[i].owner.major)
				guards[i].destroy();
		}
		playerEmpire.setHostile(enemy, true);
		enemy.setHostile(playerEmpire, true);
		planet.takeoverPlanet(playerEmpire, 0.0);
		// It does not fall during the test
		playerEmpire.GlobalLoyalty += 200;

		@ai = AI();
		EmpireSettings settings;
		ai.init(playerEmpire, settings);
		ai.init(playerEmpire);
		@war = cast<War>(ai.war);
		@battle = Battle();
		@battle.system = SystemAI(getSystem(reg));
		battle.system.planets.insertLast(planet);
		battle.gather.place(ai, reg, home.position, 0.0);
		for(uint i = 0; i < 4; ++i) {
			ships.insertLast(fleet(playerEmpire, battle.gather.waitPosition(ai, i), true));
			// Fleets turn before they fly off, up to 15 seconds. Real fleets come to the gathering from outside, so they mostly look at the system already
			ships[i].rotation = quaterniond_fromVecToVec(vec3d_front(), planet.position - ships[i].position);
			slowest.insertLast(INFINITY);
		}
		hostile.insertLast(fleet(enemy, planet.position + vec3d(planet.OrbitSize * 0.8, 0, 0), false));
		return true;
	}

	// The AI of the enemy also gives orders to its new fleet and would call it away, so it is held in the orbit of the planet
	void siege() {
		Ship@ ship = hostile[0];
		if(!ship.valid)
			return;
		if(ship.orderCount == 0 || ship.orderType[0] != OT_Capture) {
			ship.clearOrders();
			ship.addCaptureOrder(planet);
		}
		if(ship.position.distanceTo(planet.position) > planet.OrbitSize * 0.95) {
			ship.position = planet.position + vec3d(planet.OrbitSize * 0.8, 0, 0);
			ship.velocity = planet.velocity;
		}
	}

	bool ready() {
		for(uint i = 0; i < ships.length; ++i) {
			if(ships[i].getFleetStrength() < 1000000.0)
				return false;
		}
		return planet.enemiesInOrbit;
	}

	void gathered() {
		battle.gather.active = true;
		battle.gather.deadline = gameTime + 200.0;
		war.battles.insertLast(battle);
		for(uint i = 0; i < ships.length; ++i) {
			auto@ flAI = war.fleets.register(ships[i]);
			flAI.fleetClass = FC_Combat;
			flAI.tick(ai, war.fleets, 0.0);
			auto@ miss = battle.join(ai, war, flAI);
			miss.gathered = true;
			@miss.move = null;
			ships[i].clearOrders();
		}
	}

	// Returns the index of a fleet that is in orbit, or -1
	int watch(double time) {
		cast<Movement>(ai.movement).tick(time);
		battle.tick(ai, war, time);
		if(go < 0 && !battle.gather.active) {
			go = gameTime;
			expected = battle.approachTime(ai, war);
		}
		for(uint i = 0; i < ships.length; ++i) {
			double dist = ships[i].position.distanceTo(planet.position);
			if(dist < planet.OrbitSize)
				return i;
			if(go >= 0 && ships[i].region is planet.region && dist > planet.OrbitSize * 2.0)
				slowest[i] = min(slowest[i], ships[i].velocity.length);
		}
		return -1;
	}
};

ReliefStage relief;
bool test_flies_to_the_planet(double elapsed) {
	if(testFilter.findFirst("ai_straight_relief") < 0 && testFilter != "")
		return true;
	if(playerEmpire.planetCount == 0 || playerEmpire.Homeworld is null || elapsed < 5.0)
		return elapsed > 30.0;
	if(relief.phase == 0) {
		if(!relief.begin()) {
			testFail("no free system or no enemy");
			return true;
		}
		relief.phase = 1;
		return false;
	}
	if(relief.phase == 1) {
		relief.siege();
		if(relief.ready()) {
			relief.gathered();
			relief.phase = 2;
			gameSpeed = 5.0;
			relief.readyAt = gameTime;
		}
		else if(elapsed > 60.0) {
			Ship@ ship = relief.hostile[0];
			testFail("the fleets do not get ready, enemies in orbit: " + relief.planet.enemiesInOrbit + ", enemy fleet alive: " + ship.valid
				+ ", distance " + int(ship.position.distanceTo(relief.planet.position)) + " of " + int(relief.planet.OrbitSize) + ", orders " + ship.orderCount);
			return true;
		}
		return false;
	}
	int first = relief.watch(0.1);
	relief.siege();
	if(first < 0 && gameTime < relief.readyAt + 250.0)
		return false;
	gameSpeed = 1.0;
	testCheck(relief.go >= 0, "the group leaves the gathering");
	if(first < 0) {
		testFail("no fleet comes to the planet");
		return true;
	}
	double took = gameTime - relief.go;
	testLog("in orbit after " + int(took) + " s, expected " + int(relief.expected) + " s, slowest speed " + int(relief.slowest[first]));
	testCheck(relief.slowest[first] > 15.0, "the fleet does not stop on the way, slowest speed " + relief.slowest[first]);
	testCheck(took < relief.expected * 1.25 && took > relief.expected * 0.6, "it needs the time that the AI expects: " + int(took) + " s, expected " + int(relief.expected) + " s");
	return true;
}
