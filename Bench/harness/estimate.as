// Tests the estimate of the fleets of other empires: single cases, and what the AI knew in real games compared with the truth.
EmpireFigures@ figures(double points, int rank) {
	EmpireFigures f;
	f.points = points; f.rank = rank;
	return f;
}

void main() {
	auto@ same = figures(3000, 0);
	check(estimateFleets(5000, same, 1000, 1500, same) >= 5000, "fleets that we saw count");
	check(abs(estimateFleets(0, same, 1000, 1500, same) - 1000) < 1, "nothing known: they are like us");
	check(estimateFleets(0, figures(3000, 1), 1000, 1500, same) > 1300, "a stronger icon means more");
	check(estimateFleets(0, same, 1000, 1500, figures(3000, 1)) < 700, "we are above the average, they are not");
	check(estimateFleets(0, same, 1000, 1500, figures(3000, -1)) > 1300, "we are below the average, they are not");
	check(estimateFleets(0, figures(6000, 0), 1000, 1500, same) > 1500, "more points mean more");
	double little = estimateFleets(300, same, 1000, 1500, same);
	check(little > 500 && little < 1000, "we saw few fleets: weaker than us, but not as weak as what we saw");
	check(estimateFleets(0, same, 0, 800, same) > 0, "without fleets of our own");
	replay();
}

//Real games: how often the AI wants a war, and how often it is really much weaker then
enum Rule {
	R_Exact,
	R_Original,
	R_Estimate,
	R_Decision,
};

void count(const string& name, Rule rule, double limit, double& yes, double& hopeless) {
	uint n = 0, wrong = 0, scout = 0;
	for(uint i = 0; i < military.length; ++i) {
		auto@ r = military[i];
		double real = r[4] / r[9];
		double theirs = estimateFleets(r[0], figures(r[2], int(r[3])), r[4], r[5], figures(r[6], int(r[7])));
		bool war = false;
		if(rule == R_Exact)
			war = real >= limit;
		else if(rule == R_Original)
			//It knew the exact military, planets and stations included, unless it saw most of the fleets. Then it compared the squares.
			war = (r[0] > 0 && r[1] >= r[9] * 0.6 ? sqr(r[4] / r[0]) : r[5] / r[8]) >= limit;
		else if(rule == R_Estimate)
			war = r[4] / theirs >= limit;
		else {
			//The data does not tell how many systems the AI looked at. We count the wars as if the scouts were there.
			auto chance = judgeWar(r[4] / theirs, r[10] / theirs, 1.0, limit, 1.5, 0.5);
			war = chance == WC_War;
			if(chance == WC_Scout)
				scout += 1;
		}
		if(!war)
			continue;
		n += 1;
		if(real < 0.8)
			wrong += 1;
	}
	yes = double(n) / military.length;
	hopeless = n == 0 ? 0.0 : double(wrong) / n;
	print(name + " " + fixed(limit, 2) + ": wants a war with " + fixed(yes * 100, 0) + " % of the neighbours, " + fixed(hopeless * 100, 0)
		+ " % of them hopeless, scouts first " + scout + " of " + military.length);
}

void replay() {
	check(judgeWar(1.1, 1.0, 1.0, 1.2, 1.5, 0.5) == WC_No, "too weak");
	check(judgeWar(1.3, 0.6, 0.1, 1.2, 1.5, 0.5) == WC_War, "stronger, and saw most of them");
	check(judgeWar(1.3, 0.2, 0.9, 1.2, 1.5, 0.5) == WC_Scout, "maybe stronger, but saw few of them");
	check(judgeWar(1.6, 0.0, 0.6, 1.2, 1.5, 0.5) == WC_War, "much stronger, looked and found little");
	check(judgeWar(3.0, 0.0, 0.2, 1.2, 1.5, 0.5) == WC_Scout, "seems much stronger, but did not look");

	double yes = 0, hopeless = 0, oldYes = 0, oldHopeless = 0;
	count("exact knowledge", R_Exact, 1.2, yes, hopeless);
	count("original AI", R_Original, 1.5, oldYes, oldHopeless);
	array<double> limits = {1.0, 1.1, 1.2, 1.3, 1.5};
	for(uint i = 0; i < limits.length; ++i)
		count("estimate only", R_Estimate, limits[i], yes, hopeless);
	count("estimate and scouting, as the AI does it", R_Decision, 1.2, yes, hopeless);
	check(yes > oldYes * 0.8 && yes < oldYes * 1.3, "wants about as many wars as the original AI");
	check(hopeless <= 0.06, "and few hopeless ones");
}
