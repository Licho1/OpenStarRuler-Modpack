// Battle judge
// ------------
// Decides about one battle: which fleets fight, whether they wait for each other, and when all of them leave.
// Works only with plain values. War.as collects them and gives the orders, Bench/harness tests the decisions.
//
// Strength is sqrt(HP * DPS) here, so the strengths of several fleets can be added.
//

import empire_ai.weasel.CombatRules;

//We do not react to a sudden event at once, but after a delay, like a human player who has to notice it first
final class Reaction {
	//Time when we may react, negative while nothing happens
	double due = -1;

	void save(SaveFile& file) {
		file << due;
	}

	void load(SaveFile& file) {
		file >> due;
	}

	//Call this regularly. Returns true when the event goes on and we have had the time to react to it.
	bool ready(const CombatRules& rules, bool happening) {
		if(!happening) {
			due = -1;
			return false;
		}
		if(due < 0)
			due = gameTime + rules.reactionDelay * randomd(1.0 - rules.reactionSpread, 1.0 + rules.reactionSpread);
		return gameTime >= due;
	}
};

double winChance(const CombatRules& rules, double ours, double theirs) {
	if(theirs <= 0)
		return 1.0;
	if(ours <= 0)
		return 0.0;
	return 1.0 / (1.0 + pow(theirs / ours, rules.winSharpness));
}

//Part of our group that is lost in a fight to the end
double expectedLoss(const CombatRules& rules, double ours, double theirs) {
	if(theirs <= 0)
		return 0.0;
	if(ours <= theirs)
		return 1.0;
	return 1.0 - pow(1.0 - pow(theirs / ours, rules.lossExponent), 1.0 / rules.lossExponent);
}

//Money that we win (or lose, below 0) with a fight for something of this value
double fightScore(const CombatRules& rules, double ours, double theirs, double value, double ourCost) {
	double theirCost = ours > 0 ? ourCost / ours * theirs : 0.0;
	return winChance(rules, ours, theirs) * value
		+ expectedLoss(rules, theirs, ours) * theirCost * rules.enemyLossWeight
		- expectedLoss(rules, ours, theirs) * ourCost;
}

final class FightOption {
	//Place of the fleet in the list of the caller
	uint index = 0;
	double arrival = 0;
	//When it reaches the edge of the system, where the enemy can already meet it
	double entry = 0;
	//The whole flight, also the part before the enemy arrives
	double flight = 0;
	//How many seconds later it stops a capture when the group gathers outside first. Negative: use CombatRules.gatherApproach
	double gatherExtra = -1;
	//The time with an FTL jump and what the jump costs. FlightPlan.as decides who jumps
	double jump = INFINITY;
	double jumpCost = 0;
	double strength = 0;
	double cost = 0;
	//Supplies on board, only for AttackChoice.as
	double supply = 0;
	//Whether the fleet is already in the battle, is in the system or enters it now, and shoots
	bool joined = false;
	bool here = false;
	bool fighting = false;

