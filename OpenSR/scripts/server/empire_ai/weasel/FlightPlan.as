// Flight plan
// -----------
// Shares the FTL of the empire between the fleets that fly to the same battle, so that their arrival times are the real ones.
// Works only with plain values. TravelTime.as collects them, Bench/harness tests the result.
//

import empire_ai.weasel.BattleJudge;

//Decides which fleets jump. The fleet that is there first with a jump orders it first, so it also gets the FTL first.
//available: FTL that we may use now. Returns the FTL that is left. Call this before the options are sorted.
double shareFTL(array<FightOption@>& options, double available) {
	array<uint> order;
	for(uint i = 0, cnt = options.length; i < cnt; ++i) {
		uint at = 0;
		while(at < order.length && options[order[at]].jump <= options[i].jump)
			++at;
		order.insertAt(at, i);
	}
	for(uint n = 0, cnt = order.length; n < cnt; ++n) {
		auto@ option = options[order[n]];
		//A slow flight that is as fast as the jump costs nothing
		if(option.jump >= option.arrival || option.jumpCost > available)
			continue;
		available -= option.jumpCost;
		option.arrival = option.jump;
		option.entry = min(option.entry, option.jump);
		option.flight = option.jump;
	}
	return available;
}

//Drops the fleets that need more time than this
void dropLate(array<FightOption@>& options, double maxTime) {
	for(uint i = 0; i < options.length; ++i) {
		if(options[i].joined || options[i].arrival < maxTime)
			continue;
		options.removeAt(i);
		--i;
	}
}
