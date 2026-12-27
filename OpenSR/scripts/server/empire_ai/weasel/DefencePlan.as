// Defence plan
// ------------
// Decides where an AI empire builds an outpost or a Defense Platform before an enemy comes, and which of the two. A few defences at valuable
// planets make the empire more interesting to attack. They are not worth their money (see Bench/harness/README.md), so there are few of them.
// Works only with plain values. DefenceBuilder.as collects them, Bench/harness tests the choice.
//

import empire_ai.weasel.CombatRules;

enum DefenceKind {
	DK_None,
	DK_Platform,
	DK_Outpost,
};

//The best planet that we have in a system
final class DefencePlace {
	double value = 0;
	bool home = false;
	//How many jumps away we have seen another empire: 1, 2, or 0 when nobody is that near. war: we are at war with one of them
	uint border = 0;
	bool war = false;
	//An enemy attacked the system in the last time
	bool attacked = false;
	//What stands in the system already or is under construction, for whatever reason
	uint platforms = 0;
	uint outposts = 0;
};

final class DefenceMeans {
	//What we can spend without taking it from ships or colonies, and the upkeep of our fleets and of our defences at valuable planets
	double money = 0;
	double fleetUpkeep = 0;
	//Price and upkeep. A price of 0: we cannot build it
	double platformCost = 0, platformUpkeep = 0;
	double outpostCost = 0, outpostUpkeep = 0;
};

final class DefenceChoice {
	int place = -1;
	uint kind = DK_None;
};

//How likely an enemy comes to this place, compared with others (0: we do not defend it)
double placeDanger(const CombatRules& rules, const DefencePlace& place) {
	double danger = place.home ? rules.defenceHomeDanger : 0.0;
	if(place.border == 1)
		danger = max(danger, 1.0);
	else if(place.border == 2)
		danger = max(danger, rules.defenceFarDanger);
	if(place.border != 0 && place.war)
		danger *= rules.defenceWarFactor;
	if(place.attacked)
		danger += rules.defenceAttackedDanger;
	return danger;
}

bool isDefencePlace(const CombatRules& rules, const DefencePlace& place) {
	return (place.home || place.value >= rules.defenceMinValue) && placeDanger(rules, place) > 0;
}

//One of the allowed defences is always a platform, when more than one is allowed
uint mostOutposts(const CombatRules& rules) {
	return max(rules.defenceMost, uint(2)) - 1;
}

//How many of the allowed defences we have. Outposts that we built for our territory count when they stand at such a place, but they
//leave room for a platform.
uint countDefences(const CombatRules& rules, const array<DefencePlace@>& places, uint& platforms, uint& outposts) {
	platforms = 0;
	outposts = 0;
	for(uint i = 0, cnt = places.length; i < cnt; ++i) {
		//We have paid for every platform, also when its planet is not in danger any more
		platforms += places[i].platforms;
		if(places[i].platforms == 0 && places[i].outposts != 0 && isDefencePlace(rules, places[i]))
			outposts += 1;
	}
	return platforms + min(outposts, mostOutposts(rules));
}

//dice: a random number from 0 to 1
DefenceChoice@ planDefence(const CombatRules& rules, const array<DefencePlace@>& places, const DefenceMeans& means, double dice) {
	DefenceChoice choice;
	uint platforms = 0, outposts = 0;
	uint count = countDefences(rules, places, platforms, outposts);
	if(count >= rules.defenceMost)
		return choice;

	double upkeep = double(platforms) * means.platformUpkeep + double(count - platforms) * means.outpostUpkeep;
	double limit = means.fleetUpkeep * (count == 0 ? rules.defenceFirstPart : rules.defencePart);
	bool platform = means.platformCost > 0 && upkeep + means.platformUpkeep <= limit && means.platformCost * rules.defenceSpareMoney <= means.money;
	bool outpost = means.outpostCost > 0 && outposts < mostOutposts(rules) && upkeep + means.outpostUpkeep <= limit && means.outpostCost * rules.defenceSpareMoney <= means.money;
	if(!platform && !outpost)
		return choice;

	double best = 0;
	for(uint i = 0, cnt = places.length; i < cnt; ++i) {
		auto@ place = places[i];
		if(place.platforms + place.outposts != 0 || !isDefencePlace(rules, place))
			continue;
		double score = max(place.value, rules.defenceMinValue) * placeDanger(rules, place);
		if(score > best) {
			best = score;
			choice.place = i;
		}
	}
	if(choice.place < 0)
		return choice;

	//The kind that we have less of, so that a player meets both
	bool wantPlatform = platforms == outposts ? dice < 0.5 : platforms < outposts;
	choice.kind = platform && (wantPlatform || !outpost) ? DK_Platform : DK_Outpost;
	return choice;
}
