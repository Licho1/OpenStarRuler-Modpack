// Support ships for attacked planets: single cases, and a simple model of sieges to compare ways to share the defense income.
// The numbers of the model come from the siege fights of Bench/combat: a fleet has strength 1137 and shoots about 10 labor of support ships
// per minute, a planet without support ships falls after 90 seconds for every 10 loyalty.

SuppliedPlanet@ planet(double value, bool attacked = false, double theirs = 0, uint supports = 0, int room = 100, bool open = true) {
	SuppliedPlanet p;
	p.value = value;
	p.attacked = attacked;
	p.theirs = theirs;
	p.supports = supports;
	p.room = room;
	p.open = open;
	p.danger = attacked ? 1.0 : 0.5;
	return p;
}

void singles(const CombatRules& rules) {
	array<SuppliedPlanet@> l = {planet(500), planet(2000), planet(1000), planet(100), planet(3000, room=0)};
	auto@ c = planSupply(rules, l, 30);
	check(c.length == 3 && c[0] == 1 && c[1] == 2 && c[2] == 0, "without an attack the most valuable planets at the border that are not full");
	check(planSupply(rules, l, 30, true).length == 0, "but none while our fleets still have room");
	l[1].danger = 0;
	@c = planSupply(rules, l, 30);
	check(c[0] == 2, "not the ones that nobody can attack");

	@l[3] = planet(100, true, 1137);
	@c = planSupply(rules, l, 30);
	check(c.length == 1 && c[0] == 3, "an attacked planet gets everything, also a cheap one");
	@c = planSupply(rules, l, 30, true);
	check(c.length == 1 && c[0] == 3, "also while our fleets have room");
	@l[2] = planet(1000, true, 2275);
	@c = planSupply(rules, l, 30);
	check(c.length == 2 && c[0] == 2 && c[1] == 3, "two attacked planets when the income is enough for both");
	@c = planSupply(rules, l, 15);
	check(c.length == 1 && c[0] == 2, "only the valuable one when it is not");
	l[2].room = 0;
	@c = planSupply(rules, l, 15);
	check(c.length == 1 && c[0] == 3, "a full planet leaves the support ships to the next one");
	l[2].room = 100;
	l[2].theirs = 20000;
	@c = planSupply(rules, l, 15);
	check(c.length == 1 && c[0] == 3, "nothing for a planet that falls anyway");
	l[2].help = 1000;
	@c = planSupply(rules, l, 15);
	check(c[0] == 2, "except when our fleets come");
	l[2].help = 0; l[2].home = true;
	check(planSupply(rules, l, 15)[0] == 2, "or when it is the home planet");
	l[2].home = false; l[2].theirs = 2275; l[2].open = false;
	check(planSupply(rules, l, 30)[0] == 3, "a besieged planet without support ships cannot get any");

	array<SuppliedPlanet@> r = {planet(2000), planet(1000, true, 1137, open=false), planet(1500, true, 1137, supports=30), planet(200, true, 1137)};
	check(planReserve(rules, r, 20) == 1, "the reserve goes to the planet without support ships");
	r[1].enemyIn = 60;
	check(planReserve(rules, r, 20) == -1, "not long before the enemy is there, and not to a cheap planet");
	r[1].enemyIn = 5;
	check(planReserve(rules, r, 20) == 1, "but shortly before");
	check(planReserve(rules, r, 1) == -1, "not when nothing follows");
	r[1].help = 1137;
	check(planReserve(rules, r, 1) == 1, "except when our fleets come");
}

enum Policy { P_Capital, P_All, P_Plan, P_PlanReserve, P_COUNT };
array<string> names = {"capital first", "all attacked planets", "plan", "plan and reserve"};

