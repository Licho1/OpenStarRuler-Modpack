// Empire estimate
// ---------------
// How strong the fleets of an empire are, from what a player can see too: the fleets that we have seen, the points of all empires, and the
// icon in the diplomacy window that shows whether the military of an empire is weaker than, about equal to or stronger than the average.
// The icon counts planets and stations too, and for most empires it only says "about equal". What we have seen makes the estimate better.
// Works only with plain values, Bench/harness tests it. Strength is sqrt(HP * DPS), so the strengths of fleets can be added.
//

//The icon changes at these parts of the average
const double RANK_LOW = 0.67;
const double RANK_HIGH = 1.33;
//How much stronger all their fleets are than the ones that we have seen, and how much we trust that value. Fitted to recorded games.
const double UNSEEN_FACTOR = 1.15;
const double SEEN_WEIGHT = 0.4;

//Typical military of an empire with this icon, compared to the average
double typicalOfRank(int rank) {
	if(rank < 0)
		return RANK_LOW * 0.65;
	if(rank > 0)
		return RANK_HIGH * 1.25;
	return 1.0;
}

//What an empire shows to everybody, and we about ourselves
final class EmpireFigures {
	double points = 1;
	int rank = 0;
};

//known: strength of their fleets that we have seen. own: our fleets, ownTotal: our fleets, planets and stations
double estimateFleets(double known, const EmpireFigures& theirs, double own, double ownTotal, const EmpireFigures& ours) {
	//Our own military and our own icon tell us about how high the average is. We take their planets and stations to be like ours.
	double total = ownTotal / typicalOfRank(ours.rank) * typicalOfRank(theirs.rank);
	double typical = max(total - max(ownTotal - own, 0.0), max(own * 0.3, ownTotal * 0.2));
	typical *= min(max(theirs.points / max(ours.points, 1.0), 0.25), 4.0);
	if(known <= 0)
		return typical;
	//We can only miss fleets, never see too many
	return max(known, pow(known * UNSEEN_FACTOR, SEEN_WEIGHT) * pow(typical, 1.0 - SEEN_WEIGHT));
}

enum WarChance {
	WC_No,
	//We know too little to be sure
	WC_Scout,
	WC_War,
};

//Whether to start a war. ratio: our strength compared to theirs. seen: the part of their estimated fleets that we saw not long ago.
//looked: the part of their systems that we looked at not long ago.
WarChance judgeWar(double ratio, double seen, double looked, double overkill, double blindOverkill, double part) {
	if(ratio < overkill)
		return WC_No;
	if(seen >= part)
		return WC_War;
	//We looked and found few fleets. Others may be hidden, so we must be clearly stronger.
	return looked >= part && ratio >= blindOverkill ? WC_War : WC_Scout;
}
