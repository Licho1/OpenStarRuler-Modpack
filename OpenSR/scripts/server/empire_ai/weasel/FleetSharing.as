// Fleet sharing
// -------------
// Decides which fleets of one defence go to another one when the enemy attacks several of our systems at the same time.
// They go only when the planets there gain more than the planets here lose, so fleets do not fly back and forth.
// Works only with plain values. War.as collects them, Bench/harness tests the answers.
//

import empire_ai.weasel.BattleJudge;
import empire_ai.weasel.Interception;

array<FightOption@> copyOptions(const array<FightOption@>& options) {
	array<FightOption@> copy;
	for(uint i = 0, cnt = options.length; i < cnt; ++i) {
		FightOption option = options[i];
		copy.insertLast(option);
	}
	return copy;
}

//One of our systems that is under attack
final class DefenceTask {
	double theirs = 0;
	double value = 0;
	double deadline = INFINITY;
	bool mustFight = false;
	//When the enemy arrives, 0: it is there
	double comesIn = 0;
};

//What a defence with these fleets is worth
double defenceScore(const CombatRules& rules, const array<FightOption@>& options, const DefenceTask& task) {
	array<FightOption@> copy = copyOptions(options);
	if(task.comesIn > 0)
		waitForEnemy(copy, task.comesIn);
	copy.sortAsc();
	auto@ plan = planFight(rules, copy, task.theirs, task.value, task.deadline, task.mustFight);
	if(plan.count != 0)
		return max(plan.score, -task.value);
	return task.mustFight ? -task.value : 0.0;
}

//free: the fleets that can fight here without leaving another defence. busy: the fleets of the other defence with their flight to us.
//stay: all fleets of the other defence with their flight to it. The same fleet has the same index in busy and stay.
//Sorts busy and returns how many of them come to us, from the first one on. gain: how much better that is
uint fleetsToTake(const CombatRules& rules, const DefenceTask& here, const array<FightOption@>& free, array<FightOption@>& busy,
		const DefenceTask& there, const array<FightOption@>& stay, double& gain) {
	gain = 0;
	uint best = 0;
	busy.sortAsc();
	array<FightOption@> ours = copyOptions(free), rest = copyOptions(stay);
	for(uint i = 0, cnt = rest.length; i < cnt; ++i) {
		if(rest[i].entry <= rules.shareNearTime)
			rest[i].arrival = min(rest[i].arrival, rest[i].entry);
	}
	double before = defenceScore(rules, ours, here) + defenceScore(rules, rest, there);
	//A new goal has to be clearly better, and a fleet that leaves a fight loses ships
	double cost = (here.value + there.value) * rules.shareMargin;
	for(uint i = 0, cnt = busy.length; i < cnt; ++i) {
		ours.insertLast(busy[i]);
		cost += busy[i].cost * rules.changeMargin;
		for(uint n = 0, ncnt = rest.length; n < ncnt; ++n) {
			if(rest[n].index != busy[i].index)
				continue;
			if(rest[n].fighting)
				cost += rest[n].cost * rules.withdrawLoss;
			rest.removeAt(n);
			break;
		}
		double better = defenceScore(rules, ours, here) + defenceScore(rules, rest, there) - before - cost;
		if(better > gain) {
			gain = better;
			best = i + 1;
		}
	}
	return best;
}