	int opCmp(const FightOption@ other) const {
		if(arrival < other.arrival)
			return -1;
		if(arrival > other.arrival)
			return 1;
		if(flight < other.flight)
			return -1;
		if(flight > other.flight)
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
FightPlan@ planFight(const CombatRules& rules, array<FightOption@>& fleets, double theirs, double value, double deadline, bool mustFight) {
	FightPlan best;
	double strength = 0, cost = 0, firstEntry = INFINITY, lastEntry = 0, extra = 0;
	best.score = mustFight ? -INFINITY : 0.0;
	for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
		strength += fleets[i].strength;
		cost += fleets[i].cost;
		double arrival = fleets[i].arrival;
		firstEntry = min(firstEntry, fleets[i].entry);
		lastEntry = max(lastEntry, fleets[i].entry);
		bool gather = lastEntry - firstEntry > rules.gatherSpread;
		extra = max(extra, fleets[i].gatherExtra < 0 ? rules.gatherApproach : fleets[i].gatherExtra);
		double worth = value;
		if(arrival + (gather ? extra : 0.0) > deadline)
			worth *= rules.retakeValueFactor;
		//A fleet that we do not need stays free for other tasks
		double score = fightScore(rules, strength, theirs, worth, cost) - cost * rules.fleetUseCost;
		if(score > best.score) {
			best.count = i + 1;
			best.score = score;
			best.strength = strength;
			best.arrival = arrival;
			best.gather = gather;
		}
	}
	return best;
}

//Score of a running fight that the first 'count' fleets join when they arrive. Both sides lose ships until then.
//Returns -INFINITY when one side is destroyed before they arrive. newCost: cost of the fleets that are not in the battle yet
double reinforcedScore(const CombatRules& rules, array<FightOption@>& fleets, uint count, double theirs, double value, double& newCost) {
	double ours = 0, all = 0, allCost = 0, time = 0;
	double alone = 0, aloneCost = 0;
	double enemy = theirs;
	newCost = 0;
	for(uint i = 0; i < count; ++i) {
		auto@ option = fleets[i];
		double wait = option.here ? 0.0 : option.arrival - time;
		while(wait > 0) {
			double step = min(wait, 5.0);
			double both = pow(ours + enemy, 2.0 - rules.lossExponent) * rules.lossSpeed * step;
			double ourLoss = both * pow(enemy, rules.lossExponent - 1.0);
			enemy -= both * pow(ours, rules.lossExponent - 1.0);
			ours -= ourLoss;
			wait -= step;
			time += step;
			if(ours <= 0 || enemy <= 0)
				return -INFINITY;
		}
		if(option.here) {
			alone += option.strength;
			aloneCost += option.cost;
		}
		ours += option.strength;
		all += option.strength;
		allCost += option.cost;
		if(!option.joined)
			newCost += option.cost;
	}
	double moneyPerStrength = allCost / all;
	double together = fightScore(rules, ours, enemy, value, ours * moneyPerStrength)
		+ ((theirs - enemy) * rules.enemyLossWeight - (all - ours)) * moneyPerStrength - newCost * rules.fleetUseCost;
	//The more ships are gone by then, the more the fight is already decided
	double decided = min((all - ours) / alone, 1.0);
	return together * (1.0 - decided) + fightScore(rules, alone, theirs, value, aloneCost) * decided;
}

enum BattleDecision {
	//Go on as before
	BD_Stay,
	//The fleets of the plan fly in and fight
	BD_Fight,
	//The fleets of the plan gather outside first, fleets that are inside leave
	BD_Gather,
	//All fleets leave, the battle is given up
	BD_Withdraw,
};

final class BattleJudge {
	//The fight goes wrong
	Reaction losing;
	FightPlan@ plan;
	//What the caller can log
	double here = 0;
	double hereScore = 0;

	void save(SaveFile& file) {
		losing.save(file);
	}

	void load(SaveFile& file) {
		losing.load(file);
	}

