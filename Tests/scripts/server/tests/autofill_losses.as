// A fleet with auto-fill and auto-buy that lost ships, near a planet that has the same
// ships: auto-fill takes the ships of the planet, auto-buy rebuilds the rest.
import object_creation;
import ship_groups;

const double EXTRA_LABOR = 20.0;
const uint LOST = 4;
const uint ON_PLANET = 2;

Planet@ home;
Ship@ leader;
const Design@ dsg;
//Ships of the design that the planet has before auto-fill. Earlier tests can leave some there.
array<Ship@> planetShips;
//Other fleets of the player would take the ships of the planet first.
array<Object@> otherFleets;
uint phase = 0;
double waitUntil = 0;
double deadline = 0;

const Design@ findDesign(bool support) {
	for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
		const Design@ other = playerEmpire.designs[i];
		if(other.obsolete || other.newest() !is other || other.hasTag(ST_Satellite) || other.hasTag(ST_Station))
			continue;
		if(support ? other.name == "Missile Boat" : (other.hasTag(ST_Weapon) && !other.hasTag(ST_Support)))
			return other;
	}
	return null;
}

//Room that the groups of the fleet should take: ships, orders and lost ships.
int groupSupply() {
	array<GroupData> groups;
	groups.syncFrom(leader.getSupportGroups());
	int total = 0;
	for(uint i = 0, cnt = groups.length; i < cnt; ++i)
		total += int(groups[i].totalSize) * int(groups[i].dsg.size);
	return total;
}

uint movedShips() {
	uint moved = 0;
	for(uint i = 0, cnt = planetShips.length; i < cnt; ++i) {
		if(planetShips[i].valid && planetShips[i].Leader is leader)
			++moved;
	}
	return moved;
}

void finish() {
	for(uint i = 0, cnt = otherFleets.length; i < cnt; ++i)
		otherFleets[i].autoFillSupports = true;
	leader.autoFillSupports = false;
	leader.autoBuySupports = false;
	home.allowFillFrom = true;
	home.modSupplyCapacity(-200);
	home.modLaborIncome(-EXTRA_LABOR);
}

bool test_autofill_with_autobuy_after_losses(double elapsed) {
	if(elapsed < waitUntil)
		return false;

	if(phase == 0) {
		@home = playerEmpire.Homeworld;
		@dsg = findDesign(true);
		const Design@ flagship = findDesign(false);
		testCheck(home !is null && dsg !is null && flagship !is null, "player has the planet and designs");
		if(home is null || dsg is null || flagship is null)
			return true;
		playerEmpire.modTotalBudget(+1000000, MoT_Misc);
		home.modLaborIncome(+EXTRA_LABOR);
		home.modSupplyCapacity(+200);
		home.allowFillFrom = false;
		@leader = createShip(home.position + vec3d(home.radius + 30.0, 0, 0), flagship, playerEmpire, free=true);
		phase = 1;
		waitUntil = elapsed + 2.0;
		return false;
	}

	if(phase == 1) {
		for(uint i = 0, cnt = playerEmpire.fleetCount; i < cnt; ++i) {
			Object@ fleet = playerEmpire.fleets[i];
			if(fleet !is null && fleet !is leader && fleet.hasLeaderAI && fleet.autoFillSupports) {
				fleet.autoFillSupports = false;
				otherFleets.insertLast(fleet);
			}
		}
		leader.autoFillSupports = false;
		leader.autoBuySupports = false;
		leader.modSupplyCapacity(200 - int(leader.SupplyCapacity));
		for(uint i = 0; i < LOST; ++i)
			createShip(leader.position, dsg, playerEmpire, leader);
		for(uint i = 0; i < ON_PLANET; ++i)
			createShip(home, dsg, playerEmpire, home);
		phase = 2;
		waitUntil = elapsed + 3.0;
		return false;
	}

	if(phase == 2) {
		testCheck(leader.getSupportCount(dsg) == LOST, "the fleet has its ships: " + leader.getSupportCount(dsg));
		for(uint i = 0, cnt = home.supportCount; i < cnt; ++i) {
			Ship@ ship = cast<Ship>(home.supportShip[i]);
			if(ship !is null && ship.blueprint.design is dsg)
				planetShips.insertLast(ship);
		}
		testCheck(planetShips.length >= ON_PLANET, "the planet has its ships: " + planetShips.length);
		leader.addManualSupports(dsg, LOST);
		array<Object@> ships;
		for(uint i = 0, cnt = leader.supportCount; i < cnt; ++i)
			ships.insertLast(leader.supportShip[i]);
		for(uint i = 0; i < ships.length; ++i)
			ships[i].destroy();
		phase = 3;
		deadline = elapsed + 10.0;
		return false;
	}

	if(phase == 3) {
		int lostSupply = int(LOST) * int(dsg.size);
		if(int(leader.SupplyGhost) < lostSupply && elapsed < deadline)
			return false;
		testCheck(int(leader.SupplyGhost) == lostSupply, "the losses are registered: " + leader.SupplyGhost + " of " + lostSupply);
		home.allowFillFrom = true;
		phase = 4;
		deadline = elapsed + 10.0;
		return false;
	}

	if(phase == 4) {
		if(home.region.AvailSupportMask & playerEmpire.mask == 0 && elapsed < deadline)
			return false;
		testCheck(home.region.AvailSupportMask & playerEmpire.mask != 0, "the planet offers its ships");
		leader.autoFillSupports = true;
		leader.autoBuySupports = true;
		phase = 5;
		deadline = elapsed + 30.0;
		return false;
	}

	if(phase == 5) {
		bool done = movedShips() >= ON_PLANET && leader.getSupportCount(dsg) >= LOST && leader.SupplyGhost == 0;
		if(!done && elapsed < deadline)
			return false;
		testLog("moved " + movedShips() + ", ships " + leader.getSupportCount(dsg) + ", lost " + leader.SupplyGhost
			+ ", supply " + leader.SupplyUsed + "/" + leader.SupplyCapacity);
		testCheck(movedShips() >= ON_PLANET, "auto-fill took the ships of the planet: " + movedShips());
		testCheck(leader.getSupportCount(dsg) >= LOST, "the fleet has all lost ships again: " + leader.getSupportCount(dsg));
		testCheck(leader.SupplyGhost == 0, "no lost ships are left");
		finish();
		phase = 6;
		waitUntil = elapsed + 3.0;
		return false;
	}

	testCheck(int(leader.SupplyUsed) == groupSupply(), "used supply " + leader.SupplyUsed + " matches the ships " + groupSupply());
	return true;
}
