// The AI builds a few outposts and Defense Platforms at valuable planets before an enemy comes: at the right planets, near enough to shoot at
// everybody who takes the planet, not more than allowed, and not again soon after it lost one. An order that waits and the pause are saved.
// The test runs its own AI for the empire of the player with the real budget, factory and defence code, and saves it with the game.
// @run save
// @run loaded -LoadSave ai_planned_defences
import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.Construction;
import empire_ai.weasel.Budget;
import empire_ai.weasel.War;
import empire_ai.weasel.Systems;
import empire_ai.weasel.Fleets;
import empire_ai.weasel.DefenceBuilder;
import empire_state;
import object_creation;
import orbitals;
import saving;
import resources;
import systems;
import settings.game_settings;


final class DefenceStage {
	AI@ ai;
	War@ war;
	Construction@ construction;
	Planet@ home;
	//Valuable planets next to an enemy, a planet without value there, and the planet of the enemy
	array<Planet@> rich;
	Planet@ cheap;
	Planet@ foreign;
	Empire@ enemy;
	array<Ship@> ships;
	//Where and what the AI ordered
	array<Planet@> ordered;
	array<bool> platform;
	//The defence that was found last, and the first one that was built
	Object@ defence;
	Object@ first;
	AllocateConstruction@ last;
	int phase = 0;
	double phaseAt = 0, nextOrder = 0;
	int savedOrder = -1;
	bool failed = false;

	void next(double elapsed, const string& what) {
		testLog("t=" + int(gameTime) + " " + what);
		phase += 1;
		phaseAt = elapsed;
	}

	bool late(double elapsed, double limit, const string& what) {
		if(elapsed - phaseAt < limit)
			return false;
		testFail(what + ", " + text());
		failed = true;
		return true;
	}

	string text() {
		auto@ budget = cast<Budget>(ai.budget);
		string l = "orders " + ordered.length + ", waiting " + (war.builder.current !is null) + ", progress " + budget.Progress + ", money "
			+ budget.spendable(BT_Infrastructure) + ", next budget " + playerEmpire.EstNextBudget + ", fleet upkeep " + int(war.builder.fleetUpkeep())
			+ ", busy " + war.builder.othersWait + ", next order in " + int(war.builder.nextOrder - gameTime) + ", systems " + cast<Systems>(ai.systems).owned.length;
		for(uint i = 0; i < rich.length; ++i)
			l += ", " + rich[i].name + " level " + rich[i].level + " value " + int(war.planetValue.value(ai, rich[i])) + " defences " + defencesAt(rich[i]);
		auto@ near = cast<Systems>(ai.systems).getAI(foreign.region);
		l += ", enemy seen " + (near !is null && near.seenPresent & enemy.mask != 0);
		return l + ", home value " + int(war.planetValue.value(ai, home)) + " defences " + defencesAt(home);
	}

	//On some maps both valuable planets are next to the enemy
	bool isRichNextToEnemy(Planet@ pl) {
		return rich.find(pl) >= 0 && getSystem(pl.region).adjacent.find(foreign.region.SystemId) >= 0;
	}

	void connect() {
		@war = cast<War>(ai.war);
		@construction = cast<Construction>(ai.construction);
	}

	//An empty system with a free planet next to this one
	Planet@ freeNear(Region@ from, array<Region@>& used) {
		auto@ desc = getSystem(from);
		for(uint i = 0, cnt = desc.adjacent.length; i < cnt; ++i) {
			Region@ reg = getSystem(desc.adjacent[i]).object;
			if(reg.PlanetsMask != 0 || used.find(reg) >= 0)
				continue;
			for(uint n = 0, ncnt = reg.planetCount; n < ncnt; ++n) {
				Planet@ pl = reg.planets[n];
				if(pl is null || pl.owner.valid)
					continue;
				used.insertLast(reg);
				//Remnants would shoot at the planet and at its defence
				array<Object@>@ guards = findInBox(reg.position - vec3d(reg.radius), reg.position + vec3d(reg.radius), ~0);
				for(uint g = 0, gcnt = guards.length; g < gcnt; ++g) {
					if(guards[g].valid && (guards[g].isShip || guards[g].isOrbital) && !guards[g].owner.major)
						guards[g].destroy();
				}
				return pl;
			}
		}
		return null;
	}

