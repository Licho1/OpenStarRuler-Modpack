// Recall
// ------
// Decides whether the fleets of an attack come back to save one of our planets: now, later, or not at all.
// Works only with plain values. War.as collects them, Bench/harness tests the answers.
//

import empire_ai.weasel.CombatRules;

enum RecallAnswer {
	//They go on, the planet does not need them or is worth less
	RA_Stay,
	//They come later. There is still time
	RA_Wait,
	//They come now
	RA_Leave,
};

//Fleets that attack somewhere else while one of our planets needs help
final class RecallQuestion {
	//Until the planet falls, and until the fleets can fight there when they leave now (in seconds)
	double deadline = 0;
	double back = 0;
	//Until they have the planet that they capture (in seconds), INFINITY: they do not capture
	double captureLeft = INFINITY;
	//What the attack still brings, and what it costs to leave it
	double attackScore = 0;
	double leaveCost = 0;
	//Score of the defence without them and with them. A planet that falls before they are there counts less
	double without = 0;
	double withThem = 0;
	double cost = 0;
};

uint decideRecall(const CombatRules& rules, const RecallQuestion& q) {
	double gain = q.withThem - q.without;
	if(gain <= q.cost * rules.changeMargin)
		return RA_Stay;
	//Leaving at the last possible moment gives a feint time to turn around, and us time to finish the capture
	double spare = q.deadline - q.back;
	if(spare > rules.recallSpare)
		return RA_Wait;
	if(q.captureLeft <= spare)
		return RA_Wait;
	return gain > max(q.attackScore, 0.0) + q.leaveCost + q.cost * rules.changeMargin ? RA_Leave : RA_Stay;
}
