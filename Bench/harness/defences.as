// Defence stations: single cases, and an empire that is attacked again and again for one hour, with different ways to spend the money.
const double FLEET = 1137;

DefenceSite@ site(double value, double danger, double attack, double defence = 0) {
	DefenceSite s;
	s.value = value; s.danger = danger; s.attack = attack; s.defence = defence;
	return s;
}

DefenceMeans@ rich() {
	DefenceMeans m;
	m.money = 3000; m.upkeep = 500; m.laborIncome = 0.3; m.fleetStrength = FLEET;
	return m;
}

DefenceChoice@ single(const CombatRules& rules, DefenceSite@ s, DefenceMeans@ m) {
	array<DefenceSite@> l;
	l.insertLast(s);
	return planStation(rules, l, m);
}

void singles(CombatRules& rules) {
	auto@ m = rich();
	auto@ c = single(rules, site(4000, 0.5, 2 * FLEET), m);
	check(c.site == 0 && stationStrength(rules, c.size) >= FLEET, "a valuable planet at the front gets a strong station (size " + c.size + ")");
	check(stationStrength(rules, c.size) <= FLEET * rules.stationMaxFleets, "but not stronger than allowed");
	check(single(rules, site(100, 0.5, 2 * FLEET), m).site < 0, "a food planet gets nothing");
	check(single(rules, site(4000, 0.02, 2 * FLEET), m).site < 0, "nor a planet far behind the front");
	check(single(rules, site(4000, 0.5, 20 * FLEET), m).site < 0, "nor when no station can stop the attack");
	check(single(rules, site(4000, 0.5, FLEET, 6 * FLEET), m).site < 0, "nor when the defence is strong already");
	auto@ full = site(4000, 0.5, 2 * FLEET);
	full.stations = rules.stationsPerSystem;
	check(single(rules, full, m).site < 0, "a limit per system");
	m.upkeep = 20;
	check(single(rules, site(4000, 0.5, 2 * FLEET), m).site < 0, "no upkeep left");
	@m = rich(); m.money = 200;
	check(single(rules, site(4000, 0.5, FLEET), m).size <= 57, "not larger than we can pay");
	@m = rich();
	auto@ now = site(4000, 1, 2 * FLEET);
	now.deadline = 40;
	auto@ quick = single(rules, now, m);
	check(quick.site < 0 || quick.buildTime <= 40, "in a battle only what is ready in time");
	//Fight chain_travel d6-1 of Bench/combat: 591 against 4490, destroyed after about 28 s
	check(abs(holdTime(rules, 591, 4490) - 28) < 3, "how long a small station holds out alone");
	check(holdTime(rules, 2 * FLEET, FLEET) == INFINITY, "a stronger one wins");
	@now = site(4000, 1, 4 * FLEET);
	now.help = 4 * FLEET; now.deadline = 210; now.enemyIn = 150; now.helpIn = 200;
	auto@ joint = single(rules, now, m);
	check(joint.site == 0 && holdTime(rules, stationStrength(rules, joint.size), now.attack) >= 200 - 150,
		"a station that still lives when our fleets come (size " + joint.size + ", " + int(joint.buildTime) + " s)");
	now.helpIn = 400; now.deadline = 300; now.enemyIn = 0;
	auto@ late = single(rules, now, m);
	check(late.site < 0 || late.buildTime + holdTime(rules, stationStrength(rules, late.size), now.attack) >= 400, "nothing that is destroyed before they come");
	now.deadline = 5;
	check(single(rules, now, m).site < 0, "too late: nothing");
	now.deadline = 300; now.helpIn = 60;
	check(single(rules, now, m).site < 0, "nothing under the guns of an enemy that is here");
	now.enemyIn = 100; now.helpIn = 110;
	auto@ before = single(rules, now, m);
	check(before.site == 0 && before.buildTime + rules.stationStartTime <= 100, "finished before the enemy is here");
	array<DefenceSite@> one = {site(7000, 0.5, 2 * FLEET)};
	m.money = 900;
	one[0].exposed = true;
	auto@ spare = planStationAhead(rules, one, m);
	check(spare.site == 0 && stationCost(rules, spare.size) <= 450, "ahead of an attack at the border, for the money that we can spare");
	@m = rich();
	array<DefenceSite@> two = {site(1500, 0.3, 2 * FLEET), site(5000, 0.5, 2 * FLEET)};
	check(planStation(rules, two, m).site == 1, "the most valuable site first");
	for(int d = 0; d < 4; ++d) {
		CombatRules r;
		r.setDifficulty(d);
		auto@ x = single(r, site(5000, 0.5, 2 * FLEET), m);
		check((x.site < 0) == (d == 0), "only Easy builds no stations");
		print("difficulty " + d + ": size " + x.size + ", strength " + fixed(stationStrength(r, x.size) / FLEET, 1) + " fleets, time " + int(x.buildTime) + " s");
	}
}

