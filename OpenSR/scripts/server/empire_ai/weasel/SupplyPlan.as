// Supply plan
// -----------
// Decides which planets get the free support ships that the empire makes from its defense income, and when the reserve is sent.
// A planet with a support ship loses no loyalty in a siege, and a planet that gets new ones all the time can hold until help comes.
// Works only with plain values. DefenceSupply.as collects them, Bench/harness tests the choice.
//
// Strength is sqrt(HP * DPS) here, like in BattleJudge.as.
//

import empire_ai.weasel.CombatRules;

final class SuppliedPlanet {
	double value = 0;
	bool home = false;
	//Whether an enemy attacks it or flies to it, and we have had the time to react
	bool attacked = false;
	//How likely an attack is while nobody attacks (0 to 1)
	double danger = 0;
	//Enemies that are here or on the way, how many seconds are left until they are here, and our fleets that come or are here
	double theirs = 0;
	double enemyIn = 0;
	double help = 0;
	//Size of the support ships that still fit in, and how many it has
	int room = 0;
	uint supports = 0;
	//A besieged planet without support ships gets none, except from the reserve
	bool open = true;
};

//Labor per minute that replaces the support ships that these enemies shoot
double supplyNeed(const CombatRules& rules, double theirs) {
	return max(theirs * rules.supplyPerStrength, rules.supplyMinNeed);
}

//Whether the planet can hold with this income, or until our fleets are there
bool canHold(const CombatRules& rules, const SuppliedPlanet& planet, double income) {
	return planet.home || planet.help > 0 || income >= supplyNeed(rules, planet.theirs) * rules.supplyLeastPart;
}

//Returns the planets that get the support ships now, the most important one first. income: labor per minute
//fleetsWait: our fleets still have room for support ships. Without a choice from us the ships go to the capital, and fleets there take them.
array<uint>@ planSupply(const CombatRules& rules, const array<SuppliedPlanet@>& planets, double income, bool fleetsWait = false) {
	array<uint> chosen;
	array<double> scores;
	bool anyAttacked = false;
	for(uint i = 0, cnt = planets.length; i < cnt; ++i) {
		auto@ planet = planets[i];
		if(planet.attacked && planet.open && canHold(rules, planet, income))
			anyAttacked = true;
	}
	if(!anyAttacked && (rules.supplyAhead == 0 || fleetsWait))
		return chosen;
	for(uint i = 0, cnt = planets.length; i < cnt; ++i) {
		auto@ planet = planets[i];
		double score = planet.value + (planet.home ? rules.supplyHomeValue : 0.0);
		if(!planet.open)
			continue;
		if(anyAttacked) {
			if(!planet.attacked || !canHold(rules, planet, income))
				continue;
			//A full planet leaves the ships to the next one, so all planets of an attacked system fill up
			if(planet.room <= 0)
				continue;
		}
		else {
			//In peace only planets that are not full
			if(planet.room < rules.supplyMinRoom)
				continue;
			score *= planet.danger;
		}
		if(score <= 0)
			continue;
		uint at = 0;
		while(at < scores.length && scores[at] >= score)
			++at;
		chosen.insertAt(at, i);
		scores.insertAt(at, score);
	}

	//The ships go to all chosen planets in equal parts, so a few get enough and not all of them too little
	double left = income;
	for(uint i = 0; i < chosen.length; ++i) {
		double need = anyAttacked ? supplyNeed(rules, planets[chosen[i]].theirs) : 0.0;
		if(i != 0 && (left < need * rules.supplyLeastPart || (!anyAttacked && i >= rules.supplyAhead))) {
			chosen.length = i;
			break;
		}
		left -= need;
	}
	return chosen;
}

//The planet that gets the whole reserve now, or -1
int planReserve(const CombatRules& rules, const array<SuppliedPlanet@>& planets, double income) {
	int best = -1;
	double bestScore = 0;
	for(uint i = 0, cnt = planets.length; i < cnt; ++i) {
		auto@ planet = planets[i];
		if(!planet.attacked || planet.theirs <= 0 || planet.enemyIn > rules.reserveLead || planet.supports > rules.reserveSupports)
			continue;
		if(planet.value < rules.reserveMinValue && !planet.home)
			continue;
		if(!canHold(rules, planet, income))
			continue;
		double score = planet.value + (planet.home ? rules.supplyHomeValue : 0.0);
		if(score > bestScore) {
			bestScore = score;
			best = i;
		}
	}
	return best;
}
