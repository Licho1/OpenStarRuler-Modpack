// Idle fleets with "Engage Enemies in System" / "Engage Nearby Enemies" attack Remnants,
// and a fleet that is already attacking follows a new engagement range.
// The Remnant fleet holds fire and does not move, so the distances are exact.
import object_creation;
import ship_groups;
import systems;
from remnant_designs import spawnRemnantFleet;
from empire import Creeps;

const double SPEED = 5.0;
// Free space beside the line between the fleet and the Remnants. The planets move during a test.
const double LINE_ROOM = 250.0;

class Fight {
	Region@ region;
	Ship@ foe;
	Ship@ fleet;
	double start = -1;
	double shotAt = -1;

	// distance: between the fleet and the Remnants, on a line beside the star
	// scout: use the Scout design and keep the stance that a new ship gets
	bool setup(double distance, AutoMode mode, bool scout = false) {
		vec3d middle;
		@region = findQuietSystem(distance, middle);
		const Design@ dsg = scout ? playerEmpire.getDesign("Scout") : findDesign(playerEmpire);
		testCheck(region !is null && dsg !is null, "found a quiet system and a design");
		if(region is null || dsg is null)
			return false;
		@foe = spawnRemnantFleet(middle - vec3d(distance * 0.5, 0, 0), 1500, 0.0);
		testCheck(foe !is null, "Remnant fleet exists");
		if(foe is null)
			return false;
		foe.setAutoMode(AM_HoldFire);
		@fleet = createShip(middle + vec3d(distance * 0.5, 0, 0), dsg, playerEmpire, free=true);
		fleet.autoFillSupports = false;
		if(!scout)
			fleet.setAutoMode(mode);
		gameSpeed = SPEED;
		return true;
	}

	double get_distance() {
		return fleet.position.distanceTo(foe.position);
	}

	bool get_attacking() {
		return fleet.getAttackTarget() is foe;
	}

	string describe() {
		Object@ target = fleet.getAttackTarget();
		return "valid=" + fleet.valid + "/" + foe.valid + " mode=" + fleet.getAutoMode() + " dist=" + int(distance)
			+ " range=" + int(fleet.getEngagementRange()) + " target=" + (target is null ? "none" : target.name)
			+ " visible=" + foe.isVisibleTo(fleet.owner) + " region=" + (fleet.region is region) + "/" + (foe.region is region);
	}

	void cleanup() {
		if(fleet !is null && fleet.valid)
			fleet.destroy();
		if(foe !is null && foe.valid)
			foe.destroy();
		gameSpeed = 1.0;
	}
};

// An armed flagship design with two different weapon ranges
const Design@ findDesign(Empire@ emp) {
	for(uint i = 0, cnt = emp.designCount; i < cnt; ++i) {
		const Design@ dsg = emp.designs[i];
		if(dsg.obsolete || dsg.newest() !is dsg || dsg.hasTag(ST_Station) || dsg.hasTag(ST_Support) || !dsg.hasTag(ST_Weapon))
			continue;
		double low = INFINITY, high = 0;
		for(uint j = 0, jcnt = dsg.subsystemCount; j < jcnt; ++j) {
			auto@ sys = dsg.subsystems[j];
			if(sys.type.hasTag(ST_IgnoreRange) || sys.type.hasTag(ST_RangeForRaid))
				continue;
			for(uint k = 0, kcnt = sys.effectorCount; k < kcnt; ++k) {
				low = min(low, sys.effectors[k].range);
				high = max(high, sys.effectors[k].range);
			}
		}
		if(high > low * 1.3)
			return dsg;
	}
	return null;
}

array<Region@> usedSystems;

// The middle of a line along x where no star or planet is close. A fleet flies around a planet
// that is between it and its target, and can come much closer to the target than its range.
bool findFreeLine(Region@ reg, double length, vec3d& middle) {
	for(double z = 0.6; z > 0.1; z -= 0.1) {
		for(uint side = 0; side < 2; ++side) {
			middle = reg.position + vec3d(0, 0, reg.radius * (side == 0 ? z : -z));
			line3dd line(middle - vec3d(length * 0.5, 0, 0), middle + vec3d(length * 0.5, 0, 0));
			array<Object@>@ objs = findInBox(reg.position - vec3d(reg.radius), reg.position + vec3d(reg.radius), ~0);
			bool free = true;
			for(uint i = 0, cnt = objs.length; i < cnt && free; ++i) {
				Object@ obj = objs[i];
				if(obj.isPlanet || obj.isStar)
					free = line.getClosestPoint(obj.position, false).distanceTo(obj.position) > obj.radius + LINE_ROOM;
			}
			if(free)
				return true;
		}
	}
	return false;
}

// A large system without ships, stations or planets with an owner, and with a free line in it
Region@ findQuietSystem(double length, vec3d& middle) {
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		Region@ reg = getSystem(i).object;
		if(reg.radius < 1300.0 || usedSystems.find(reg) >= 0)
			continue;
		array<Object@>@ objs = findInBox(reg.position - vec3d(reg.radius), reg.position + vec3d(reg.radius), ~0);
		bool quiet = true;
		for(uint j = 0, jcnt = objs.length; j < jcnt && quiet; ++j) {
			Object@ obj = objs[j];
			if(obj.isShip || obj.isOrbital || (obj.isPlanet && obj.owner.valid))
				quiet = false;
		}
		if(quiet && findFreeLine(reg, length, middle)) {
			usedSystems.insertLast(reg);
			return reg;
		}
	}
	return null;
}

