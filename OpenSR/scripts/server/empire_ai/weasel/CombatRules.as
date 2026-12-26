// Combat rules
// ------------
// All numbers of the decisions in BattleJudge.as, Interception.as and AttackChoice.as and DefencePlan.as. Every AI has its own copy. No engine objects here, so that
// Bench/harness can run the decisions without a game.
//

final class CombatRules {
	//How long it takes until we react to an attack or to a fight that goes wrong (in seconds), and its random part
	double reactionDelay = 12.0;
	double reactionSpread = 0.25;

	//Exponent of the fleet losses: a group keeps (1 - (weak/strong)^e)^(1/e) of itself. 2 would be Lanchester's square law.
	double lossExponent = 1.5;
	//Speed of the losses, so that 4 fleets need 48 seconds to destroy 2
	double lossSpeed = 0.0105;
	//How sure the stronger side wins
	double winSharpness = 5.0;
	//Part of a group that we expect to lose when it leaves a fight
	double withdrawLoss = 0.25;

	//How much the loss of enemy ships is worth to us, compared to our own ships
	double enemyLossWeight = 0.6;
	//An attack is worth at least this part of the cost of its fleets. Attacks start only when we are clearly stronger,
	//so expensive fleets must not turn back only because they are expensive.
	double attackValuePart = 0.25;
	//Every planet is worth this much, because a new one costs money and time, and a single small ship must not get planets for free
	double minPlanetValue = 100.0;
	//How much of the value of a planet is left when we have to take it back
	double retakeValueFactor = 0.5;
	//How long a planet holds when we do not see yet how fast the enemy captures it (in seconds)
	double fallTimeGuess = 60.0;
	//Part of the cost of a fleet that a fight has to be worth before we use the fleet
	double fleetUseCost = 0.03;
	//Part of the cost of our fleets that a new decision has to be better than the current one
	double changeMargin = 0.1;

	//Fleets that arrive further apart than this gather before they fight (in seconds)
	double gatherSpread = 8.0;
	//How long it takes from the gathering until the fleets stop a capture (in seconds)
	double gatherApproach = 35.0;
	//How long a gathering waits when all fleets are there but too weak (in seconds)
	double gatherExtraTime = 20.0;

	//How often we weigh a battle again, and how long we leave a system alone after we gave it up (in seconds)
	double weighInterval = 3.0;
	double giveUpPause = 15.0;

	//Below this speed a fleet stands still
	double trackMinSpeed = 1.0;
	//Cosine of the angle (15 degrees) up to which a fleet still flies on the same course
	double trackSameCourse = 0.966;
	//How much further from its line a target can be, per unit of distance
	double trackSpread = 0.05;
	//At this distance a system on the line is half as likely as a system right in front of the fleet
	double trackRange = 10000.0;
	//How likely a fleet flies to a place that we do not think of, compared to a system right in front of it (1)
	double trackElsewhere = 0.3;

	//Fleets on the same course that are not further apart than this fly together, so they have the same target
	double trackGroupRange = 2000.0;

	//How likely a fleet has to fly to our system before we prepare, and below which value we stop again
	double threatShare = 0.4;
	double threatKeepShare = 0.2;
	//Fleets weaker than this part of all our fleets are scouts or a distraction. They have to arrive before we react.
	double threatMinStrength = 0.05;
	//How long we ignore new flights to a system after its threat turned out to be nothing (in seconds)
	double threatPause = 40.0;
	//Every false alarm at a system doubles this pause, up to this many times. Forgotten after a quiet time (in seconds)
	int threatPauseSteps = 3;
	double threatForget = 600.0;
	//How long after its expected arrival a fleet that we do not see any more is still a threat (in seconds)
	double threatLate = 30.0;
	//How long our fleets still fly to a system after an enemy that did not attack it is gone (in seconds)
	double threatRelease = 15.0;