	bool begin() {
		@home = playerEmpire.Homeworld;
		for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
			Empire@ emp = getEmpire(i);
			if(emp.major && emp !is playerEmpire)
				@enemy = emp;
		}
		array<Region@> used;
		array<Region@> ours;
		ours.insertLast(home.region);
		//The enemy is next to our first planet. The other planets are as near to him as the map allows
		for(uint i = 0; i < 4; ++i) {
			Planet@ pl;
			for(uint n = 0; n < ours.length && pl is null; ++n)
				@pl = freeNear(ours[ours.length - 1 - n], used);
			if(pl is null)
				return false;
			if(i == 1) {
				@foreign = pl;
				continue;
			}
			ours.insertLast(pl.region);
			if(i < 3)
				rich.insertLast(pl);
			else
				@cheap = pl;
		}
		foreign.takeoverPlanet(enemy, 0.0);
		//We see the system, so the AI may know who lives there
		foreign.region.grantVision(playerEmpire);
		playerEmpire.setHostile(enemy, true);
		enemy.setHostile(playerEmpire, true);
		for(uint i = 0; i < rich.length; ++i) {
			rich[i].takeoverPlanet(playerEmpire, 0.0);
			rich[i].setNeedsPopulationForLevel(false);
		}
		cheap.takeoverPlanet(playerEmpire, 0.0);

		//Fleets that pay for two defences and not for three
		const Design@ dsg = playerEmpire.getDesign("Dreadnaught");
		double upkeep = 0;
		while(upkeep < 1800.0) {
			Ship@ ship = createShip(home.position + vec3d(home.radius + 60.0 + 30.0 * ships.length, 0, 0), dsg, playerEmpire, free=false);
			ship.autoFillSupports = false;
			ships.insertLast(ship);
			upkeep += max(dsg.total(HV_MaintainCost), 20.0);
		}
		home.canBuildOrbitals = true;
		home.modLaborIncome(+20.0);

		@ai = AI();
		EmpireSettings settings;
		ai.init(playerEmpire, settings);
		ai.init(playerEmpire);
		for(uint i = 0; i < ai.components.length; ++i)
			ai.components[i].start();
		connect();
		rules();
		return true;
	}

	//Everything that level 2 needs, after the planets have their new owner
	bool feed() {
		if(fed)
			return true;
		for(uint i = 0; i < rich.length; ++i) {
			if(rich[i].owner !is playerEmpire)
				return false;
		}
		for(uint i = 0; i < rich.length; ++i) {
			rich[i].modDummyResource(getResource("Water").id, +1);
			rich[i].modDummyResource(getResource("Grain").id, +2);
			rich[i].modDummyResource(getResource("Titanium").id, +1);
		}
		fed = true;
		return true;
	}
	bool fed = false;

	void rules() {
		auto@ r = ai.behavior.combat;
		r.setDifficulty(2);
		r.defencePause = 30.0;
		r.defenceLossPause = 100.0;
	}

	//Only the parts that know our things and build. The rest of the AI would order other things in between.
	void runAI(double time) {
		auto@ budget = cast<Budget>(ai.budget);
		int cycle = playerEmpire.BudgetCycleId;
		if(cycle != ai.cycleId) {
			budget.turn();
			budget.checkedMilitarySpending = true;
			ai.cycleId = cycle;
		}
		ai.planets.tick(time); ai.planets.focusTick(time);
		ai.systems.tick(time); ai.systems.focusTick(time);
		ai.orbitals.tick(time); ai.orbitals.focusTick(time);
		ai.fleets.tick(time); ai.fleets.focusTick(time);
		budget.tick(time);
		construction.tick(time);
		construction.focusTick(time);
		if(phase < 6)
			war.buildDefences();
		auto@ now = war.builder.current;
		if(now !is null && now !is last) {
			auto@ place = defencePlaceOf(now);
			ordered.insertLast(place.planet);
			platform.insertLast(cast<BuildDefencePlatform>(now) !is null);
			testLog("t=" + int(gameTime) + " ordered " + now.toString() + " at " + place.planet.name + ", " + text());
		}
		if(now !is null)
			@last = now;
	}

	uint defencesAt(Planet@ pl) {
		uint count = 0;

		array<Object@>@ objs = findInBox(pl.position - vec3d(pl.OrbitSize), pl.position + vec3d(pl.OrbitSize), playerEmpire.mask);
		for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
			Object@ obj = objs[i];
			if(!obj.valid || obj.owner !is playerEmpire || obj.position.distanceTo(pl.position) > pl.OrbitSize)
				continue;
			Ship@ ship = cast<Ship>(obj);
			Orbital@ orb = cast<Orbital>(obj);
			if((ship !is null && ship.isStation) || (orb !is null && !orb.isDisabled && orb.coreModule == ai.defs.TradeOutpost.id)) {
				count += 1;
				@defence = obj;
			}
		}
		return count;
	}

	void end() {
		gameSpeed = 1.0;
		for(uint i = 0; i < ships.length; ++i)
			ships[i].destroy();
		restoreEmpireState();
	}
};

