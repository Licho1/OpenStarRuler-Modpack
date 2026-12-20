// Support ship auto-buy must spread the money evenly between the support designs
// of the fleet, also when one design was built very often before, and when the
// player retires a design or starts to use another one.
import object_creation;
import resources;
import cargo;
import ship_groups;

const double EXTRA_LABOR = 20.0;

Planet@ home;
Ship@ leader;
const Design@ added;
const Design@ retired;
uint retiredCount = 0;
uint phase = 0;
double waitUntil = 0;

bool isSupport(const Design@ dsg) {
	return dsg.newest() is dsg && dsg.hasTag(ST_Support) && !hasDesignCosts(dsg);
}

const Design@ findSupport(const string& name) {
	for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
		const Design@ dsg = playerEmpire.designs[i];
		if(isSupport(dsg) && dsg.name == name)
			return dsg;
	}
	return null;
}

//Ships of the design that the fleet has or has ordered.
uint countShips(const Design@ dsg) {
	array<GroupData> groups;
	groups.syncFrom(leader.getSupportGroups());
	uint total = 0;
	for(uint i = 0, cnt = groups.length; i < cnt; ++i) {
		if(groups[i].dsg is dsg)
			total += groups[i].amount + groups[i].ordered;
	}
	return total;
}

//Difference between the highest and the lowest investment of the designs in use,
//minus the cost of the most expensive ship. Zero or less: the investment is even.
int getExcess(const string& label = "") {
	int lowest = -1, highest = 0, maxCost = 0;
	for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
		const Design@ dsg = playerEmpire.designs[i];
		if(!isSupport(dsg) || dsg.obsolete)
			continue;
		int cost = getBuildCost(dsg);
		uint amount = countShips(dsg);
		int invested = cost * int(amount);
		if(label.length != 0)
			testLog(label + ": " + dsg.name + " " + amount + " ships, cost " + cost + ", invested " + invested);
		maxCost = max(maxCost, cost);
		highest = max(highest, invested);
		if(lowest < 0 || invested < lowest)
			lowest = invested;
	}
	return highest - max(lowest, 0) - maxCost;
}

void finish() {
	if(leader !is null && leader.valid)
		leader.autoBuySupports = false;
	if(added !is null)
		added.setObsolete(false);
	if(retired !is null)
		retired.setObsolete(false);
	if(home !is null)
		home.modLaborIncome(-EXTRA_LABOR);
}

bool test_autobuy_even_investment(double elapsed) {
	if(elapsed < waitUntil)
		return false;

	if(phase == 0) {
		@home = playerEmpire.Homeworld;
		@added = findSupport("Beamship");
		@retired = findSupport("Missile Boat");
		const Design@ favorite = findSupport("Heavy Gunship");
		const Design@ flagship;
		for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
			const Design@ dsg = playerEmpire.designs[i];
			if(!dsg.obsolete && dsg.newest() is dsg && dsg.hasTag(ST_Weapon)
					&& !dsg.hasTag(ST_Support) && !dsg.hasTag(ST_Satellite))
				@flagship = dsg;
		}
		testCheck(home !is null && flagship !is null, "player has a home planet and a flagship design");
		testCheck(added !is null && retired !is null && favorite !is null, "player has the support designs");
		if(home is null || flagship is null || added is null || retired is null || favorite is null)
			return true;

		//The empire has built many Heavy Gunships before. Beamships are not in use yet.
		for(uint i = 0; i < 200; ++i)
			favorite.incBuilt();
		added.setObsolete(true);

		playerEmpire.modTotalBudget(+1000000, MoT_Misc);
		home.modLaborIncome(+EXTRA_LABOR);
		@leader = createShip(home.position + vec3d(home.radius + 30.0, 0, 0), flagship, playerEmpire, free=true);
		phase = 1;
		waitUntil = elapsed + 2.0;
		return false;
	}

	if(phase == 1) {
		leader.autoFillSupports = false;
		leader.modSupplyCapacity(+4000);
		leader.autoBuySupports = true;
		phase = 2;
		waitUntil = elapsed + 1.0;
		return false;
	}

	if(phase == 2) {
		//Enough ships to see several rounds of every design.
		if(leader.supportCount < 60 && elapsed < 60.0)
			return false;
		testCheck(leader.supportCount >= 60, "auto-buy built enough supports: " + leader.supportCount);
		testCheck(getExcess("start") <= 0, "investment differs by at most one ship");
		testCheck(countShips(added) == 0, "a retired design is not bought");

		//The player changes the designs in use. The fleet has also lost some ships
		//of the design that is retired now.
		added.setObsolete(false);
		retired.setObsolete(true);
		leader.addSupportGhosts(retired, 5);
		retiredCount = countShips(retired);
		phase = 3;
		waitUntil = elapsed + 1.0;
		return false;
	}

	if(getExcess() > 0 && elapsed < 90.0)
		return false;
	testCheck(getExcess("changed") <= 0, "the new design caught up with the others");
	testCheck(countShips(added) > 0, "the new design was bought");
	testCheck(countShips(retired) == retiredCount, "no more ships of the retired design: " + countShips(retired)
		+ ", before " + retiredCount);
	testCheck(leader.getGhostCount(retired) == 0, "lost ships of the retired design do not keep their room");
	finish();
	return true;
}
