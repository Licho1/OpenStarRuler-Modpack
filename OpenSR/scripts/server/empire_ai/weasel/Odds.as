// Odds
// ----
// Decides whether a fight is worth its price, and with which fleets. Fleet strength is HP * DPS, so the strength of a
// group is the square of the sum of the roots. A group that wins against a weaker one keeps sqrt(1 - weak/strong) of itself.
//

import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.Fleets;

//Money that we paid for a fleet with its support ships
double fleetCost(FleetAI& fleet) {
	Ship@ ship = cast<Ship>(fleet.obj);
	if(ship is null)
		return 0;
	double cost = ship.blueprint.design.total(HV_BuildCost);
	for(uint i = 0, cnt = ship.supportCount; i < cnt; ++i) {
		Ship@ support = cast<Ship>(ship.supportShip[i]);
		if(support !is null)
			cost += support.blueprint.design.total(HV_BuildCost);
	}
	return cost;
}

double winChance(double ours, double theirs) {
	if(theirs <= 0)
		return 1.0;
	if(ours <= 0)
		return 0.0;
	return 1.0 / (1.0 + pow(theirs / ours, 3.0));
}

//Part of the group that is lost
double expectedLoss(double ours, double theirs) {
	if(theirs <= 0)
		return 0.0;
	if(ours <= theirs)
		return 1.0;
	return 1.0 - sqrt(1.0 - theirs / ours);
}

//Money that we win (or lose, below 0) with a fight for something of this value
double fightScore(AI& ai, double ours, double theirs, double value, double ourCost, double theirCost) {
	return winChance(ours, theirs) * value
		+ expectedLoss(theirs, ours) * theirCost * ai.behavior.enemyLossWeight
		- expectedLoss(ours, theirs) * ourCost;
}

final class Candidate {
	FleetAI@ fleet;
	double arrival = 0;
	double strength = 0;
	double cost = 0;

	int opCmp(const Candidate@ other) const {
		if(arrival < other.arrival)
			return -1;
		if(arrival > other.arrival)
			return 1;
		return 0;
	}
};

final class FightPlan {
	//How many of the fleets take part, in the order of their arrival. 0: do not fight
	uint count = 0;
	double score = 0;
	double strength = 0;
	double arrival = 0;
	//Whether they arrive so far apart that they have to gather first
	bool gather = false;
};

//The fleets have to be sorted by arrival. The value counts fully only for a group that arrives before the deadline.
FightPlan@ planFight(AI& ai, array<Candidate@>& fleets, double theirs, double value, double deadline, bool mustFight) {
	FightPlan best;
	double root = 0, cost = 0;
	best.score = mustFight ? -INFINITY : 0.0;
	for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
		root += sqrt(max(fleets[i].strength, 0.0));
		cost += fleets[i].cost;
		double theirCost = root > 0 ? cost / root * sqrt(theirs) : 0.0;
		double arrival = fleets[i].arrival;
		bool gather = arrival - fleets[0].arrival > ai.behavior.gatherSpread;
		double worth = value;
		if(arrival + (gather ? ai.behavior.gatherExtraTime : 0.0) > deadline)
			worth *= ai.behavior.retakeValueFactor;
		double score = fightScore(ai, root * root, theirs, worth, cost, theirCost);
		//A fleet that we do not need stays free for other tasks
		score -= cost * ai.behavior.fleetUseCost;
		if(score > best.score) {
			best.count = i + 1;
			best.score = score;
			best.strength = root * root;
			best.arrival = arrival;
			best.gather = gather;
		}
	}
	return best;
}
