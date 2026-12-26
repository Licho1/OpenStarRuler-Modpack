// Defence plan
// ------------
// Decides where a defence station is worth its money, and how large it has to be.
// Works only with plain values. DefenceBuilder.as collects them, Bench/harness tests the choice.
//
// Strength is sqrt(HP * DPS) here, so the strengths of stations and fleets can be added.
//

import empire_ai.weasel.CombatRules;
import empire_ai.weasel.BattleJudge;

final class DefenceSite {
	//What the planets in the system are worth
	double value = 0;
	//How likely somebody attacks it in the time that we plan for (0 to 1). 1: the attack is here or on its way
	double danger = 0;
	//What already defends it, also stations that are not finished
	double defence = 0;
	uint stations = 0;
	//Strength of our fleets that usually come to help
	double help = 0;
	//Strength of a usual attack on it
	double attack = 0;
	//Seconds until a station has to be finished. INFINITY: no hurry
	double deadline = INFINITY;
	//Seconds until the enemy is here, and until our fleets fight here. INFINITY: nobody comes yet, and helpIn is the time that our
	//fleets need after the enemy has arrived
	double enemyIn = INFINITY;
	double helpIn = 0;
	//Next to an empire that may attack us, or attacked before
	bool exposed = false;
	//Extra labor for a system that is far away from the factory (1: none)
	double laborFactor = 1;
};

//What we can spend now
final class DefenceMeans {
	double money = 0;
	double upkeep = 0;
	//Labor per second of the best free factory, and what it has stored
	double laborIncome = 0;
	double laborStored = 0;
	//Average strength of one of our fleets
	double fleetStrength = 0;
};

final class DefenceChoice {
	int site = -1;
	int size = 0;
	double score = 0;
	double buildTime = 0;
};

double stationStrength(const CombatRules& rules, double size) {
	return size * rules.stationStrength;
}

double stationCost(const CombatRules& rules, double size) {
	return size * rules.stationCost;
}

double stationUpkeep(const CombatRules& rules, double size) {
	return min(sqrt(size) * rules.stationUpkeep, rules.stationMaxUpkeep);
}

//Chance that this defence stops an attack. We do not know how strong the attack will be.
double holdChance(const CombatRules& rules, double defence, double attack) {
	return (winChance(rules, defence, attack * 0.5) + winChance(rules, defence, attack) + winChance(rules, defence, attack * 1.5)) / 3.0;
}

//What an attack costs the enemy in ships, as money
double attackDamage(const CombatRules& rules, double defence, double attack) {
	return expectedLoss(rules, attack, defence) * attack * rules.fleetStrengthCost * rules.enemyLossWeight;
}

//How long a defence holds out alone (in seconds). INFINITY: it wins
double holdTime(const CombatRules& rules, double defence, double attack) {
	if(defence >= attack)
		return INFINITY;
	double part = defence / attack;
	return rules.stationHoldTime * 0.5 * log((1.0 + part) / (1.0 - part));
}

//How long a defence that is finished after this time fights without our fleets (in seconds)
double timeAlone(const DefenceSite& site, double time) {
	if(site.enemyIn == INFINITY)
		return site.helpIn;
	return max(site.helpIn - max(time, site.enemyIn), 0.0);
}

//What this defence is worth in one attack: the planets that it saves and the enemy ships that it destroys, without our lost ships
double defenceWorth(const CombatRules& rules, const DefenceSite& site, double defence, double alone = 0) {
	double all = defence + site.help;
	if(site.help > 0 && defence < site.attack && holdTime(rules, defence, site.attack) < alone) {
		//The enemy destroys it before our fleets are here, and they fight against the rest
		double rest = sqrt(sqr(site.attack) - sqr(defence));
		return holdChance(rules, site.help, rest) * site.value + attackDamage(rules, site.help, rest)
			+ (site.attack - rest) * rules.fleetStrengthCost * rules.enemyLossWeight
			- expectedLoss(rules, site.help, rest) * site.help * rules.fleetStrengthCost;
	}
	return holdChance(rules, all, site.attack) * site.value + attackDamage(rules, all, site.attack)
		- expectedLoss(rules, all, site.attack) * site.help * rules.fleetStrengthCost;
}

//Money that a station of this size saves, minus what it costs
double stationScore(const CombatRules& rules, const DefenceSite& site, double size, double time = 0) {
	double alone = timeAlone(site, time);
	double gain = defenceWorth(rules, site, site.defence + stationStrength(rules, size), alone) - defenceWorth(rules, site, site.defence, alone);
	return site.danger * gain - stationCost(rules, size) - stationUpkeep(rules, size) * rules.stationCycles;
}

//Picks the site where one more station is worth the most. margin: how much more than its price it has to bring, as a part of the price
DefenceChoice@ planStation(const CombatRules& rules, const array<DefenceSite@>& sites, const DefenceMeans& means, double margin = 0) {
	DefenceChoice best;
	double largest = min(means.fleetStrength * rules.stationMaxFleets / rules.stationStrength, 512.0);
	for(uint i = 0, cnt = sites.length; i < cnt; ++i) {
		auto@ site = sites[i];
		if(site.stations >= rules.stationsPerSystem || site.value <= 0 || site.danger <= 0)
			continue;
		for(int size = 32; size <= int(largest); size += 32) {
			if(stationCost(rules, size) > means.money || stationUpkeep(rules, size) > means.upkeep)
				break;
			if(means.laborIncome <= 0)
				break;
			double time = max(size * rules.stationLabor * site.laborFactor - means.laborStored, 0.0) / means.laborIncome;
			if(time > min(site.deadline, rules.stationMaxTime))
				break;
			//Enemy fleets that are here destroy a station while we build it
			if(time + rules.stationStartTime > site.enemyIn)
				break;
			double score = stationScore(rules, site, size, time);
			if(score > best.score && score > stationCost(rules, size) * margin) {
				best.site = i;
				best.size = size;
				best.score = score;
				best.buildTime = time;
			}
		}
	}
	return best;
}

//The station that we build without an attack. Exposed systems come first, for the money that we can spare. The other systems have to
//be clearly worth it.
DefenceChoice@ planStationAhead(const CombatRules& rules, const array<DefenceSite@>& sites, const DefenceMeans& means) {
	array<DefenceSite@> exposed;
	array<uint> index;
	for(uint i = 0, cnt = sites.length; i < cnt; ++i) {
		if(sites[i].exposed) {
			exposed.insertLast(sites[i]);
			index.insertLast(i);
		}
	}
	DefenceMeans spare = means;
	spare.money = means.money * rules.stationSpareMoney;
	auto@ choice = planStation(rules, exposed, spare, rules.stationExposedMargin);
	if(choice.site >= 0) {
		choice.site = index[choice.site];
		return choice;
	}
	return planStation(rules, sites, means, rules.stationAheadMargin);
}