	//How long before our fleets arrive the enemy sees them and sends help (in seconds)
	double attackWarning = 45.0;
	//An enemy fleet that we do not see counts less and less until this time (in seconds), but never less than this part
	double unseenFleetTime = 600.0;
	double unseenFleetPart = 0.5;
	//Enemy fleets that arrive this long after the planet falls count too, because times are not exact (in seconds)
	double attackMargin = 15.0;
	//We attack only with at least this chance to win
	double attackMinChance = 0.7;
	//How much of the value of an enemy planet counts when they take it back soon
	double raidValueFactor = 0.4;
	//What a minute of a fleet costs, as a part of its price
	double fleetTimeCost = 0.01;
	//An attack is a raid when we keep the planet with less than this chance, or when they are stronger than us: we take the planet,
	//and leave when their main force comes. Only this part of our fleets goes on a raid, so that the others can defend our own planets.
	double raidKeep = 0.5;
	//A bit more than two thirds, because the fleets are never equally strong and two of three may go.
	double raidFleetPart = 0.7;
	//We raid only planets whose loss costs the enemy at least this much money
	double raidMinLoss = 500.0;
	//How long we do not raid the same empire again after a raid (in seconds), and its random part
	double raidPause = 420.0;
	double raidPauseSpread = 0.25;
	//How much luck decides between attacks that are about as good (0 to 1)
	double attackSpread = 0.3;

	//What a fleet of strength 1 costs
	double fleetStrengthCost = 0.4;
	//For how many budget cycles the upkeep counts
	double stationCycles = 10.0;
	//How much more than its price a station has to bring before we build it without an enemy on the way, as a part of the price
	double stationAheadMargin = 2.0;
	//The same for a system next to an empire that may attack us or that was attacked before, and the part of our free military money
	//that we spend there
	double stationExposedMargin = 0.5;
	double stationSpareMoney = 0.5;
	//A station is at most as strong as this many of our fleets (the ready-made one is always allowed), and a system has at most this many
	double stationMaxFleets = 2.0;
	uint stationsPerSystem = 1;
	//Part of the income that the upkeep of all stations may take
	double stationIncomePart = 0.08;
	//A station that takes longer blocks the factory for too long (in seconds)
	double stationMaxTime = 300.0;
	//Seconds until the work on a new station starts
	double stationStartTime = 5.0;
	//With enemies at the planet: a station that needs longer is shot before it is finished, and the part of its strength that is left.
	//Measured with two fleets at the planet: a station that needed 10 s was finished with 45 and 75 % of its strength.
	double stationUnderFireTime = 12.0;
	double stationUnderFirePart = 0.6;
	//The game empties a full labor store in this time (LABOR_STORAGE_DUMP_TIME)
	double laborStoreTime = 60.0;
	//Size of the ready-made station of the game. Smaller ones are only for a battle.
	int stationAheadSize = 128;
	//How long a station holds out alone (in seconds): this times artanh(its strength / strength of the attack). Measured: a station with
	//13 % of the strength of the attack lived for 28 s.
	double stationHoldTime = 210.0;
	//When nobody comes yet: how long our fleets usually need after the enemy has arrived (in seconds)
	double stationHelpTime = 60.0;
	//How many stations we start in one battle
	uint stationsPerBattle = 1;
	//Chance of an attack until the station has paid off: next to an enemy in a war, next to an empire that is at peace with us,
	//and what an attack in the last time adds. One system further it is less.
	double dangerWar = 0.5;
	double dangerPeace = 0.15;
	double dangerAttacked = 0.3;
	double dangerFar = 0.35;

	void setDifficulty(int diff) {
		if(diff <= 0)
			reactionDelay = 60.0;
		else if(diff == 1)
			reactionDelay = 30.0;
		else if(diff == 2)
			reactionDelay = 12.0;
		else
			reactionDelay = 4.0;

		if(diff <= 0)
			raidPause = 1200.0;
		else if(diff == 1)
			raidPause = 720.0;
		else if(diff == 2)
			raidPause = 420.0;
		else
			raidPause = 300.0;

		//Stations are strong for their price, so that easier empires get fewer and smaller ones, and Easy gets none
		if(diff <= 0) {
			stationsPerSystem = 0;
			stationsPerBattle = 0;
		}
		else if(diff == 1) {
			stationMaxFleets = 1.5;
			stationIncomePart = 0.06;
		}
		else if(diff == 2) {
			stationMaxFleets = 2.0;
			stationIncomePart = 0.08;
			stationsPerSystem = 2;
			stationsPerBattle = 2;
		}
		else {
			stationMaxFleets = 3.0;
			stationIncomePart = 0.1;
			stationsPerSystem = 2;
			stationsPerBattle = 2;
		}
	}
};