//ahead: only before an attack, battle: only when the enemy is on the way or here, plan: both
//alone: like battle, but does not care whether the station is alone against the attack
enum DefPolicy { D_None, D_Ahead, D_Battle, D_Alone, D_Plan, D_Anywhere, D_COUNT };
array<string> policyNames = {"none", "ahead", "battle", "alone", "plan", "anywhere"};

//One hour is 20 budget cycles. Returns the money that we have won or lost against an empire that nobody attacks
void empire(uint seed, uint policy, const CombatRules& rules, double& net, double& lost, double& spent, double& stations) {
	randomSeed(seed);
	array<DefenceSite@> sites;
	array<double> truth;
	uint count = 6 + uint(randomd(0, 10));
	double income = 0;
	double enemy = FLEET * randomd(1, 5), ours0 = enemy * randomd(0.4, 1.4);
	for(uint i = 0; i < count; ++i) {
		int level = randomd() < 0.5 ? 0 : (randomd() < 0.6 ? 1 : (randomd() < 0.6 ? 2 : 3));
		array<double> perCycle = {-80, 250, 500, 800};
		income += perCycle[level];
		auto@ s = site(100 + max(perCycle[level], 0.0) * 5, 0, enemy * 0.5);
		s.help = ours0 * 0.5;
		s.helpIn = rules.stationHelpTime;
		double r = randomd();
		s.danger = r < 0.25 ? rules.dangerWar : (r < 0.5 ? rules.dangerWar * rules.dangerFar : 0.0);
		s.exposed = r < 0.25;
		sites.insertLast(s);
		//Real attacks per cycle do not follow our guess exactly
		truth.insertLast(s.danger * randomd(0.3, 1.7) / rules.stationCycles);
	}
	income = max(income, 400.0);
	array<bool> ours(count, true);
	array<double> size(count, 0);
	double upkeep = 0;
	for(uint c = 0; c < 20; ++c) {
		DefenceMeans m;
		m.money = max(income, 300.0) * 0.25;
		m.upkeep = income * rules.stationIncomePart - upkeep;
		m.laborIncome = 0.25; m.fleetStrength = FLEET;
		if(policy != D_None && policy != D_Battle && policy != D_Alone) {
			array<DefenceSite@> l;
			for(uint i = 0; i < count; ++i) {
				DefenceSite s = sites[i];
				if(!ours[i])
					s.value = 0;
				if(policy == D_Anywhere) {
					s.value = ours[i] ? 5000 : 0;
					s.danger = randomd(0.2, 0.8);
				}
				l.insertLast(s);
			}
			auto@ d = policy == D_Anywhere ? planStation(rules, l, m) : planStationAhead(rules, l, m);
			if(d.site >= 0) {
				sites[d.site].stations += 1;
				sites[d.site].defence += stationStrength(rules, d.size);
				size[d.site] += d.size;
				spent += stationCost(rules, d.size);
				net -= stationCost(rules, d.size);
				upkeep += stationUpkeep(rules, d.size);
				stations += 1;
			}
		}
		net -= upkeep;
		spent += upkeep;
		for(uint i = 0; i < count; ++i) {
			double dice = randomd(), strength = enemy * randomd(0.25, 0.9), luck = randomd(), help = randomd() < 0.6 ? ours0 * randomd(0.3, 1.0) : 0.0;
			if(!ours[i] || dice > truth[i])
				continue;
			//A fleet does not attack a station that it sees and that is stronger, and an attacked system is attacked again more often
			if(strength < sites[i].defence)
				continue;
			truth[i] = min(truth[i] * 2.0, 0.3);
			sites[i].danger = min(sites[i].danger + rules.dangerAttacked, 1.0);
			sites[i].exposed = true;
			//In half of the attacks we see the enemy on the way
			double enemyIn = randomd() < 0.5 ? randomd(20, 90) : 0.0, helpIn = randomd(20, 160);
			helpIn += enemyIn * 0.5;
			double deadline = enemyIn + randomd(60, 190) - rules.reactionDelay, ready = 0;
			if((policy == D_Battle || policy == D_Alone || policy == D_Plan) && rules.stationsPerBattle > 0) {
				DefenceSite s = sites[i];
				s.danger = 1;
				s.attack = strength;
				s.help = help;
				s.deadline = deadline;
				if(policy != D_Alone) {
					s.enemyIn = max(enemyIn - rules.reactionDelay, 0.0);
					s.helpIn = max(helpIn - rules.reactionDelay, 0.0);
				}
				array<DefenceSite@> l;
				l.insertLast(s);
				m.upkeep = income * rules.stationIncomePart - upkeep;
				auto@ d = planStation(rules, l, m);
				if(d.site >= 0) {
					ready = d.buildTime + rules.stationStartTime + rules.reactionDelay;
					sites[i].stations += 1;
					sites[i].defence += stationStrength(rules, d.size);
					size[i] += d.size;
					upkeep += stationUpkeep(rules, d.size);
					spent += stationCost(rules, d.size);
					net -= stationCost(rules, d.size);
					stations += 1;
					//Measured: enemy fleets that are here destroy a station while we build it
					if(ready > enemyIn) {
						sites[i].stations -= 1;
						sites[i].defence -= stationStrength(rules, d.size);
						size[i] -= d.size;
						upkeep -= stationUpkeep(rules, d.size);
					}
				}
			}
			//The enemy destroys the station before our fleets are here
			if(sites[i].defence > 0 && holdTime(rules, sites[i].defence, strength) < helpIn - max(ready, enemyIn)) {
				double rest = sqrt(sqr(strength) - sqr(sites[i].defence));
				net += (strength - rest) * rules.fleetStrengthCost * rules.enemyLossWeight;
				strength = rest;
				sites[i].defence = 0;
				sites[i].stations = 0;
				upkeep -= stationUpkeep(rules, size[i]);
				size[i] = 0;
			}
			//Our fleets do not go into a fight that they lose
			if(help > 0 && winChance(rules, sites[i].defence + help, strength) < 0.4)
				help = 0;
			double all = sites[i].defence + help;
			net += attackDamage(rules, all, strength) - expectedLoss(rules, all, strength) * help * rules.fleetStrengthCost;
			if(luck < winChance(rules, all, strength))
				continue;
			ours[i] = false;
			net -= sites[i].value;
			lost += 1;
			upkeep -= size[i] > 0 ? stationUpkeep(rules, size[i]) : 0.0;
		}
	}
}

