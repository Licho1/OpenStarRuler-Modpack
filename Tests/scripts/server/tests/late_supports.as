// Support ships that a shipyard finishes after their flagship has left follow it and reach the fleet.
import object_creation;
import systems;
import ftl;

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
double since = 0, builtAt = 0;
const double LABOR = 20.0;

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
	playerEmpire.Homeworld.modLaborIncome(-LABOR);
	while(fleet.supportCount != 0 && fleet.valid)
		fleet.supportShip[0].destroy();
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
		playerEmpire.modTotalBudget(+1000000, MoT_Misc);
		home.modLaborIncome(+LABOR);
		@fleet = createShip(home.position + vec3d(home.radius + 60.0, 0, 0), dsg, playerEmpire, free=true);
		fleet.setHoldFire(true);
		fleet.autoFillSupports = false;
		fleet.autoBuySupports = false;
		gameSpeed = 5.0;
		phase = 1;
		since = elapsed;
		return false;
	}
	if(!fleet.valid) {
		testFail("the fleet was destroyed");
		gameSpeed = 1.0;
		return true;
	}
	double range = fleet.getFormationRadius() * 1.5;
	double away = fleet.position.distanceTo(home.position);
	if(phase == 1) {
		if(elapsed < since + 3.0)
			return false;
		fleet.orderSupports(bought, 4);
		fleet.addMoveOrder(freeWay(home.position, 9000.0));
		testLog("ordered 4 "+bought.name+", the fleet leaves");
		phase = 2;
		since = elapsed;
	}
	else if(phase == 2) {
		// All are built, and the last one is still on its way
		if(fleet.hasOrderedSupports || fleet.supportCount < 4 || away < 4000.0) {
			if(elapsed > since + 300.0) {
				testFail("bought ships: "+fleet.supportCount+" of 4, still ordered "+fleet.hasOrderedSupports+", fleet "+int(away)+" away");
				return stopPlayerTest();
			}
			return false;
		}
		testLog("t="+int(elapsed - since)+" all 4 are built, fleet is "+int(away)+" away, with the fleet "+together(range));
		fleet.scuttleSupports(bought, 1);
		phase = 3;
		since = elapsed;
	}
	else if(phase == 3) {
		if(elapsed < since + 3.0)
			return false;
		testCheck(fleet.supportCount == 3, "a dismissed ship is gone at once, left "+fleet.supportCount);
		testCheck(fleet.SupplyGhost == 0, "a dismissed ship leaves no place for a lost ship");
		phase = 4;
	}
	else if(phase == 4) {
		if(together(range) < 3 && elapsed < since + 300.0)
			return false;
		testCheck(together(range) == 3 && fleet.supportCount == 3, "bought ships that reached the fleet: "+together(range)+" of 3");
		// The last ship is finished when the fleet is far away, and the fleet jumps
		@last = createShip(home, bought, playerEmpire, fleet, free=true);
		phase = canHyperdrive(fleet) ? 5 : 7;
		if(phase == 7)
			testLog("the fleet has no hyperdrive, no jump");
		since = elapsed;
	}
	else if(phase == 5) {
		if(elapsed < since + 5.0)
			return false;
		playerEmpire.modFTLCapacity(+10000);
		playerEmpire.modFTLStored(+10000, true);
		vec3d to = freeWay(fleet.position, 6000.0);
		testLog("jump over "+int(fleet.position.distanceTo(to))+", last ship is "+int(last.position.distanceTo(fleet.position))+" behind");
		fleet.addHyperdriveOrder(to);
		phase = 6;
		since = elapsed;
		builtAt = away;
	}
	else if(phase == 6) {
		if(elapsed < since + 60.0)
			return false;
		testCheck(!fleet.isFTLing && !fleet.hasOrders, "the jump is over, fleet is "+int(away)+" from home");
		testLog("after the jump the last ship is "+int(last.position.distanceTo(fleet.position))+" behind");
		phase = 7;
		since = elapsed;
	}
	else if(phase == 7) {
		if(together(range) < 4 && last.valid && elapsed < since + 300.0)
			return false;
		testCheck(last.valid && last.Leader is fleet && together(range) == 4, "the last ship reached the fleet after "+int(elapsed - since)+" s, with the fleet "+together(range)+" of 4");
		if(last.valid)
			last.destroy();
		// A ship that is much too slow
		@last = createShip(home, bought, playerEmpire, fleet, free=true);
		phase = 8;
		since = elapsed;
	}
	else if(phase == 8) {
		if(last.valid && last.Leader is fleet)  {
			last.position = home.position + vec3d(home.radius + 200.0, 0, 0);
			last.velocity = vec3d();
			if(elapsed < since + 260.0)
				return false;
		}
		double held = elapsed - since;
		testLog("a ship that does not move was given up after "+int(held)+" s");
		testCheck(held > 170.0 && held < 200.0, "a ship that can not catch up is given up after about 180 s");
		if(last.valid)
			last.destroy();
		return stopPlayerTest();
	}
	return false;
}
