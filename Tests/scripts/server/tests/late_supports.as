// Support ships that a shipyard finishes after their flagship has left follow it and reach the fleet.
import object_creation;
import systems;
import ftl;
import ship_groups;
import resources;

Ship@ lead;
array<Ship@> late;
vec3d goal;
double leftAt = -1, arrivedAt = -1, nextLog = 0;

const Design@ findDesign(bool support) {
	const Design@ best;
	ReadLock lock(playerEmpire.designMutex);
	for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
		const Design@ dsg = playerEmpire.designs[i];
		if(dsg.obsolete || dsg.newer !is null || dsg.hasTag(ST_IsSupport) != support || dsg.hasTag(ST_Satellite) || dsg.hasTag(ST_Station))
			continue;
		if(support ? dsg.size > 8 : dsg.total(SV_SupportCapacity) < 40)
			continue;
		if(best is null || dsg.size < best.size)
			@best = dsg;
	}
	return best;
}

// These tests take several game minutes. In a full test run an AI empire that is at war with the player can take the home planet by then
void endWars() {
	uint ended = 0;
	for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
		Empire@ emp = getEmpire(i);
		if(!emp.major || emp is playerEmpire || !(emp.isHostile(playerEmpire) || playerEmpire.isHostile(emp)))
			continue;
		emp.setHostile(playerEmpire, false);
		playerEmpire.setHostile(emp, false);
		ended += 1;
	}
	if(ended != 0)
		testLog("ended "+ended+" wars of the player");
}

uint following(double range) {
	uint n = 0;
	for(uint i = 0; i < late.length; ++i) {
		if(late[i].valid && late[i].Leader is lead && late[i].position.distanceTo(lead.position) < range)
			n += 1;
	}
	return n;
}

// A way of this length into empty space, as far as possible from every star and from everybody who could attack
vec3d freeWay(const vec3d& from, double length) {
	vec3d end;
	double best = 0;
	for(uint i = 0; i < 48; ++i) {
		vec3d dir = quaterniond_fromAxisAngle(vec3d_up(), twopi * i / 48.0) * vec3d_front();
		double room = INFINITY;
		for(uint n = 0, ncnt = systemCount; n < ncnt; ++n) {
			vec3d star = getSystem(n).position - from;
			star.y = 0;
			// The whole way counts for stars, the end also for the size of the system
			room = min(room, star.distanceTo(dir * clamp(star.dot(dir), 0.0, length)));
			room = min(room, star.distanceTo(dir * length) - getSystem(n).radius);
		}
		if(room > best) {
			best = room;
			end = from + dir * length;
		}
	}
	testLog("the way keeps "+int(best)+" away from every star");
	testCheck(best > 300.0, "found a free way into empty space");
	return end;
}

bool test_late_supports_reach_the_fleet(double elapsed) {
	if(lead is null) {
		const Design@ dsg = findDesign(false);
		testCheck(dsg !is null && findDesign(true) !is null && playerEmpire.Homeworld !is null, "found designs and a home");
		if(dsg is null || findDesign(true) is null || playerEmpire.Homeworld is null)
			return true;
		Planet@ home = playerEmpire.Homeworld;
		goal = freeWay(home.position, 9000.0);
		endWars();
		@lead = createShip(home.position + vec3d(home.radius + 60.0, 0, 0), dsg, playerEmpire, free=true);
		lead.setHoldFire(true);
		// Other tests can turn this on for all new fleets. A full fleet takes no more ships
		lead.autoFillSupports = false;
		lead.autoBuySupports = false;
		gameSpeed = 5.0;
		return false;
	}
	if(leftAt < 0) {
		if(elapsed < 3.0)
			return false;
		lead.addMoveOrder(goal);
		leftAt = elapsed;
		testLog("fleet leaves, distance "+int(lead.position.distanceTo(goal)));
		return false;
	}
	Planet@ home = playerEmpire.Homeworld;
	double away = lead.position.distanceTo(home.position);
	// One ship is finished every time the fleet is another 800 units away
	if(late.length < 4 && away > 800.0 * (late.length + 1)) {
		late.insertLast(createShip(home, findDesign(true), playerEmpire, lead, free=true));
		testLog("support ship "+late.length+" finished, fleet is "+int(away)+" away, support capacity used "+lead.SupplyUsed+" of "+lead.SupplyCapacity);
	}
	if(elapsed > nextLog) {
		nextLog = elapsed + 15.0;
		string text;
		for(uint i = 0; i < late.length; ++i)
			text += " "+(late[i].valid && late[i].Leader is lead ? ""+int(late[i].position.distanceTo(lead.position)) : (late[i].valid ? "cut off" : "destroyed"));
		testLog("t="+int(elapsed - leftAt)+(lead.valid ? "" : " FLEET DESTROYED")+" fleet flew "+int(away)+", support ships behind:"+text);
	}
	if(arrivedAt < 0 && lead.position.distanceTo(goal) < 50.0) {
		arrivedAt = elapsed;
		testLog("fleet arrived after "+int(elapsed - leftAt)+" s");
	}
	bool all = late.length == 4 && following(lead.getFormationRadius() * 1.5) == late.length;
	if((arrivedAt > 0 && (all || elapsed > arrivedAt + 120.0)) || elapsed > 900.0) {
		testCheck(late.length == 4, "four ships were finished late: "+late.length);
		testCheck(all, "support ships that reached the fleet: "+following(lead.getFormationRadius() * 1.5)+" of "+late.length);
		gameSpeed = 1.0;
		// The next tests use the same game
		for(uint i = 0; i < late.length; ++i) {
			if(late[i].valid)
				late[i].destroy();
		}
		if(lead.valid)
			lead.destroy();
		return true;
	}
	return false;
}

