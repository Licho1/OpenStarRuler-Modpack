// A fleet that was full and lost ships: auto-buy first rebuilds the ships the
// player bought by hand, then fills the rest evenly between the designs.
import object_creation;
import resources;
import cargo;
import ship_groups;

const double EXTRA_LABOR = 20.0;
const uint ROSTER = 10;
const int CAPACITY = 200;

Planet@ home;
Ship@ leader;
const Design@ hand;
const Design@ lost;
uint phase = 0;
double waitUntil = 0;
double deadline = 0;
uint lostLeft = 0;

const Design@ findSupport(const string& name) {
	for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
		const Design@ dsg = playerEmpire.designs[i];
		if(dsg.newest() is dsg && dsg.hasTag(ST_Support) && dsg.name == name)
			return dsg;
	}
	return null;
}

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

void logFleet(const string& label) {
	string text = label + ": supply " + leader.SupplyUsed + "/" + leader.SupplyCapacity + ", lost " + leader.SupplyGhost;
	for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
		const Design@ dsg = playerEmpire.designs[i];
		if(dsg.newest() is dsg && dsg.hasTag(ST_Support) && !dsg.obsolete && !hasDesignCosts(dsg))
			text += ", " + dsg.name + " " + countShips(dsg) + " (money " + (countShips(dsg) * getBuildCost(dsg)) + ")";
	}
	testLog(text);
}

bool isFull() {
	return leader.SupplyUsed >= leader.SupplyCapacity && leader.SupplyGhost == 0 && !leader.hasOrderedSupports;
}

//Destroys ships of the design until 'keep' are left.
void destroyShips(const Design@ dsg, uint keep) {
	array<Ship@> ships;
	for(uint i = 0, cnt = leader.supportCount; i < cnt; ++i) {
		Ship@ ship = cast<Ship>(leader.supportShip[i]);
		if(ship !is null && ship.blueprint.design is dsg)
			ships.insertLast(ship);
	}
	for(uint i = keep; i < ships.length; ++i)
		ships[i].destroy();
}

void finish() {
	leader.autoBuySupports = false;
	home.modLaborIncome(-EXTRA_LABOR);
}

bool test_autobuy_replaces_losses(double elapsed) {
	if(elapsed < waitUntil)
		return false;

	if(phase == 0) {
		@home = playerEmpire.Homeworld;
		@hand = findSupport("Missile Boat");
		@lost = findSupport("Gunship");
		const Design@ flagship;
		for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
			const Design@ dsg = playerEmpire.designs[i];
			if(!dsg.obsolete && dsg.newest() is dsg && dsg.hasTag(ST_Weapon)
					&& !dsg.hasTag(ST_Support) && !dsg.hasTag(ST_Satellite) && !dsg.hasTag(ST_Station))
				@flagship = dsg;
		}
		testCheck(home !is null && hand !is null && lost !is null && flagship !is null, "player has the planet and designs");
		if(home is null || hand is null || lost is null || flagship is null)
			return true;
		playerEmpire.modTotalBudget(+1000000, MoT_Misc);
		home.modLaborIncome(+EXTRA_LABOR);
		@leader = createShip(home.position + vec3d(home.radius + 30.0, 0, 0), flagship, playerEmpire, free=true);
		phase = 1;
		waitUntil = elapsed + 2.0;
		return false;
	}

	if(phase == 1) {
		leader.autoFillSupports = false;
		leader.modSupplyCapacity(CAPACITY - int(leader.SupplyCapacity));
		leader.orderSupports(hand, ROSTER);
		leader.autoBuySupports = true;
		phase = 2;
		deadline = elapsed + 60.0;
		waitUntil = elapsed + 1.0;
		return false;
	}

	if(phase == 2) {
		if(!isFull() && elapsed < deadline)
			return false;
		logFleet("full");
		testCheck(isFull(), "auto-buy filled the fleet");
		testCheck(countShips(hand) > ROSTER, "auto-buy also bought the design of the roster");

		//The fleet loses most Missile Boats and all Gunships.
		destroyShips(hand, 2);
		destroyShips(lost, 0);
		phase = 3;
		return false;
	}

	if(phase == 3) {
		//Wait until the losses are registered.
		if(leader.getSupportCount(hand) > 2 && leader.SupplyGhost == 0)
			return false;
		logFleet("losses");
		phase = 4;
		deadline = elapsed + 60.0;
		return false;
	}

	if(phase == 4) {
		uint handNow = countShips(hand), lostNow = countShips(lost);
		if(handNow < ROSTER && elapsed < deadline) {
			if(lostNow != 0) {
				testFail("a Gunship was bought before the roster was complete: " + handNow + " of " + ROSTER);
				finish();
				return true;
			}
			return false;
		}
		logFleet("roster");
		testCheck(handNow >= ROSTER, "the roster was rebuilt first: " + handNow + " of " + ROSTER);
		phase = 5;
		return false;
	}

	if(!isFull() && elapsed < deadline)
		return false;
	logFleet("refilled");
	testCheck(isFull(), "auto-buy filled the fleet again");
	testCheck(countShips(lost) > 0, "the rest was filled with the design with the lowest investment");
	int handMoney = int(countShips(hand)) * getBuildCost(hand);
	int lostMoney = int(countShips(lost)) * getBuildCost(lost);
	testCheck(abs(handMoney - lostMoney) <= max(getBuildCost(hand), getBuildCost(lost)) * 2,
		"the rebuilt designs have even investment: " + handMoney + " and " + lostMoney);
	finish();
	return true;
}
