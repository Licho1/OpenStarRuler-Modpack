// The enemy attacks two systems of an AI at the same moment. The fleets go where the planets are worth more, stay there, come back for the
// home planet, and are divided when each attack is weak.
// The test runs its own AI for the empire of the player with real fleets and planets, and sets the strength of the enemies and the values.
import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.War;
import empire_ai.weasel.Fleets;
import empire_ai.weasel.Systems;
import empire_ai.weasel.Movement;
import systems;
import object_creation;
import settings.game_settings;

final class Front {
	Battle@ battle;
	SystemDefense@ defense;
};

final class Stage {
	AI@ ai;
	War@ war;
	array<Ship@> ships;
	array<FleetAI@> fleets;
	array<Front@> fronts;
	double fleetStrength = 0;
	double readyAt = 0;

	bool begin() {
		@ai = AI();
		EmpireSettings settings;
		ai.init(playerEmpire, settings);
		ai.init(playerEmpire);
		@war = cast<War>(ai.war);
		Region@ home = playerEmpire.Homeworld.region;
		//The two nearest systems with a free planet
		while(fronts.length < 2) {
			Planet@ best;
			for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
				Region@ reg = getSystem(i).object;
				if(reg is home || reg.PlanetsMask != 0 || (fronts.length == 1 && fronts[0].battle.system.obj is reg))
					continue;
				for(uint n = 0, ncnt = reg.planetCount; n < ncnt; ++n) {
					Planet@ pl = reg.planets[n];
					if(pl !is null && !pl.owner.valid && (best is null || pl.position.distanceTo(home.position) < best.position.distanceTo(home.position)))
						@best = pl;
				}
			}
			if(best is null)
				return false;
			best.takeoverPlanet(playerEmpire, 0.0);
			Front front;
			@front.battle = Battle();
			@front.battle.system = SystemAI(getSystem(best.region));
			front.battle.system.planets.insertLast(best);
			@front.defense = war.defenses.get(best.region);
			fronts.insertLast(front);
			war.battles.insertLast(front.battle);
		}
		const Design@ support = playerEmpire.getDesign("Heavy Gunship");
		for(uint i = 0; i < 6; ++i) {
			vec3d pos = home.position + quaterniond_fromAxisAngle(vec3d_up(), i * 0.5) * vec3d_front(home.radius * 0.5);
			Ship@ ship = createShip(pos, playerEmpire.getDesign("Dreadnaught"), playerEmpire, free=true);
			ship.autoFillSupports = false;
			for(uint n = 0, cnt = uint(ship.blueprint.design.total(SV_SupportCapacity) / support.size); n < cnt; ++n)
				createShip(pos, support, playerEmpire, ship, free=true);
			ships.insertLast(ship);
		}
		return true;
	}

	//The fleets are ready when their support ships have joined
	bool ready() {
		for(uint i = 0; i < ships.length; ++i) {
			if(ships[i].getFleetStrength() < 1000000.0 || ships[i].region is null)
				return false;
		}
		for(uint i = 0; i < ships.length; ++i) {
			auto@ fleet = war.fleets.register(ships[i]);
			fleet.fleetClass = FC_Combat;
			fleet.tick(ai, war.fleets, 0.0);
			fleets.insertLast(fleet);
			fleetStrength += sqrt(fleet.strength) / ships.length;
		}
		return true;
	}

	//enemy: strength in fleets like ours
	void attack(uint front, double enemy, double value, bool home = false) {
		auto@ f = fronts[front];
		f.battle.enemyStrength = sqr(enemy * fleetStrength);
		f.battle.curPriority = MiP_Critical;
		f.defense.owned = f.defense.value = value;
		f.defense.home = home;
		f.defense.ownedTime = gameTime + 100000.0;
	}

	//One decision of one battle, like in Battle.tick()
	void decide(uint front) {
		auto@ battle = fronts[front].battle;
		for(int i = int(battle.fleets.length) - 1; i >= 0; --i) {
			if(battle.fleets[i].canceled || battle.fleets[i].fleet.mission !is battle.fleets[i])
				battle.fleets.removeAt(i);
			else
				battle.fleets[i].priority = battle.curPriority;
		}
		if(battle.fleets.length == 0)
			battle.gather.active = false;
		if(!battle.weigh(ai, war)) {
			battle.fleets.length = 0;
			battle.gather.active = false;
		}
		//Fleets that gather outside do not fight yet
		battle.curPriority = battle.fleets.length == 0 ? MiP_Critical : MiP_High;
	}

	uint at(uint front) {
		uint count = 0;
		for(uint i = 0; i < fleets.length; ++i) {
			auto@ miss = cast<BattleMission>(fleets[i].mission);
			if(miss !is null && !miss.canceled && miss.battleIn is fronts[front].battle.system.obj)
				count += 1;
		}
		return count;
	}

	//Both battles decide in turn. Returns how often a fleet got another battle
	uint rounds(uint count, uint first) {
		uint changes = 0;
		for(uint i = 0; i < count; ++i) {
			uint before = at(0), other = at(1);
			decide((first + i) % 2);
			if(before + other == at(0) + at(1))
				changes += before > at(0) ? before - at(0) : at(0) - before;
		}
		return changes;
	}

	void end() {
		for(uint i = 0; i < fleets.length; ++i) {
			if(fleets[i].mission !is null)
				fleets[i].mission.canceled = true;
			@fleets[i].mission = null;
			fleets[i].obj.clearOrders();
		}
		for(uint i = 0; i < fronts.length; ++i) {
			fronts[i].battle.fleets.length = 0;
			fronts[i].battle.gather.active = false;
		}
	}

	//Seconds that the first fleet needs to a system
	double flight(uint front) {
		return ai.movement is null ? 0.0 : cast<Movement>(ai.movement).eta(fleets[0].obj, fronts[front].battle.system.obj);
	}

	string where() { return at(0) + " fleets at the first planet, " + at(1) + " at the second"; }
};