// The orders that a player gives: buy, dismiss, jump. And a ship that can not catch up is still given up.
Ship@ fleet;
Ship@ last;
const Design@ bought;
uint phase = 0;
double since = 0, laborChange = 0;
vec3d jumpFrom, jumpTo;
bool hurry = false, jumped = false;

// Sets how long the shipyard needs for one ship
void setBuildTime(double seconds) {
	Planet@ home = playerEmpire.Homeworld;
	double change = (getLaborCost(bought) / seconds - home.laborIncome) / home.laborFactor;
	home.modLaborIncome(change);
	laborChange += change;
}

uint together(double range) {
	uint n = 0;
	for(uint i = 0, cnt = fleet.supportCount; i < cnt; ++i) {
		if(fleet.supportShip[i].position.distanceTo(fleet.position) < range)
			n += 1;
	}
	return n;
}

bool stopPlayerTest() {
	gameSpeed = 1.0;
	playerEmpire.Homeworld.modLaborIncome(-laborChange);
	array<Object@> ships;
	for(uint i = 0, cnt = fleet.supportCount; i < cnt; ++i) {
		//A ship can leave the fleet between the two calls
		Object@ ship = fleet.supportShip[i];
		if(ship !is null)
			ships.insertLast(ship);
	}
	for(uint i = 0; i < ships.length; ++i)
		ships[i].destroy();
	if(fleet.valid)
		fleet.destroy();
	return true;
}