//The engine saves and loads the script modules with the game
DefenceStage@ stage;
void save(SaveFile& file) {
	bool has = stage !is null && stage.ai !is null;
	file << has;
	if(!has)
		return;
	file << stage.home << stage.cheap << stage.foreign << stage.rich[0] << stage.rich[1];
	file << stage.last.id << stage.ordered[stage.ordered.length - 1];
	double wait = stage.war.builder.nextOrder;
	file << wait;
	file << stage.ai;
}

void load(SaveFile& file) {
	bool has = false;
	file >> has;
	if(!has)
		return;
	@stage = DefenceStage();
	Planet@ a; Planet@ b; Planet@ place;
	int id = 0;
	file >> stage.home >> stage.cheap >> stage.foreign >> a >> b;
	stage.rich.insertLast(a);
	stage.rich.insertLast(b);
	file >> id >> place;
	stage.savedOrder = id;
	stage.ordered.insertLast(place);
	file >> stage.nextOrder;
	@stage.ai = AI();
	file >> stage.ai;
}

bool isMine() {
	return testFilter.findFirst("ai_planned_defences") >= 0;
}

bool test_save(double elapsed) {
	if(!isMine() || isLoadedSave)
		return true;
	if(playerEmpire.planetCount == 0 || elapsed < 5.0)
		return elapsed > 30.0;
	if(stage is null) {
		@stage = DefenceStage();
		if(!stage.begin()) {
			testFail("no free planets near the home planet");
			return true;
		}
		gameSpeed = 10.0;
		stage.phaseAt = elapsed;
		return false;
	}
	auto@ s = stage;
	bool done = tick(s, elapsed);
	if(done)
		s.end();
	return done;
}

