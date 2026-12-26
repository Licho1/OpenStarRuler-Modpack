// Attack choice
// -------------
// Rates an attack on an enemy system: how many of our fleets go, and what we win or lose with it.
// Counts the enemy fleets that can come to help before we have the planet, and the fleets that can take it back later.
// Works only with plain values. War.as collects them, Bench/harness tests the choice.
//
// Strength is sqrt(HP * DPS) here, so the strengths of several fleets can be added.
//

import empire_ai.weasel.CombatRules;
import empire_ai.weasel.BattleJudge;

//An enemy fleet that is not in the system that we want to attack
final class EnemyGroup {
	double strength = 0;
	//Flight time to the system from the place where we saw it last, and how long ago that was (in seconds)
	double travel = 0;
	double age = 0;
};

final class AttackTarget {
	//What stays in the system: fleets, stations and planets
	double defence = 0;
	array<EnemyGroup@> others;
	//What the planets that we can take are worth, and how long one capture takes (in seconds)
	double value = 0;
	double captureTime = 0;
	//What the enemy loses when we take them, also when it takes them back later
	double loss = 0;
	//Whether we are strong enough for a war of conquest, and whether we may raid now
	bool conquest = true;
	bool raidAllowed = true;
	//Supplies that all fleets together need for one capture
	double supply = 0;
};

//Why the best try was not good enough
enum AttackStop {
	AS_Supplies,
	AS_Chance,
	//Only a raid is possible, and we must not raid this planet now or not with so many fleets
	AS_Raid,
	AS_Score,
};

final class AttackPlan {
	//How many of the fleets take part, in the order of their arrival. 0: do not attack
	uint count = 0;
	double score = 0;
	double strength = 0;
	//When the group is there, and when it has the planet (in seconds from now)
	double arrival = 0;
	double done = 0;
	//Enemy strength that we have to expect until then, and how likely we keep the planet
	double theirs = 0;
	double keep = 0;
	//What the attack is worth with this chance
	double worth = 0;
	bool raid = false;
	//Without a plan: what stopped us, and the best chance to win that we had
	uint stop = AS_Supplies;
	double chance = 0;
};

//How much an enemy fleet counts that we do not see now. It can be near, but it can also be anywhere else.
double unseenPart(const CombatRules& rules, double age) {
	return max(1.0 - age / rules.unseenFleetTime, rules.unseenFleetPart);
}

//Strength of the enemy fleets that can be there before this time. They start when they see that our fleets come.
double helpUntil(const CombatRules& rules, const AttackTarget& target, double arrival, double time) {
	double start = max(arrival - rules.attackWarning, 0.0);
	double total = 0;
	for(uint i = 0, cnt = target.others.length; i < cnt; ++i) {
		auto@ group = target.others[i];
		//A fleet that we do not see can be on the way already
		if(start + max(group.travel - group.age, 0.0) < time)
			total += group.strength * unseenPart(rules, group.age);
	}
	return total;
}

//The fleets have to be sorted by arrival. total: strength of all our combat fleets, also of those that are not ready.
//away: the part of it that already takes part in other attacks
AttackPlan@ planAttack(const CombatRules& rules, const array<FightOption@>& fleets, const AttackTarget& target, double total = 0, double away = 0) {
	AttackPlan best;
	double all = 0;
	for(uint i = 0, cnt = fleets.length; i < cnt; ++i)
		all += fleets[i].strength;
	all = max(all, total);

	double strength = 0, cost = 0, supply = 0, firstEntry = INFINITY, lastEntry = 0;
	for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
		strength += fleets[i].strength;
		cost += fleets[i].cost;
		supply += fleets[i].supply;
		firstEntry = min(firstEntry, fleets[i].entry);
		if(supply < target.supply) {
			lastEntry = max(lastEntry, fleets[i].entry);
			continue;
		}
		lastEntry = max(lastEntry, fleets[i].entry);
		double arrival = fleets[i].arrival;
		if(lastEntry - firstEntry > rules.gatherSpread)
			arrival += rules.gatherApproach;
		double done = arrival + target.captureTime;

		double theirs = target.defence + helpUntil(rules, target, arrival, done + rules.attackMargin);
		double chance = winChance(rules, strength, theirs);
		best.chance = max(best.chance, chance);
		best.stop = max(best.stop, uint(AS_Chance));
		if(chance < rules.attackMinChance)
			continue;
		//All their fleets can come later and take the planet back
		double left = strength * (1.0 - expectedLoss(rules, strength, theirs));
		double keep = winChance(rules, left, helpUntil(rules, target, arrival, INFINITY));
		bool raid = !target.conquest || keep < rules.raidKeep;
		if(raid && (!target.raidAllowed || target.loss < rules.raidMinLoss || strength + away > all * rules.raidFleetPart + 0.001)) {
			best.stop = max(best.stop, uint(AS_Raid));
			continue;
		}
		//In a raid only the damage counts, not that we own the planet for a while
		double least = (raid ? min(target.loss, target.value) : target.value) * rules.raidValueFactor;
		double worth = least + (target.value - least) * keep;
		double score = fightScore(rules, strength, theirs, worth, cost)
			- cost * (rules.fleetUseCost + rules.fleetTimeCost * done / 60.0);
		best.stop = max(best.stop, uint(AS_Score));
		if(score > best.score) {
			best.count = i + 1;
			best.score = score;
			best.strength = strength;
			best.arrival = arrival;
			best.done = done;
			best.theirs = theirs;
			best.keep = keep;
			best.worth = worth;
			best.raid = raid;
		}
	}
	return best;
}

//Picks one of the plans. Good ones are likely, so that the AI does not always do the same. -1: none is worth it
int pickAttack(const CombatRules& rules, const array<AttackPlan@>& plans) {
	int best = -1;
	double bestScore = 0;
	for(uint i = 0, cnt = plans.length; i < cnt; ++i) {
		if(plans[i].count == 0)
			continue;
		double score = plans[i].score * randomd(1.0 - rules.attackSpread, 1.0);
		if(score > bestScore) {
			best = i;
			bestScore = score;
		}
	}
	return best;
}
