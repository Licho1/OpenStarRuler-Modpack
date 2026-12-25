// Capture team
// ------------
// Decides which fleets take a planet together. A capture costs supplies for every point of loyalty, and the fleets in orbit share the cost.
// Works only with plain values. War.as collects them and gives the orders, Bench/harness tests the decisions.
//

//Places of the fleets in 'supplies' that take the planet, empty when all of them together do not have enough.
//One fleet does it alone when it can, so that the others stay free for other planets.
array<uint>@ captureTeam(const array<double>& supplies, double needed) {
	array<uint> team;
	int single = -1;
	double total = 0;
	for(uint i = 0, cnt = supplies.length; i < cnt; ++i) {
		total += supplies[i];
		if(supplies[i] >= needed && (single < 0 || supplies[i] < supplies[single]))
			single = i;
	}
	if(single >= 0) {
		team.insertLast(single);
		return team;
	}
	if(total < needed)
		return team;

	//The fullest fleets first, so that the team is small
	double have = 0;
	while(have < needed) {
		int best = -1;
		for(uint i = 0, cnt = supplies.length; i < cnt; ++i) {
			if(team.find(i) < 0 && (best < 0 || supplies[i] > supplies[best]))
				best = i;
		}
		if(best < 0)
			break;
		team.insertLast(best);
		have += supplies[best];
	}
	return team;
}