bool tick(DefenceStage@ s, double elapsed) {
	double inPhase = elapsed - s.phaseAt;
	if(s.phase > 0 && s.phase < 7)
		s.runAI(0.25);
	switch(s.phase) {
		case 0:
			if(!s.feed() || s.rich[0].level < 2 || s.rich[1].level < 2)
				return s.late(elapsed, 30.0, "the planets do not reach their level");
			if(inPhase < 3.0)
				return false;
			takeEmpireState(2000);
			s.next(elapsed, "begin, " + s.text());
		break;
		case 1:
			if(s.ordered.length == 0)
				return s.late(elapsed, 400.0, "nothing is ordered");
			testCheck(s.isRichNextToEnemy(s.ordered[0]), "the first defence is for the valuable planet next to the enemy, not for " + s.ordered[0].name);
			s.next(elapsed, "first order");
		break;
		case 2:
			if(s.defencesAt(s.ordered[0]) == 0)
				return s.late(elapsed, 300.0, "the first defence is not built");
			@s.first = s.defence;
			s.next(elapsed, "first defence, distance " + int(s.first.position.distanceTo(s.ordered[0].position)) + " of " + int(s.ordered[0].OrbitSize));
		break;
		case 3:
			if(s.ordered.length < 2 || s.defencesAt(s.ordered[1]) == 0)
				return s.late(elapsed, 600.0, "the second defence is not built");
			testCheck(s.ordered[1] !is s.ordered[0] && (s.rich.find(s.ordered[1]) >= 0 || s.ordered[1] is s.home), "the second defence is at another valuable planet");
			testCheck(s.platform[0] != s.platform[1], "the two defences are not of the same kind");
			s.next(elapsed, "second defence, " + s.text());
		break;
		case 4:
			//Longer than a budget cycle, with money for more
			playerEmpire.modRemainingBudget(RICH_BUDGET - playerEmpire.RemainingBudget);
			if(inPhase < 200.0)
				return false;
			testCheck(s.ordered.length == 2, "no third defence: " + s.ordered.length);
			testCheck(s.first.valid && s.defencesAt(s.ordered[0]) == 1 && s.defencesAt(s.ordered[1]) == 1, "the defences are still in the orbits of their planets, " + s.text());
			testCheck(s.defencesAt(s.cheap) == 0, "nothing at the planet without value");
			s.first.destroy();
			s.next(elapsed, "one is lost, " + s.text());
		break;
		case 5:
			playerEmpire.modRemainingBudget(RICH_BUDGET - playerEmpire.RemainingBudget);
			if(s.ordered.length < 3)
				return s.late(elapsed, 600.0, "the lost defence is not replaced");
			testCheck(inPhase > 95.0, "a pause after the loss: " + int(inPhase) + " s");
			testCheck(!s.last.started, "the new order waits");
			gameSpeed = 1.0;
			testFocusCamera(s.home);
			s.next(elapsed, "saving, " + s.text());
			s.phase = 7;
		break;
		case 7:
			return inPhase > 5.0;
	}
	return false;
}

bool test_loaded(double elapsed) {
	if(testFilter.findFirst("ai_planned_defences.loaded") >= 0 && !isLoadedSave) {
		testFail("the save of the first game is missing");
		return true;
	}
	if(!isMine() || !isLoadedSave)
		return true;
	if(stage is null) {
		testFail("the AI is not in the save");
		return true;
	}
	if(elapsed < 3.0)
		return false;
	auto@ s = stage;
	double inPhase = elapsed - s.phaseAt;
	switch(s.phase) {
		case 0: {
			for(uint i = 0; i < s.ai.components.length; ++i)
				s.ai.components[i].loadFinalize(s.ai);
			s.connect();
			@s.enemy = s.foreign.owner;
			s.rules();
			auto@ order = s.war.builder.current;
			if(order is null) {
				testFail("loaded: the order is lost");
				return true;
			}
			auto@ place = defencePlaceOf(order);
			testCheck(order.id == s.savedOrder && !order.started, "loaded: the same order waits");
			testCheck(place.planet is s.ordered[0], "loaded: the order is for the same planet");
			testCheck(place.offset.length > 0 && place.offset.length < place.planet.OrbitSize, "loaded: the place is in the orbit");
			testCheck(abs(s.war.builder.nextOrder - s.nextOrder) < 0.01, "loaded: the pause goes on");
			testCheck(s.war.builder.defended.length == 1, "loaded: the AI knows where its other defence stands: " + s.war.builder.defended.length);
			@s.last = order;
			gameSpeed = 10.0;
			takeEmpireState(2000);
			s.next(elapsed, "loaded, " + s.text());
		} break;
		case 1:
			s.runAI(0.25);
			if(s.defencesAt(s.ordered[0]) == 0) {
				if(!s.late(elapsed, 500.0, "loaded: the defence is not built"))
					return false;
			}
			testCheck(s.ordered.length == 1, "loaded: nothing else is ordered: " + s.ordered.length);
			testLog("t=" + int(gameTime) + " built, " + s.text());
			s.end();
			return true;
	}
	return false;
}
