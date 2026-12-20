// Defense must spread the investment evenly between the support designs of each
// planet or fleet, also when the empire has built one design very often before.
import object_creation;
import resources;
import cargo;
import ship_groups;

//A scenario: a leader, and what gives it defense ships.
class BalanceCheck {
	string label;
	Object@ leader;
	uint before = 0;
	uint wanted = 0;
};

uint phase = 0;
double waitUntil = 0;
double deadline = 0;
Planet@ capital;
Ship@ fleet;
const Design@ heavy;
BalanceCheck current;

bool isUsed(const Design@ dsg) {
	return !dsg.obsolete && dsg.newest() is dsg && dsg.hasTag(ST_Support)
		&& !dsg.hasTag(ST_HasMaintenanceCost) && !hasDesignCosts(dsg);
}

void start(const string& label, Object@ leader, uint wanted) {
	current.label = label;
	@current.leader = leader;
	current.before = leader.supportCount;
	current.wanted = wanted;
}

//True when the ships have arrived or the time is over.
bool arrived(double elapsed) {
	return current.leader.supportCount >= current.before + current.wanted || elapsed > deadline;
}

void check() {
	array<GroupData> groups;
	groups.syncFrom(current.leader.getSupportGroups());
	int lowest = -1, highest = 0, maxCost = 0;
	string text;
	for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
		const Design@ dsg = playerEmpire.designs[i];
		if(!isUsed(dsg))
			continue;
		uint amount = 0;
		for(uint n = 0; n < groups.length; ++n) {
			if(groups[n].dsg is dsg)
				amount += groups[n].amount;
		}
		int cost = getBuildCost(dsg);
		int invested = cost * int(amount);
		text += ", " + dsg.name + " " + amount + " (money " + invested + ")";
		maxCost = max(maxCost, cost);
		highest = max(highest, invested);
		if(lowest < 0 || invested < lowest)
			lowest = invested;
	}
	uint got = current.leader.supportCount - current.before;
	testLog(current.label + ": got " + got + text);
	testCheck(got >= current.wanted, current.label + ": defense ships arrived: " + got + " of " + current.wanted);
	testCheck(highest - lowest <= maxCost, current.label + ": investment differs by at most one ship: "
		+ lowest + " to " + highest);
}

bool test_defense_even_investment(double elapsed) {
	if(elapsed < waitUntil)
		return false;

	if(phase == 0) {
		//The fleet list of the empire is complete after a few seconds.
		phase = 1;
		waitUntil = elapsed + 3.0;
		return false;
	}

	if(phase == 1) {
		@capital = playerEmpire.Homeworld;
		const Design@ flagship;
		for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
			const Design@ dsg = playerEmpire.designs[i];
			if(isUsed(dsg) && dsg.name == "Heavy Gunship")
				@heavy = dsg;
			else if(!dsg.obsolete && dsg.newest() is dsg && dsg.hasTag(ST_Weapon)
					&& !dsg.hasTag(ST_Support) && !dsg.hasTag(ST_Satellite) && !dsg.hasTag(ST_Station))
				@flagship = dsg;
		}
		testCheck(capital !is null && heavy !is null && flagship !is null, "player has a capital and the designs");
		if(capital is null || heavy is null || flagship is null)
			return true;

		for(uint i = 0; i < 200; ++i)
			heavy.incBuilt();
		//Other fleets must not take the ships of the planet.
		capital.allowFillFrom = false;
		capital.autoBuySupports = false;
		capital.modSupplyCapacity(+5000);
		playerEmpire.modDefenseStorage(-playerEmpire.globalDefenseStorage);

		@fleet = createShip(capital.position + vec3d(capital.radius + 30.0, 0, 0), flagship, playerEmpire, free=true);
		phase = 2;
		waitUntil = elapsed + 2.0;
		return false;
	}

	if(phase == 2) {
		//One large gift in one tick.
		testCheck(capital.supportCount == 0, "the capital starts without supports: " + capital.supportCount);
		start("empire defense, capital", capital, 60);
		playerEmpire.generateDefense(40.0);
		phase = 3;
		deadline = elapsed + 10.0;
		return false;
	}

	if(phase == 3) {
		if(!arrived(elapsed))
			return false;
		check();
		//The stored defense is deployed to a planet.
		start("deployed storage", capital, 60);
		capital.spawnDefenseShips(40.0);
		phase = 4;
		deadline = elapsed + 10.0;
		return false;
	}

	if(phase == 4) {
		if(!arrived(elapsed))
			return false;
		check();
		//The planet builds with its own defense.
		start("planet defense", capital, 40);
		capital.modResource(TR_Defense, +100.0);
		phase = 5;
		deadline = elapsed + 100.0;
		return false;
	}

	if(phase == 5) {
		if(!arrived(elapsed))
			return false;
		capital.modResource(TR_Defense, -100.0);
		check();

		//A defended fleet that already has Heavy Gunships.
		fleet.autoFillSupports = false;
		fleet.autoBuySupports = false;
		fleet.modSupplyCapacity(+2000);
		for(uint i = 0; i < 4; ++i)
			createShip(fleet, heavy, playerEmpire, fleet, false, true);
		playerEmpire.setDefending(fleet, true);
		phase = 6;
		waitUntil = elapsed + 2.0;
		return false;
	}

	if(phase == 6) {
		testCheck(fleet.supportCount == 4, "the fleet has 4 Heavy Gunships: " + fleet.supportCount);
		start("empire defense, fleet", fleet, 80);
		playerEmpire.generateDefense(50.0);
		phase = 7;
		deadline = elapsed + 10.0;
		return false;
	}

	if(!arrived(elapsed))
		return false;
	check();
	playerEmpire.setDefending(fleet, false);
	capital.allowFillFrom = true;
	return true;
}