Stage st;
bool test_two_attacks(double elapsed) {
	if(testFilter.findFirst("ai_share_fleets") < 0 && testFilter != "")
		return true;
	if(playerEmpire.planetCount == 0 || playerEmpire.Homeworld is null || elapsed < 5.0)
		return elapsed > 30.0;
	if(st.ai is null) {
		if(!st.begin()) {
			testFail("no two free systems");
			return true;
		}
		st.readyAt = elapsed + 3.0;
		return false;
	}
	if(elapsed < st.readyAt || !st.ready()) {
		if(elapsed < 60.0)
			return false;
		testFail("the fleets do not get ready");
		return true;
	}

	//The cheap planet is attacked first. The valuable one takes its fleets once
	st.attack(0, 4.0, 1250.0);
	st.decide(0);
	uint sent = st.at(0);
	testCheck(sent >= 5, "the fleets help the cheap planet when nothing else is attacked: " + st.where());
	st.attack(1, 4.0, 5850.0);
	uint changes = st.rounds(20, 1);
	testCheck(st.at(1) >= 5, "they go to the valuable planet: " + st.where());
	testCheck(changes <= 6, "and stay there: " + changes + " changes");
	st.end();

	//The valuable planet is attacked first. The cheap one gets nothing
	st.attack(1, 4.0, 5850.0);
	st.decide(1);
	st.attack(0, 4.0, 1250.0);
	changes = st.rounds(20, 0);
	testCheck(changes == 0 && st.at(1) >= 5, "a cheap planet does not call the fleets away: " + st.where() + ", " + changes + " changes");

	//The same for two planets of the same value. When the first one is much nearer, the fleets may go there once and stay
	st.attack(0, 4.0, 5850.0);
	double near = st.flight(0), far = st.flight(1);
	changes = st.rounds(20, 0);
	testCheck(far < near * 1.2 ? changes == 0 : (changes == 0 || (changes <= 6 && st.at(0) >= 5)),
		"nor does an equal one: " + st.where() + ", " + changes + " changes, flight " + int(near) + " s and " + int(far) + " s");

	//The home planet comes first
	st.attack(0, 4.0, 5850.0, true);
	changes = st.rounds(20, 0);
	testCheck(st.at(0) >= 5 && changes <= 6, "the home planet gets the fleets: " + st.where() + ", " + changes + " changes");
	st.end();

	//Two weak attacks
	st.attack(0, 1.3, 5850.0);
	st.attack(1, 1.3, 5850.0);
	changes = st.rounds(20, 0);
	testCheck(st.at(0) >= 2 && st.at(1) >= 2, "the fleets are divided between two weak attacks: " + st.where() + ", " + changes + " changes");
	st.end();
	return true;
}
