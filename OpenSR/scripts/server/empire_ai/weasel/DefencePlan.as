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
	//Part of the value that lies at the planet where we would put a station. A station does not reach the other planets.
	double cover = 1;
	//Seconds until a planet falls when nobody defends it (from the arrival of the enemy)
	double fall = 90;
};

//A station design that is ready to build
final class StationKind {
	int size = 0;
	double strength = 0;
	double cost = 0;
	double labor = 0;
	double upkeep = 0;
};

//What we can spend now
final class DefenceMeans {
	double money = 0;
	double upkeep = 0;
	//Labor per second of the best free factory, and what it has stored
	double laborIncome = 0;
	double laborStored = 0;
	double laborStorage = 0;
	//The designs that we have, the smallest first
	array<StationKind@> kinds;
	//Average strength of one of our fleets
	double fleetStrength = 0;
};

final class DefenceChoice {
	int site = -1;
	StationKind@ kind;
	double score = 0;
	double buildTime = 0;
};

//Labor that a factory takes from its store in one second. The game empties a full store in one minute.
double storeRate(const CombatRules& rules, const DefenceMeans& means) {
	return max(means.laborStored, means.laborStorage) / rules.laborStoreTime;
}

//Seconds that a free factory needs for this labor, with the same rules as for a player
double laborTime(const CombatRules& rules, const DefenceMeans& means, double labor) {
	double rate = storeRate(rules, means);
	if(rate <= 0)
		return labor / means.laborIncome;
	double full = means.laborStored / rate, fast = full * (rate + means.laborIncome);
	if(labor <= fast)
		return labor / (rate + means.laborIncome);
	return full + (labor - fast) / means.laborIncome;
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
	double hold = holdTime(rules, defence, site.attack);
	//The planet falls before our fleets are here
	if(site.help <= 0 || alone > hold + site.fall)
		return holdChance(rules, defence, site.attack) * site.value + attackDamage(rules, defence, site.attack);
	if(hold < alone) {
		//The enemy destroys it before our fleets are here, and they fight against the rest
		double rest = sqrt(sqr(site.attack) - sqr(defence));
		return holdChance(rules, site.help, rest) * site.value + attackDamage(rules, site.help, rest)
			+ (site.attack - rest) * rules.fleetStrengthCost * rules.enemyLossWeight
			- expectedLoss(rules, site.help, rest) * site.help * rules.fleetStrengthCost;
	}
	return holdChance(rules, all, site.attack) * site.value + attackDamage(rules, all, site.attack)
		- expectedLoss(rules, all, site.attack) * site.help * rules.fleetStrengthCost;
}

//Money that a station of this strength saves, minus what it costs
double stationScore(const CombatRules& rules, const DefenceSite& site, double strength, double cost, double upkeep, double time = 0) {
	double alone = timeAlone(site, time);
	DefenceSite part = site;
	part.value = site.value * site.cover;
	double gain = defenceWorth(rules, part, site.defence + strength, alone) - defenceWorth(rules, part, site.defence, alone);
	return site.danger * gain - cost - upkeep * rules.stationCycles;
}

//Picks the site where one more station is worth the most. margin: how much more than its price it has to bring, as a part of the price
DefenceChoice@ planStation(const CombatRules& rules, const array<DefenceSite@>& sites, const DefenceMeans& means, double margin = 0) {
	DefenceChoice best;
	if(means.laborIncome <= 0)
		return best;
	for(uint i = 0, cnt = sites.length; i < cnt; ++i) {
		auto@ site = sites[i];
		if(site.stations >= rules.stationsPerSystem || site.value <= 0 || site.danger <= 0)
			continue;
		for(uint k = 0, kcnt = means.kinds.length; k < kcnt; ++k) {
			auto@ kind = means.kinds[k];
			//Every empire may build the ready-made one
			if(kind.size > rules.stationAheadSize && kind.strength > means.fleetStrength * rules.stationMaxFleets)
				continue;
			if(kind.cost > means.money || kind.upkeep > means.upkeep)
				continue;
			double time = laborTime(rules, means, kind.labor * site.laborFactor);
			if(time + rules.stationStartTime > min(site.deadline, rules.stationMaxTime))
				continue;
			double strength = kind.strength;
			if(time + rules.stationStartTime > site.enemyIn) {
				//Enemy fleets that are here shoot at the building site. Only a very fast one is finished, with damage.
				if(time > rules.stationUnderFireTime)
					continue;
				strength *= rules.stationUnderFirePart;
			}
			double score = stationScore(rules, site, strength, kind.cost, kind.upkeep, time + rules.stationStartTime);
			if(score > best.score && score > kind.cost * margin) {
				best.site = i;
				@best.kind = kind;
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
	array<DefenceSite@> empty;
	array<uint> emptyIndex;
	for(uint i = 0, cnt = sites.length; i < cnt; ++i) {
		//More than one station only in a battle
		if(sites[i].stations > 0)
			continue;
		empty.insertLast(sites[i]);
		emptyIndex.insertLast(i);
		if(sites[i].exposed) {
			exposed.insertLast(sites[i]);
			index.insertLast(i);
		}
	}
	//A small station is only good for a battle, because it is ready sooner
	DefenceMeans large = means;
	large.kinds.length = 0;
	for(uint i = 0, cnt = means.kinds.length; i < cnt; ++i) {
		if(means.kinds[i].size >= rules.stationAheadSize)
			large.kinds.insertLast(means.kinds[i]);
	}
	DefenceMeans spare = large;
	spare.money = means.money * rules.stationSpareMoney;
	auto@ choice = planStation(rules, exposed, spare, rules.stationExposedMargin);
	if(choice.site >= 0) {
		choice.site = index[choice.site];
		return choice;
	}
	@choice = planStation(rules, empty, large, rules.stationAheadMargin);
	if(choice.site >= 0)
		choice.site = emptyIndex[choice.site];
	return choice;
}
