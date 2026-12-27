// Attack planner
// --------------
// Collects what we know about the enemy systems and lets AttackChoice.as decide which one we attack, and with which fleets.
// Uses only what a player can know too: fleets where we saw them last, systems that we have seen, and the last level and owner
// of a planet that we saw. Known limit: whether a planet is protected is also known when we do not see it.
//

import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.Intelligence;
import empire_ai.weasel.Systems;
import empire_ai.weasel.PlanetValue;
import empire_ai.weasel.AttackChoice;

import planet_levels;

//The loyalty of a planet. Out of sight it is the usual one for the level that we saw last.
int seenBaseLoyalty(Empire& emp, Planet& pl) {
	if(pl.isVisibleTo(emp))
		return pl.baseLoyalty;
	return getPlanetLevel(pl, pl.visibleLevelToEmp(emp)).baseLoyalty;
}

int seenLoyaltyFacing(Empire& emp, Planet& pl) {
	if(pl.isVisibleTo(emp))
		return pl.getLoyaltyFacing(emp);
	return seenBaseLoyalty(emp, pl);
}

//What the enemy loses with a planet, as money that we would pay for it
double enemyPlanetLoss(AI& ai, Planet& pl) {
	return levelIncome(pl, pl.visibleLevelToEmp(ai.empire)) * ai.behavior.planetValueCycles * ai.behavior.combat.enemyLossWeight;
}

//What an enemy planet is worth to us: we win it and they lose it
double enemyPlanetValue(AI& ai, Planet& pl) {
	return ai.behavior.attackPlanetValue + levelIncome(pl, pl.visibleLevelToEmp(ai.empire)) * ai.behavior.planetValueCycles + enemyPlanetLoss(ai, pl);
}

//How long a capture takes from the start to the end
double captureSeconds(Empire& owner, int loyalty) {
	return config::SIEGE_LOYALTY_TIME * max(ceil(double(loyalty) / 10.0), 1.0) * owner.CaptureTimeDifficulty;
}

double captureSeconds(Planet& pl) {
	return captureSeconds(pl.owner, pl.baseLoyalty);
}

//The enemy fleets that we know, with their flight time to this system
void addEnemyGroups(AI& ai, Intelligence& intelligence, Region@ region, array<EnemyGroup@>& groups, bool inside = true) {
	for(uint i = 0, cnt = intelligence.intel.length; i < cnt; ++i) {
		auto@ intel = intelligence.intel[i];
		if(intel is null || !ai.empire.isHostile(intel.empire))
			continue;
		for(uint n = 0, ncnt = intel.fleets.length; n < ncnt; ++n) {
			auto@ fleet = intel.fleets[n];
			if(!fleet.known || fleet.seenStrength < 100.0 || (!inside && fleet.seenRegion is region))
				continue;
			EnemyGroup group;
			group.strength = sqrt(fleet.seenStrength);
			group.age = fleet.visible ? 0.0 : gameTime - fleet.lastSeen;
			double accel = ai.behavior.usualFleetAccel;
			if(fleet.visible && fleet.obj.valid && fleet.obj.maxAcceleration > 0.0001)
				accel = fleet.obj.maxAcceleration;
			group.travel = 2.0 * sqrt(fleet.seenPosition.distanceTo(region.position) / accel);
			groups.insertLast(group);
		}
	}
}

final class PlannedAttack {
	SystemAI@ system;
	Empire@ empire;
	AttackTarget target;
	AttackPlan@ plan;
	//The fleets of the plan are the first ones
	array<FightOption@> options;
	array<FleetAI@> fleets;

	//Supplies of the first fleets
	double suppliesOf(uint count) {
		double supplies = 0;
		for(uint i = 0, cnt = min(count, options.length); i < cnt; ++i)
			supplies += options[i].supply;
		return supplies;
	}
};

final class AttackPlanner {
	array<PlannedAttack@> attacks;

	void clear() {
		attacks.length = 0;
	}

	//Returns null when there is nothing that we can take
	PlannedAttack@ add(AI& ai, Intelligence& intelligence, SystemAI@ sys, double defence, bool shared, bool conquest, bool raidAllowed) {
		for(uint i = 0, cnt = attacks.length; i < cnt; ++i) {
			if(attacks[i].system is sys)
				return null;
		}
		Planet@ goal;
		Empire@ owner;
		double best = 0, all = 0;
		for(uint i = 0, cnt = sys.planets.length; i < cnt; ++i) {
			Planet@ pl = sys.planets[i];
			Empire@ seenOwner = pl.visibleOwnerToEmp(ai.empire);
			if(!ai.empire.isHostile(seenOwner) || pl.isProtected(ai.empire))
				continue;
			double value = enemyPlanetValue(ai, pl);
			all += value;
			if(value > best) {
				best = value;
				@goal = pl;
				@owner = seenOwner;
			}
		}
		if(goal is null)
			return null;

		PlannedAttack atk;
		@atk.system = sys;
		@atk.empire = owner;
		atk.target.conquest = conquest;
		atk.target.raidAllowed = raidAllowed;
		atk.target.loss = enemyPlanetLoss(ai, goal);
		//The other planets take more time
		atk.target.value = best + (all - best) * 0.5;
		if(shared)
			atk.target.value *= ai.behavior.sharedSystemFactor;
		atk.target.captureTime = captureSeconds(owner, seenBaseLoyalty(ai.empire, goal));
		atk.target.supply = config::SIEGE_LOYALTY_SUPPLY_COST * seenLoyaltyFacing(ai.empire, goal)
			* ai.empire.CaptureSupplyFactor * owner.CaptureSupplyDifficulty * ai.behavior.attackSupplyEstimate;
		atk.target.defence = defence;

		//Fleets in the system belong to its defence
		addEnemyGroups(ai, intelligence, sys.obj, atk.target.others, inside=false);
		attacks.insertLast(atk);
		return atk;
	}

	bool get_anyRaid() {
		for(uint i = 0, cnt = attacks.length; i < cnt; ++i) {
			if(attacks[i].plan !is null && attacks[i].plan.count != 0 && attacks[i].plan.raid)
				return true;
		}
		return false;
	}

	//total: strength of all our combat fleets, away: the part of it that already attacks
	PlannedAttack@ choose(const CombatRules& rules, double total, double away) {
		array<AttackPlan@> plans;
		for(uint i = 0, cnt = attacks.length; i < cnt; ++i) {
			attacks[i].options.sortAsc();
			@attacks[i].plan = planAttack(rules, attacks[i].options, attacks[i].target, total, away);
			plans.insertLast(attacks[i].plan);
		}
		int best = pickAttack(rules, plans);
		if(best < 0)
			return null;
		return attacks[best];
	}
};
