// A guarded pickup (debris, ancient station, ...) must stay where it is when the
// fleet that guards it is destroyed. It must not move and must not disappear.
import object_creation;
import pickups;
import remnant_designs;
import ship_groups;
from empire import Creeps;

class GuardCase {
	string name;
	Pickup@ pickup;
	array<Ship@> leaders;
	vec3d startPos;
	double killedAt = -1;
	bool done = false;
};

array<GuardCase@> guardCases;
double guardStart = -1;
int guardShot = 0;
double guardShotAt = 0;

GuardCase@ makeGuardCase(const string& name, const string& pickupType, const vec3d& pos, Region@ region, uint leaderCount) {
	GuardCase c;
	c.name = name;
	const PickupType@ type = getPickupType(pickupType);
	testCheck(type !is null, "pickup type "+pickupType+" exists");
	if(type is null)
		return null;

	//Same placement as makeCreepCamp: the pickup is offset from the fleet
	@c.pickup = createPickup(pos + vec3d(40.0, 8.0, 25.0), type.id, defaultEmpire);
	c.pickup.finalizeCreation();
	if(region !is null) {
		@c.pickup.region = region;
		region.enterRegion(c.pickup);
	}

	for(uint i = 0; i < leaderCount; ++i) {
		vec3d leaderPos = pos;
		if(i > 0)
			leaderPos += vec3d(30.0 * i, 0, -20.0 * i);
		Ship@ leader = spawnRemnantFleet(leaderPos, 40, 1.0);
		leader.setAutoMode(AM_HoldPosition);
		c.pickup.addPickupProtector(leader);
		c.leaders.insertLast(leader);
	}
	return c;
}

bool test_pickup_stays_when_guards_die(double elapsed) {
	if(guardStart < 0) {
		//Protectors that die in the first 5 seconds of a game destroy the pickup
		//on purpose (camps on top of home systems), so start after that.
		if(gameTime < 6.0)
			return false;
		Planet@ home = playerEmpire.planetList[0];
		Region@ reg = home.region;
		vec3d base = home.position + vec3d(home.radius + 300.0, 0, 0);
		guardCases.insertLast(makeGuardCase("one fleet", "AncientKnowledge", base, reg, 1));
		guardCases.insertLast(makeGuardCase("two fleets, flagship dies first", "DefenseMedium", base + vec3d(0, 0, 250.0), reg, 2));
		guardCases.insertLast(makeGuardCase("two fleets, both die", "InfluenceMedium", base + vec3d(0, 0, -250.0), reg, 2));
		guardStart = elapsed;
		return false;
	}

	//Let the pickups follow their fleets for a moment, then remember where they are
	double t = elapsed - guardStart;
	if(t < 2.0)
		return false;
	if(t < 2.5) {
		for(uint i = 0; i < guardCases.length; ++i) {
			GuardCase@ c = guardCases[i];
			if(c is null || c.killedAt >= 0)
				continue;
			c.startPos = c.pickup.position;
			testLog(c.name+": pickup at "+c.startPos+", valid="+c.pickup.valid);
			c.leaders[0].destroy();
			if(c.name == "two fleets, both die")
				c.leaders[1].destroy();
			c.killedAt = t;
		}
		return false;
	}

	//Watch the pickups for 10 seconds after the guards die
	if(t < 13.0) {
		for(uint i = 0; i < guardCases.length; ++i) {
			GuardCase@ c = guardCases[i];
			if(c is null || c.done)
				continue;
			if(!c.pickup.valid) {
				testFail(c.name+": pickup disappeared "+(t - c.killedAt)+" s after the flagship died");
				c.done = true;
				continue;
			}
			double moved = c.pickup.position.distanceTo(c.startPos);
			if(moved > 1.0) {
				testFail(c.name+": pickup moved by "+moved+" to "+c.pickup.position);
				c.done = true;
			}
		}
		return false;
	}

	//Screenshot of the pickup whose fleet was destroyed
	if(guardShot == 0) {
		testFocusCamera(guardCases[0].pickup, 150.0);
		guardShotAt = t;
		guardShot = 1;
		return false;
	}
	if(t - guardShotAt < 3.0)
		return false;
	for(uint i = 0; i < guardCases.length; ++i) {
		GuardCase@ c = guardCases[i];
		if(c is null)
			continue;
		testLog(c.name+": pickup valid="+c.pickup.valid+" at "+c.pickup.position
				+", protected="+c.pickup.isPickupProtected);
		testCheck(c.pickup.valid, c.name+": pickup still exists");
	}
	testScreenshot("pickup_guard_after");
	return true;
}

// The same in a real fight: a player fleet attacks the camp and kills the flagship.
GuardCase@ fightCase;
Ship@ attacker;
double fightStart = -1;
vec3d fightLastPos;
bool fightLogged = false;

bool test_pickup_stays_after_fight(double elapsed) {
	if(fightCase is null) {
		Planet@ home = playerEmpire.planetList[0];
		vec3d base = home.position + vec3d(-(home.radius + 400.0), 0, 0);
		@fightCase = makeGuardCase("fight", "AncientKnowledge", base, home.region, 1);
		@attacker = spawnRemnantFleet(base + vec3d(-300.0, 0, 0), 600, 1.0, playerEmpire);
		attacker.addAttackOrder(fightCase.leaders[0], false);
		fightStart = elapsed;
		gameSpeed = 5.0;
		return false;
	}
	GuardCase@ c = fightCase;
	double t = elapsed - fightStart;
	if(!c.pickup.valid) {
		testFail("fight: pickup disappeared"+(c.killedAt >= 0 ? " "+(t - c.killedAt)+" s after the flagship died" : " before the flagship died"));
		gameSpeed = 1.0;
		return true;
	}
	if(c.killedAt < 0) {
		fightLastPos = c.pickup.position;
		if(!c.leaders[0].valid) {
			c.killedAt = t;
			c.startPos = fightLastPos;
			testLog("fight: flagship died after "+t+" s, pickup at "+c.startPos);
		}
		else if(t > 240.0) {
			testFail("fight: flagship still alive after 240 s");
			gameSpeed = 1.0;
			return true;
		}
		return false;
	}
	double moved = c.pickup.position.distanceTo(c.startPos);
	if(moved > 1.0 && !fightLogged) {
		testFail("fight: pickup moved by "+moved+" to "+c.pickup.position);
		fightLogged = true;
	}
	if(t - c.killedAt < 14.0)
		return false;
	if(guardShot != 2) {
		gameSpeed = 1.0;
		testFocusCamera(c.pickup, 150.0);
		guardShot = 2;
		return false;
	}
	if(t - c.killedAt < 20.0)
		return false;
	testScreenshot("pickup_guard_after_fight");
	testLog("fight: 20 s after the flagship died the pickup is at "+c.pickup.position+", protected="+c.pickup.isPickupProtected);
	gameSpeed = 1.0;
	return true;
}
