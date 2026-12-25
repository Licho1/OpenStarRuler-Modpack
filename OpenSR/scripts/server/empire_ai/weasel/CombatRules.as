// Combat rules
// ------------
// All numbers of the decisions in BattleJudge.as. Every AI has its own copy. No engine objects here, so that
// Bench/harness can run the decisions without a game.
//

final class CombatRules {
	//How long it takes until we react to an attack or to a fight that goes wrong (in seconds), and its random part
	double reactionDelay = 12.0;
	double reactionSpread = 0.25;

	//Exponent of the fleet losses: a group keeps (1 - (weak/strong)^e)^(1/e) of itself. 2 would be Lanchester's square law.
	double lossExponent = 1.5;
	//How sure the stronger side wins
	double winSharpness = 6.0;
	//Part of a group that we expect to lose when it leaves a fight
	double withdrawLoss = 0.35;

	//How much the loss of enemy ships is worth to us, compared to our own ships
	double enemyLossWeight = 0.5;
	//How much of the value of a planet is left when we have to take it back
	double retakeValueFactor = 0.3;
	//Part of the cost of a fleet that a fight has to be worth before we use the fleet
	double fleetUseCost = 0.03;
	//Part of the cost of our fleets that a new decision has to be better than the current one
	double changeMargin = 0.1;

	//Fleets that arrive further apart than this gather before they fight (in seconds)
	double gatherSpread = 8.0;
	//How long the last flight from the gathering into the system takes (in seconds)
	double gatherApproach = 20.0;
	//Part of the planned strength that has to be at the gathering when its time is over
	double gatherPart = 0.8;
	//How long a gathering waits when all fleets are there but too weak (in seconds)
	double gatherExtraTime = 20.0;

	//How often we weigh a battle again, and how long we leave a system alone after we gave it up (in seconds)
	double weighInterval = 3.0;
	double giveUpPause = 15.0;

	void setDifficulty(int diff) {
		if(diff <= 0)
			reactionDelay = 60.0;
		else if(diff == 1)
			reactionDelay = 30.0;
		else if(diff == 2)
			reactionDelay = 12.0;
		else
			reactionDelay = 4.0;
	}
};
