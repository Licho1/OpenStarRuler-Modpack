// Support ships that a shipyard finishes after their flagship has left follow it and reach the fleet.
import object_creation;
import systems;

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

bool test_late_supports_reach_the_fleet(double elapsed) {
	if(lead is null) {
		const Design@ dsg = findDesign(false);
		testCheck(dsg !is null && findDesign(true) !is null && playerEmpire.Homeworld !is null, "found designs and a home");
		if(dsg is null || findDesign(true) is null || playerEmpire.Homeworld is null)
			return true;
		Planet@ home = playerEmpire.Homeworld;
		// Fly into empty space, as far as possible from every star and from everybody who could attack
		double best = 0;
		for(uint i = 0; i < 48; ++i) {
			vec3d dir = quaterniond_fromAxisAngle(vec3d_up(), twopi * i / 48.0) * vec3d_front();
			double room = INFINITY;
			for(uint n = 0, ncnt = systemCount; n < ncnt; ++n) {
				vec3d star = getSystem(n).position - home.position;
				star.y = 0;
				// The whole way counts for stars, the end also for the size of the system
				double along = clamp(star.dot(dir), 0.0, 9000.0);
				room = min(room, star.distanceTo(dir * along));
				room = min(room, star.distanceTo(dir * 9000.0) - getSystem(n).radius);
			}
			if(room > best) {
				best = room;
				goal = home.position + dir * 9000.0;
			}
		}
		testLog("the way keeps "+int(best)+" away from every star");
		testCheck(best > 300.0, "found a free way into empty space");
		if(best <= 300.0)
			return true;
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