bool test_player_orders_for_a_fleet_that_left(double elapsed) {
	Planet@ home = playerEmpire.Homeworld;
	if(phase == 0) {
		const Design@ dsg = findDesign(false);
		@bought = findDesign(true);
		if(home is null || dsg is null || bought is null) {
			testFail("no home or no design");
			return true;
		}
		endWars();
		playerEmpire.modTotalBudget(+1000000, MoT_Misc);
		@fleet = createShip(home.position + vec3d(home.radius + 60.0, 0, 0), dsg, playerEmpire, free=true);
		fleet.setHoldFire(true);
		fleet.autoFillSupports = false;
		fleet.autoBuySupports = false;
		gameSpeed = 7.0;
		phase = 1;
		since = elapsed;
		return false;
	}
	if(home is null || !fleet.valid) {
		testFail(home is null ? "the player lost the home planet" : "the fleet was destroyed");
		gameSpeed = 1.0;
		return true;
	}
	double range = fleet.getFormationRadius() * 1.5;
	double away = fleet.position.distanceTo(home.position);
	if(elapsed > since + 400.0) {
		testFail("no progress in phase "+phase+", ships "+fleet.supportCount+", with the fleet "+together(range)+", fleet is "+int(away)+" away");
		return stopPlayerTest();
	}
	if(phase == 1) {
		// The planet has its labor only some seconds after the start of the game
		if(elapsed < since + 3.0)
			return false;
		if(laborChange == 0) {
			setBuildTime(10.0);
			fleet.orderSupports(bought, 3);
			return false;
		}
		if(fleet.supportCount == 0)
			return false;
		// The first ship is built. The second one is finished when the fleet is far away
		setBuildTime(2000.0);
		fleet.addMoveOrder(freeWay(home.position, 9000.0));
		testLog("t="+int(elapsed - since)+" ordered 3 "+bought.name+", one is built, the shipyard works on the second, the fleet leaves");
		phase = 2;
		since = elapsed;
	}
	else if(phase == 2) {
		if(fleet.supportCount < 2) {
			if(away > 3000.0 && !hurry) {
				hurry = true;
				setBuildTime(5.0);
			}
			return false;
		}
		testLog("t="+int(elapsed - since)+" the second ship is built, fleet is "+int(away)+" away");
		testCheck(away > 2500.0, "the fleet is far away when the ship is finished");
		testCheck(fleet.supportCount == 2 && fleet.hasOrderedSupports, "the third order waits until the fleet is at a shipyard");
		fleet.scuttleSupports(bought, 1);
		phase = 3;
		since = elapsed;
	}
	else if(phase == 3) {
		if(fleet.hasOrderedSupports || together(range) < 2 || away < 8900.0)
			return false;
		testLog("t="+int(elapsed - since)+" both bought ships are with the fleet, "+int(away)+" away");
		testCheck(fleet.supportCount == 2 && fleet.SupplyGhost == 0, "the canceled order is gone, the ships stay");
		// The fleet is there. Two more ships are finished, and the player dismisses one of them
		@last = createShip(home, bought, playerEmpire, fleet, free=true);
		createShip(home, bought, playerEmpire, fleet, free=true);
		phase = 4;
		since = elapsed;
	}
	else if(phase == 4) {
		if(elapsed < since + 5.0)
			return false;
		testCheck(fleet.supportCount == 4, "two more ships belong to the fleet: "+fleet.supportCount);
		fleet.scuttleSupports(bought, 3);
		phase = 5;
		since = elapsed;
	}
	else if(phase == 5) {
		if(elapsed < since + 3.0)
			return false;
		testCheck(fleet.supportCount == 1 && fleet.SupplyGhost == 0, "dismissed ships are gone at once, near and far, left "+fleet.supportCount);
		if(!last.valid)
			@last = cast<Ship>(fleet.supportShip[0]);
		testLog("the ship that is left is "+int(last.position.distanceTo(fleet.position))+" behind");
		if(canHyperdrive(fleet)) {
			playerEmpire.modFTLCapacity(+10000);
			playerEmpire.modFTLStored(+10000, true);
			jumpFrom = fleet.position;
			jumpTo = freeWay(jumpFrom, 6000.0);
			fleet.addHyperdriveOrder(jumpTo);
			phase = 6;
		}
		else {
			testLog("the fleet has no hyperdrive, no jump");
			phase = 7;
		}
		since = elapsed;
	}
	else if(phase == 6) {
		if(fleet.isFTLing)
			jumped = true;
		if(elapsed < since + 5.0 || fleet.isFTLing || fleet.hasOrders)
			return false;
		testCheck(jumped && fleet.position.distanceTo(jumpTo) < 500.0, "the fleet jumped over "+int(jumpFrom.distanceTo(fleet.position))+" in "+int(elapsed - since)+" s");
		testCheck(last.valid && last.Leader is fleet, "the ship still belongs to the fleet after the jump");
		testLog("after the jump the ship is "+int(last.position.distanceTo(fleet.position))+" behind");
		phase = 7;
	}
	else if(phase == 7) {
		if(together(range) < 1 && last.valid)
			return false;
		testCheck(last.valid && last.Leader is fleet, "the ship is with the fleet "+int(elapsed - since)+" s after the start of the jump");
		// A ship that does not move
		@last = createShip(home, bought, playerEmpire, fleet, free=true);
		phase = 8;
		since = elapsed;
	}
	else if(phase == 8) {
		if(last.valid && last.Leader is fleet) {
			last.position = home.position + vec3d(home.radius + 200.0, 0, 0);
			last.velocity = vec3d();
			return false;
		}
		double held = elapsed - since;
		testCheck(held > 170.0 && held < 200.0, "a ship that can not catch up is given up after about 180 s: "+int(held));
		if(last.valid)
			last.destroy();
		return stopPlayerTest();
	}
	return false;
}