double simulate(uint policy, uint seed, const CombatRules& rules) {
	randomSeed(seed);
	double income = randomd(5, 70), reserve = 10.0 + 5.0 * int(randomd(0, 3.99));
	uint count = 1 + uint(randomd(0, 3.99));
	array<SuppliedPlanet@> l;
	array<double> labor, loyalty, hold, helpAt, start;
	for(uint i = 0; i < count; ++i) {
		auto@ p = planet(randomd() < 0.6 ? randomd(100, 600) : randomd(600, 4000), true, 1137.0 * randomd(0.5, 4.0));
		l.insertLast(p);
		//Half of the planets have support ships before
		labor.insertLast(randomd() < 0.5 ? 0.0 : randomd(2, 40));
		start.insertLast(randomd(0, 60));
		hold.insertLast(90.0 * (1 + int(randomd(0, 2.99))));
		loyalty.insertLast(hold[i]);
		helpAt.insertLast(randomd() < 0.5 ? INFINITY : start[i] + randomd(60, 300));
	}
	double lost = 0;
	array<bool> gone;
	for(uint i = 0; i < count; ++i)
		gone.insertLast(false);
	for(double t = 0; t < 600; t += 2) {
		array<SuppliedPlanet@> now;
		array<uint> index;
		for(uint i = 0; i < count; ++i) {
			//Our fleets end the attack
			if(gone[i] || t >= helpAt[i])
				continue;
			l[i].enemyIn = max(start[i] - t, 0.0);
			l[i].supports = uint(labor[i] * 1.5);
			l[i].room = int(100.0 - labor[i] * 2.5);
			l[i].open = labor[i] > 0 || t < start[i];
			l[i].help = helpAt[i] - t < 120 ? 1137.0 : 0.0;
			now.insertLast(l[i]);
			index.insertLast(i);
		}
		if(now.length == 0)
			break;
		array<uint> chosen;
		if(policy == P_All) {
			for(uint i = 0; i < now.length; ++i) {
				if(now[i].open)
					chosen.insertLast(i);
			}
		}
		else if(policy >= P_Plan) {
			if(policy == P_PlanReserve && reserve > 0) {
				int at = planReserve(rules, now, income);
				if(at >= 0) {
					labor[index[at]] += reserve;
					now[at].open = true;
					reserve = 0;
				}
			}
			chosen = planSupply(rules, now, income);
		}
		for(uint n = 0; n < chosen.length; ++n)
			labor[index[chosen[n]]] = min(labor[index[chosen[n]]] + income * 2.0 / 60.0 / chosen.length, 40.0);
		for(uint n = 0; n < now.length; ++n) {
			uint i = index[n];
			if(t < start[i])
				continue;
			if(labor[i] > 0) {
				labor[i] = max(labor[i] - now[n].theirs * 0.0088 * 2.0 / 60.0, 0.0);
				loyalty[i] = min(loyalty[i] + 2, hold[i]);
				continue;
			}
			loyalty[i] -= 2;
			if(loyalty[i] <= 0) {
				gone[i] = true;
				lost += now[n].value;
			}
		}
	}
	return lost;
}

void main() {
	CombatRules rules;
	singles(rules);
	const uint games = 3000;
	array<double> lost;
	for(uint p = 0; p < P_COUNT; ++p) {
		double sum = 0;
		for(uint i = 0; i < games; ++i)
			sum += simulate(p, i + 1, rules) / games;
		lost.insertLast(sum);
		print(names[p] + ": value lost " + int(sum));
	}
	check(lost[P_All] < lost[P_Capital], "support ships at the attacked planets save planets");
	check(lost[P_Plan] < lost[P_All], "a choice is better than equal parts");
	check(lost[P_PlanReserve] < lost[P_Plan], "and the reserve helps too");
}

void sweep() {
	array<double> least = {0.1, 0.25, 0.4, 0.6, 1.0}, need = {0.005, 0.01, 0.015, 0.02};
	array<double> lead = {0, 5, 10, 20, 40};
	for(uint i = 0; i < least.length; ++i) { CombatRules r; r.supplyLeastPart = least[i]; double s = 0; for(uint n = 0; n < 2000; ++n) s += simulate(P_PlanReserve, n + 1, r) / 2000; print("least part " + least[i] + ": " + int(s)); }
	for(uint i = 0; i < need.length; ++i) { CombatRules r; r.supplyPerStrength = need[i]; double s = 0; for(uint n = 0; n < 2000; ++n) s += simulate(P_PlanReserve, n + 1, r) / 2000; print("need " + need[i] + ": " + int(s)); }
	for(uint i = 0; i < lead.length; ++i) { CombatRules r; r.reserveLead = lead[i]; double s = 0; for(uint n = 0; n < 2000; ++n) s += simulate(P_PlanReserve, n + 1, r) / 2000; print("lead " + lead[i] + ": " + int(s)); }
}