double hour(uint policy, const CombatRules& rules, const string& name) {
	const uint n = 1000;
	double net = 0, lost = 0, spent = 0, stations = 0;
	for(uint i = 0; i < n; ++i)
		empire(i + 1, policy, rules, net, lost, spent, stations);
	print(name + ": money " + int(net / n) + ", planets lost " + fixed(lost / n, 2) + ", spent " + int(spent / n) + " on " + fixed(stations / n, 1) + " stations");
	return net / n;
}

void main() {
	CombatRules rules;
	singles(rules);
	array<double> net;
	for(uint p = 0; p < D_COUNT; ++p)
		net.insertLast(hour(p, rules, policyNames[p]));
	//They pay back about what they cost, not more
	check(abs(net[D_Plan] - net[D_None]) < 100, "the stations cost about as much as they save");
	check(net[D_Plan] > net[D_Anywhere], "and the place matters");
}

void sweep() {
	for(int d = 0; d < 4; ++d) { CombatRules r; r.setDifficulty(d); hour(D_None, r, "difficulty " + d + " none"); hour(D_Plan, r, "difficulty " + d + " plan"); }
	array<double> part = {0.02, 0.05, 0.08, 0.12, 0.2}, fleets = {0.5, 1, 2, 3, 5}, war = {0.25, 0.5, 0.8};
	for(uint i = 0; i < part.length; ++i) { CombatRules r; r.stationIncomePart = part[i]; hour(D_Plan, r, "income part " + part[i]); }
	for(uint i = 0; i < fleets.length; ++i) { CombatRules r; r.stationMaxFleets = fleets[i]; hour(D_Plan, r, "at most fleets " + fleets[i]); }
	array<double> margins = {0, 0.5, 1, 2, 4};
	for(uint i = 0; i < margins.length; ++i) { CombatRules r; r.stationExposedMargin = margins[i]; hour(D_Ahead, r, "ahead margin " + margins[i]); hour(D_Plan, r, "plan margin " + margins[i]); }
	for(uint i = 0; i < 2; ++i) { CombatRules r; r.stationsPerSystem = i + 1; hour(D_Plan, r, "per system " + (i + 1)); }
}