	//options: our fleets in the battle and the free fleets. They get sorted by arrival, the plan uses the first plan.count of them.
	uint decide(const CombatRules& rules, array<FightOption@>& options, double theirs, double value, double deadline, bool mustFight, bool isAttack) {
		here = 0;
		hereScore = 0;
		double hereCost = 0;
		bool fighting = false;
		for(uint i = 0, cnt = options.length; i < cnt; ++i) {
			auto@ option = options[i];
			//Fleets that enter together do not arrive at the same second
			if(option.joined && (option.here || option.arrival < rules.gatherSpread * 2.0)) {
				option.here = true;
				option.arrival = 0;
				option.entry = 0;
				here += option.strength;
				hereCost += option.cost;
				if(option.fighting)
					fighting = true;
			}
		}
		options.sortAsc();
		@plan = planFight(rules, options, theirs, value, deadline, mustFight);

		uint added = 0, joined = 0;
		double joinedStrength = 0, joinedCost = 0, joinedArrival = 0;
		for(uint i = 0, cnt = options.length; i < cnt; ++i) {
			auto@ option = options[i];
			if(option.joined) {
				joined += 1;
				joinedStrength += option.strength;
				joinedCost += option.cost;
				joinedArrival = option.arrival;
			}
			else if(i < plan.count) {
				added += 1;
			}
		}

		if(theirs <= 0) {
			losing.ready(rules, false);
			return BD_Stay;
		}

		if(here <= 0) {
			//Fleets on the way turn back only after the delay, and new ones join only when it makes a difference
			if(plan.count == 0)
				return joined == 0 || losing.ready(rules, true) ? BD_Withdraw : BD_Stay;
			losing.ready(rules, false);
			if(added == 0)
				return BD_Stay;
			if(joined > 0) {
				double worth = joinedArrival > deadline ? value * rules.retakeValueFactor : value;
				double joinedScore = fightScore(rules, joinedStrength, theirs, worth, joinedCost) - joinedCost * rules.fleetUseCost;
				if(plan.score < joinedScore + joinedCost * rules.changeMargin)
					return BD_Stay;
			}
			return plan.gather && !isAttack ? BD_Gather : BD_Fight;
		}

		//Compare what we can do: go on, call more fleets into the running fight, gather outside, or leave.
		hereScore = fightScore(rules, here, theirs, value, hereCost);
		double stayScore = hereScore, callScore = -INFINITY, callCost = 0;
		uint callCount = 0;
		for(uint i = 0, cnt = options.length; i < cnt; ++i) {
			if(options[i].here)
				continue;
			double newCost = 0;
			double score = reinforcedScore(rules, options, i + 1, theirs, value, newCost);
			if(newCost <= 0)
				stayScore = max(stayScore, score);
			else if(score > callScore) {
				callScore = score;
				callCost = newCost;
				callCount = i + 1;
			}
		}
		//Call more only when they make a difference, and never to arrive after the fight is over
		bool call = callCount != 0 && (callScore > 0 || mustFight) && callScore > stayScore + callCost * rules.changeMargin;
		double going = call ? callScore : stayScore;

		if(!mustFight) {
			double leaving = (fighting ? hereCost * rules.withdrawLoss : 0.0) + hereCost * rules.changeMargin;
			bool regroup = !isAttack && plan.count != 0 && plan.gather;
			if(going < (regroup ? plan.score : 0.0) - leaving) {
				if(!losing.ready(rules, true))
					return BD_Stay;
				//The fight after the gathering is a new event
				losing.ready(rules, false);
				return regroup ? BD_Gather : BD_Withdraw;
			}
		}
		losing.ready(rules, false);
		if(!call)
			return BD_Stay;
		plan.count = callCount;
		plan.score = callScore;
		plan.gather = false;
		plan.strength = 0;
		for(uint i = 0; i < callCount; ++i)
			plan.strength += options[i].strength;
		plan.arrival = options[callCount - 1].arrival;
		return BD_Fight;
	}
};

enum GatherResult {
	GR_Wait,
	GR_Go,
	GR_Abort,
};

//here: strength of the fleets that wait, total: strength with the fleets on the way. deadline can get earlier.
uint decideGathering(const CombatRules& rules, double here, double total, double needed, bool allHere, bool attacked, double& deadline) {
	//The enemy found us. Waiting for more fleets would only let it fight us one by one.
	if(attacked)
		return here >= needed ? GR_Go : GR_Abort;

	if(allHere) {
		if(total >= needed)
			return GR_Go;
		//The enemy got stronger. Leave some time for more fleets to be called.
		deadline = min(deadline, gameTime + rules.gatherExtraTime);
	}

	if(gameTime > deadline)
		return here >= needed ? GR_Go : GR_Abort;
	return GR_Wait;
}

//The smallest strength with which a fight for this value is worth it
double neededStrength(const CombatRules& rules, double theirs, double value, double moneyPerStrength) {
	double low = 0, high = theirs * 4.0;
	for(uint i = 0; i < 12; ++i) {
		double middle = (low + high) * 0.5;
		if(fightScore(rules, middle, theirs, value, middle * moneyPerStrength) > 0)
			high = middle;
		else
			low = middle;
	}
	return high;
}

//Whether the fleets that wait should save the planet now, without the fleets that are still on the way.
//rest: seconds until the last fleet is there, approach: seconds from the gathering until the capture stops, fallTime: seconds until the planet falls
bool goesEarly(const CombatRules& rules, double here, double hereCost, double total, double totalCost, double rest, double approach, double theirs,
		double value, double fallTime) {
	if(here <= 0 || approach > fallTime)
		return false;
	double later = rest + approach > fallTime ? value * rules.retakeValueFactor : value;
	double now = fightScore(rules, here, theirs, value, hereCost);
	return now > 0 && now >= fightScore(rules, total, theirs, later, totalCost);
}

//Watches how fast the enemy captures our planets
final class CaptureWatch {
	double captured = 0;
	//When it started, and the progress that we saw then
	double start = 0;
	double startCaptured = 0;
	double time = 0;

	void save(SaveFile& file) {
		file << captured;
		file << start;
		file << startCaptured;
		file << time;
	}

	void load(SaveFile& file) {
		file >> captured;
		file >> start;
		file >> startCaptured;
		file >> time;
	}

	//now: progress of the enemy, 0 to 1
	void see(double now) {
		if(gameTime < time + 2.0)
			return;
		//Nobody captures, or our ships drove the enemy back
		if(now <= 0.0 || now < captured)
			start = 0;
		else if(start <= 0) {
			start = gameTime;
			startCaptured = now;
		}
		captured = now;
		time = gameTime;
	}

	//Seconds until the planet falls
	double get_timeLeft() const {
		if(start <= 0 || captured <= startCaptured || time < start + 4.0)
			return INFINITY;
		return max((1.0 - captured) * (time - start) / (captured - startCaptured) - (gameTime - time), 0.0);
	}
};
