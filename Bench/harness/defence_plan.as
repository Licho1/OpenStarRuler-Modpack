// Where an AI empire builds its few outposts and platforms before an enemy comes: single cases with a known right answer, and random empires.
DefencePlace@ spot(double value, uint border = 1, bool war = false, bool home = false) {
	DefencePlace p;
	p.value = value; p.border = border; p.war = war; p.home = home;
	return p;
}

DefenceMeans@ purse(double fleets, double money = 5000) {
	DefenceMeans m;
	m.money = money; m.fleetUpkeep = fleets;
	m.platformCost = 321; m.platformUpkeep = 42; m.outpostCost = 300; m.outpostUpkeep = 30;
	return m;
}

void singles() {
	CombatRules r;
	r.setDifficulty(2);
	array<DefencePlace@> l = {spot(100), spot(2500, 0), spot(2500, 1), spot(5000, 0, false, true), spot(1400, 1, true)};
	auto@ rich = purse(3000);
	auto@ c = planDefence(r, l, rich, 0.2);
	check(c.place == 2 && c.kind == DK_Platform, "the valuable planet next to another empire comes first");
	check(planDefence(r, l, rich, 0.8).kind == DK_Outpost, "the dice choose the first kind");
	l[2].platforms = 1;
	@c = planDefence(r, l, rich, 0.2);
	check(c.place == 3 && c.kind == DK_Outpost, "then the home planet, with the other kind. Not a second one at the same place, no food planet, no safe planet");
	l[3].outposts = 1;
	check(planDefence(r, l, rich, 0.2).place == -1, "not more than two on Hard");
	r.setDifficulty(3);
	l.insertLast(spot(1600, 2));
	check(planDefence(r, l, rich, 0.2).place == 5, "a third one above Hard");
	r.setDifficulty(2);
	l[2].platforms = 0;
	@c = planDefence(r, l, rich, 0.9);
	check(c.place == 2 && c.kind == DK_Platform, "an outpost for the territory counts at the home planet, so this one is a platform");
	r.setDifficulty(0);
	check(planDefence(r, l, rich, 0.9).place == -1, "on Easy the outpost is enough");

	r.setDifficulty(2);
	array<DefencePlace@> o = {spot(2500), spot(2600), spot(3000), spot(2000), spot(1800)};
	for(uint i = 0; i < 4; ++i) o[i].outposts = 1;
	@c = planDefence(r, o, rich, 0.9);
	check(c.place == 4 && c.kind == DK_Platform, "many outposts for the territory leave room for one platform");
	o[4].platforms = 1;
	o.insertLast(spot(4000));
	check(planDefence(r, o, rich, 0.9).place == -1, "but only for one");
	o[4].platforms = 2;
	check(planDefence(r, o, rich, 0.9).place == -1, "two platforms in one system are two");

	array<DefencePlace@> w = {spot(2500, 1), spot(2000, 1, true), spot(2400, 2)};
	check(planDefence(r, w, rich, 0).place == 1, "the border to an enemy in a war is more important than a bit more value");
	w[2].attacked = true; w[1].war = false; w[0].value = 1500; w[1].value = 1500;
	check(planDefence(r, w, rich, 0).place == 2, "a place that was attacked is more important");
	array<DefencePlace@> safe = {spot(5000, 0)};
	check(planDefence(r, safe, rich, 0).place == -1, "nothing where nobody can come");
	safe[0].attacked = true;
	check(planDefence(r, safe, rich, 0).place == 0, "except when somebody came");

	array<DefencePlace@> one = {spot(2500), spot(2500)};
	check(planDefence(r, one, purse(300), 0).place == -1, "a young empire builds nothing");
	check(planDefence(r, one, purse(400), 0).kind == DK_Outpost, "only the outpost when the platform costs too much upkeep");
	check(planDefence(r, one, purse(600), 0).place >= 0, "the first one at 8 %");
	one[0].platforms = 1;
	check(planDefence(r, one, purse(600), 0).place == -1, "the second one at 5 % for both");
	check(planDefence(r, one, purse(1500), 0).place == 1, "with larger fleets");
	check(planDefence(r, one, purse(3000, 340), 0).place == -1, "not with the last money");
	auto@ none = purse(3000);
	none.outpostCost = 0;
	check(planDefence(r, one, none, 0.9).kind == DK_Platform, "without outposts always a platform");
	none.platformCost = 0;
	check(planDefence(r, one, none, 0.9).place == -1, "nothing when we can build neither");
	auto@ old = purse(3000);
	old.platformCost = 0;
	check(planDefence(r, one, old, 0.1).kind == DK_Outpost, "without the design always an outpost");
}

// Random empires that grow: never too many, never two at one place, never too expensive, both kinds
void empires() {
	uint platforms = 0, outposts = 0, foreign = 0;
	for(uint seed = 1; seed <= 2000; ++seed) {
		randomSeed(seed);
		CombatRules r;
		int diff = seed % 4;
		r.setDifficulty(diff);
		array<DefencePlace@> l;
		for(uint i = 0; i < 14; ++i) {
			auto@ p = spot(randomd() < 0.5 ? randomd(0, 1000) : randomd(1000, 6000), uint(randomd(0, 2.99)), randomd() < 0.3, i == 0);
			if(randomd() < 0.1) { p.outposts = 1; ++foreign; }
			l.insertLast(p);
		}
		uint ours = 0;
		for(double fleets = 200; fleets < 4000; fleets += 100) {
			auto@ m = purse(fleets, randomd(0, 2000));
			auto@ c = planDefence(r, l, m, randomd());
			if(c.place < 0)
				continue;
			auto@ p = l[c.place];
			check(p.platforms + p.outposts == 0, "one at a place");
			check(p.home || p.value >= r.defenceMinValue, "only valuable planets");
			check(p.home || p.border > 0 || p.attacked, "only where somebody can come");
			if(c.kind == DK_Platform) { p.platforms = 1; ++platforms; }
			else { p.outposts = 1; ++outposts; }
			++ours;
			check(ours <= r.defenceMost, "not too many");
			check(ours == 1 || double(ours) * 30.0 <= fleets * r.defencePart, "not too expensive");
		}
	}
	print("random empires: " + platforms + " platforms, " + outposts + " outposts, " + foreign + " outposts for the territory");
	check(platforms > outposts / 3 && outposts > platforms / 5, "a player meets both kinds");
}

void main() {
	singles();
	empires();
}