// The fleet must attack and come into range by itself
bool attacksAlone(Fight@ fight, double elapsed, double distance, AutoMode mode, const string& shot) {
	if(fight.fleet is null) {
		if(!fight.setup(distance, mode)) {
			fight.cleanup();
			return true;
		}
		testLog("start " + fight.describe());
		return false;
	}
	if(fight.start < 0) {
		if(fight.attacking) {
			testLog("attack order after " + int(elapsed) + " s, " + fight.describe());
			fight.start = elapsed;
			return false;
		}
		if(elapsed > 60.0) {
			testFail("no attack order: " + fight.describe());
			fight.cleanup();
			return true;
		}
		return false;
	}
	if(fight.shotAt >= 0) {
		// The camera needs a moment to move
		if(elapsed < fight.shotAt + 3.0)
			return false;
		testScreenshot(shot);
		fight.cleanup();
		return true;
	}
	if(!fight.foe.valid || fight.distance <= fight.fleet.getEngagementRange()) {
		testLog("in range after " + int(elapsed) + " s, " + fight.describe());
		if(shot.length != 0 && fight.foe.valid) {
			gameSpeed = 1.0;
			testFocusCamera(fight.foe, 700.0);
			fight.shotAt = elapsed;
			return false;
		}
		fight.cleanup();
		return true;
	}
	if(elapsed > 400.0 || !fight.fleet.valid) {
		testFail("did not come into range: " + fight.describe());
		fight.cleanup();
		return true;
	}
	return false;
}

// The fleet must stay idle
bool staysIdle(Fight@ fight, double elapsed, double distance, AutoMode mode) {
	if(fight.fleet is null) {
		if(!fight.setup(distance, mode)) {
			fight.cleanup();
			return true;
		}
		return false;
	}
	if(fight.attacking)
		testFail("the fleet attacked: " + fight.describe());
	else if(elapsed < 60.0)
		return false;
	// The result says nothing if the fleet could not see the Remnants
	testCheck(fight.foe.valid && fight.foe.isVisibleTo(playerEmpire), "the Remnants are visible");
	testLog("end " + fight.describe());
	fight.cleanup();
	return true;
}

Fight inSystem, nearby, farNearby, hold, scoutFight, rangeFight;

bool test_system_stance_attacks_distant_remnants(double elapsed) {
	return attacksAlone(inSystem, elapsed, 1900.0, AM_RegionBound, "engage_system_remnants");
}

bool test_nearby_stance_attacks_close_remnants(double elapsed) {
	return attacksAlone(nearby, elapsed, 950.0, AM_AreaBound, "");
}

bool test_nearby_stance_ignores_distant_remnants(double elapsed) {
	return staysIdle(farNearby, elapsed, 1900.0, AM_AreaBound);
}

bool test_hold_position_ignores_remnants(double elapsed) {
	return staysIdle(hold, elapsed, 950.0, AM_HoldPosition);
}

// The Scout has a weapon, but a new one must not start a fight
bool test_new_scout_ignores_remnants(double elapsed) {
	if(scoutFight.fleet is null) {
		if(!scoutFight.setup(950.0, AM_HoldPosition, scout=true)) {
			scoutFight.cleanup();
			return true;
		}
		testCheck(scoutFight.fleet.blueprint.design.hasTag(ST_Weapon), "the Scout has a weapon");
		return false;
	}
	return staysIdle(scoutFight, elapsed, 950.0, AM_HoldPosition);
}

// Combat fleets keep "Engage Enemies in System" as the stance of a new ship
void test_new_combat_fleet_engages_in_system() {
	Planet@ home = playerEmpire.Homeworld;
	const Design@ dsg = findDesign(playerEmpire);
	testCheck(home !is null && dsg !is null, "player has a planet and a design");
	if(home is null || dsg is null)
		return;
	Ship@ ship = createShip(home.position + vec3d(home.radius + 100.0, 0, 0), dsg, playerEmpire, free=true);
	testCheck(ship.getAutoMode() == AM_RegionBound, "stance of a new " + dsg.name + ": " + ship.getAutoMode());
	ship.destroy();
}

double changedAt = -1;

// Start in the furthest weapon range, then choose the closest range during the attack
bool test_range_change_during_attack(double elapsed) {
	Fight@ fight = rangeFight;
	if(fight.fleet is null) {
		if(!fight.setup(1500.0, AM_HoldPosition)) {
			fight.cleanup();
			return true;
		}
		return false;
	}
	if(fight.start < 0) {
		if(elapsed < 3.0)
			return false;
		fight.fleet.setEngageType(ER_FlagshipMax);
		fight.fleet.addAttackOrder(fight.foe, false);
		fight.start = elapsed;
		return false;
	}
	if(!fight.fleet.valid || !fight.foe.valid || elapsed > 400.0) {
		testFail("the fleet did not move to the new range: " + fight.describe());
		fight.cleanup();
		return true;
	}
	if(changedAt < 0) {
		if(fight.distance > fight.fleet.getEngagementRange() || fight.fleet.velocity.length > 1.0)
			return false;
		testLog("stopped at the furthest range, " + fight.describe());
		testCheck(fight.distance > fight.fleet.minEngagementRange, "the fleet stopped outside its closest range " + int(fight.fleet.minEngagementRange) + ", " + fight.describe());
		fight.fleet.setEngageType(ER_FlagshipMin);
		changedAt = elapsed;
		return false;
	}
	if(fight.distance > fight.fleet.minEngagementRange)
		return false;
	testLog("moved to the closest range after " + int(elapsed - changedAt) + " s, " + fight.describe());
	testCheck(fight.attacking, "the same attack goes on");
	fight.cleanup();
	return true;
}
