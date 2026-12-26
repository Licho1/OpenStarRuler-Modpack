// Defence stations: single cases, and an empire that is attacked again and again for one hour, with different ways to spend the money.
const double FLEET = 1137;
//What we do not know about real games: how many empires have a warehouse, and how often another construction empties the store in one
//budget cycle. An idle factory fills the store with its labor.
const double WAREHOUSE = 0.6, STORE = 100, BUSY = 0.35, LABOR = 0.25;
const array<int> SIZES = {64, 96, 128, 192, 256, 384, 512};

//The ready-made station of the game, scaled to other sizes. Measured with size 128: strength 1995, money 321, labor 18, upkeep 42.
StationKind@ kind(int size) {
	StationKind k;
	k.size = size; k.strength = 15.6 * size; k.cost = 2.5 * size; k.labor = 0.1414 * size; k.upkeep = 3.7 * sqrt(double(size));
	return k;
}

DefenceSite@ site(double value, double danger, double attack, double defence = 0) {
	DefenceSite s;
	s.value = value; s.danger = danger; s.attack = attack; s.defence = defence;
	return s;
}

DefenceMeans@ rich(double stored = 0) {
	DefenceMeans m;
	m.money = 3000; m.upkeep = 500; m.laborIncome = LABOR; m.fleetStrength = FLEET;
	m.laborStored = stored; m.laborStorage = STORE;
	for(uint i = 0; i < SIZES.length; ++i)
		m.kinds.insertLast(kind(SIZES[i]));
	return m;
}

DefenceChoice@ single(const CombatRules& rules, DefenceSite@ s, DefenceMeans@ m) {
	array<DefenceSite@> l;
	l.insertLast(s);
	return planStation(rules, l, m);
}

int size(DefenceChoice@ c) { return c.kind is null ? 0 : c.kind.size; }

void singles(CombatRules& rules) {
	auto@ m = rich();
	auto@ c = single(rules, site(4000, 0.5, 2 * FLEET), m);
	check(c.site == 0 && c.kind.strength >= FLEET, "a valuable planet at the front gets a strong station (size " + size(c) + ")");
	check(single(rules, site(100, 0.5, 2 * FLEET), m).site < 0, "a food planet gets nothing");
	check(single(rules, site(4000, 0.02, 2 * FLEET), m).site < 0, "nor a planet far behind the front");
	check(single(rules, site(4000, 0.5, 20 * FLEET), m).site < 0, "nor when no station can stop the attack");
	check(single(rules, site(4000, 0.5, FLEET, 6 * FLEET), m).site < 0, "nor when the defence is strong already");
	auto@ full = site(4000, 0.5, 2 * FLEET);
	full.stations = rules.stationsPerSystem;
	check(single(rules, full, m).site < 0, "a limit per system");
	m.upkeep = 20;
	check(single(rules, site(4000, 0.5, 2 * FLEET), m).site < 0, "no upkeep left");
	@m = rich(); m.money = 150;
	check(single(rules, site(4000, 0.5, FLEET), m).site < 0, "nothing that we cannot pay");

	//Stored labor, measured in the game: 18 labor in 10 s with an income of 100 labor per minute
	DefenceMeans fast;
	fast.laborIncome = 100.0 / 60.0;
	check(abs(laborTime(rules, fast, 18.1) - 10.9) < 0.1, "labor without a store");
	check(abs(laborTime(rules, rich(100), 18.1) - 18.1 / (100.0 / 60.0 + LABOR)) < 0.1, "a full store gives its labor in one minute, not at once");
	check(laborTime(rules, rich(100), 200) > 60 + 80 / LABOR, "and is empty then");
	check(laborTime(rules, rich(5), 18.1) > 40, "an almost empty store does not help");

	//Battles
	auto@ now = site(4000, 1, 2 * FLEET);
	now.enemyIn = 30; now.deadline = 120;
	check(single(rules, now, rich(100)).site == 0, "stored labor: ready before the enemy is here");
	check(single(rules, now, rich(0)).site < 0, "no stored labor: too late");
	now.enemyIn = 0; now.deadline = 90;
	check(single(rules, now, rich(100)).site == 0, "under the guns of an enemy that is here only what is finished in 10 s");
	now.laborFactor = 2;
	check(single(rules, now, rich(100)).site < 0, "nothing when the factory is two systems away and needs 20 s");
	@m = rich(100); m.laborIncome = 1.0;
	now.laborFactor = 1;
	now.deadline = 8;
	check(single(rules, now, m).site < 0, "too late: nothing");
	//Fight chain_travel d6-1 of Bench/combat: 591 against 4490, destroyed after about 28 s
	check(abs(holdTime(rules, 591, 4490) - 28) < 3, "how long a small station holds out alone");
	check(holdTime(rules, 2 * FLEET, FLEET) == INFINITY, "a stronger one wins");
	@now = site(4000, 1, 2 * FLEET);
	now.help = 2 * FLEET; now.enemyIn = 40; now.deadline = 130; now.helpIn = 190;
	auto@ joint = single(rules, now, rich(100));
	check(joint.site == 0, "a station that saves the planet until our fleets come (size " + size(joint) + ", " + int(joint.buildTime) + " s)");
	now.cover = 0.05;
	check(single(rules, now, rich(100)).site < 0, "not when almost all of the value lies at the other planets");

	//Ahead of an attack
	array<DefenceSite@> one = {site(7000, 0.5, 2 * FLEET)};
	@m = rich(); m.money = 900;
	one[0].exposed = true;
	auto@ spare = planStationAhead(rules, one, m);
	check(spare.site == 0 && spare.kind.cost <= 450 && spare.kind.size >= 128, "ahead of an attack at the border, for the money that we can spare");
	one[0].stations = 1;
	check(planStationAhead(rules, one, m).site < 0, "only one ahead");
	one[0].stations = 0;
	@m = rich();
	array<DefenceSite@> two = {site(1500, 0.3, 2 * FLEET), site(5000, 0.5, 2 * FLEET)};
	check(planStation(rules, two, m).site == 1, "the most valuable site first");
	for(int d = 0; d < 4; ++d) {
		CombatRules r;
		r.setDifficulty(d);
		auto@ x = single(r, site(5000, 0.5, 2 * FLEET), m);
		check((x.site < 0) == (d == 0), "only Easy builds no stations");
		check(r.stationsPerBattle == uint(d == 0 ? 0 : (d == 1 ? 1 : 2)) && r.stationsPerSystem == r.stationsPerBattle, "at most one station on Normal, two on Hard");
		print("difficulty " + d + ": size " + size(x) + ", strength " + fixed(x.kind is null ? 0.0 : x.kind.strength / FLEET, 1) + " fleets, time " + int(x.buildTime) + " s");
	}
}

//ahead: only before an attack, battle: only when the enemy is on the way or here, plan: both,
//endless: like battle, but the labor store is always full
enum DefPolicy { D_None, D_Ahead, D_Battle, D_Plan, D_Endless, D_Anywhere, D_COUNT };
array<string> policyNames = {"none", "ahead", "battle", "plan", "endless", "anywhere"};

final class Result {
	double net = 0, lost = 0, spent = 0, stations = 0, empty = 0, attacks = 0;
};

//What stands in a system
final class Built {
	array<StationKind@> stations;
	double upkeep = 0;
};

//One hour is 20 budget cycles. Counts the money that we have won or lost against an empire that nobody attacks.
//feints: chance per cycle and exposed system that an enemy comes, waits until we have spent something, and leaves
void empire(uint seed, uint policy, const CombatRules& rules, Result& res, double feints) {
	randomSeed(seed);
	array<DefenceSite@> sites;
	array<double> truth;
	uint count = 6 + uint(randomd(0, 10));
	double income = 0;
	double enemy = FLEET * randomd(1, 5), ours0 = enemy * randomd(0.4, 1.4);
	double storage = randomd() < WAREHOUSE ? STORE : 0.0, store = storage;
	for(uint i = 0; i < count; ++i) {
		int level = randomd() < 0.5 ? 0 : (randomd() < 0.6 ? 1 : (randomd() < 0.6 ? 2 : 3));
		array<double> perCycle = {-80, 250, 500, 800};
		income += perCycle[level];
		auto@ s = site(100 + max(perCycle[level], 0.0) * 5, 0, enemy * 0.5);
		s.help = ours0 * 0.5;
		//Some systems are far away from our fleets
		s.helpIn = randomd(20, 160);
		s.cover = randomd(0.5, 1.0);
		s.laborFactor = 1.0 + 0.5 * int(randomd(0, 3.99));
		double r = randomd();
		s.danger = r < 0.25 ? rules.dangerWar : (r < 0.5 ? rules.dangerWar * rules.dangerFar : 0.0);
		s.exposed = r < 0.25;
		sites.insertLast(s);
		//Real attacks per cycle do not follow our guess exactly
		truth.insertLast(s.danger * randomd(0.3, 1.7) / rules.stationCycles);
	}
	income = max(income, 400.0);
	array<bool> ours(count, true);
	array<Built@> built;
	for(uint i = 0; i < count; ++i)
		built.insertLast(Built());
	double upkeep = 0;
	DefenceMeans m;
	for(uint i = 0; i < SIZES.length; ++i)
		m.kinds.insertLast(kind(SIZES[i]));
	m.laborIncome = LABOR; m.fleetStrength = FLEET; m.laborStorage = storage;
	for(uint c = 0; c < 20; ++c) {
		//The same dice for every policy
		bool busy = randomd() < BUSY;
		store = policy == D_Endless ? storage : (busy ? 0.0 : min(store + LABOR * 180.0, storage));
		m.money = max(income, 300.0) * 0.25;
		m.upkeep = income * rules.stationIncomePart - upkeep;
		m.laborStored = store;
		if(policy == D_Ahead || policy == D_Plan || policy == D_Anywhere) {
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
				buy(rules, d.kind, sites[d.site], built[d.site], m, upkeep, res);
				store = max(store - d.kind.labor * sites[d.site].laborFactor, 0.0);
			}
		}
		res.net -= upkeep;
		res.spent += upkeep;
		for(uint i = 0; i < count; ++i) {
			double dice = randomd(), strength = enemy * randomd(0.25, 0.9), luck = randomd(), help = randomd() < 0.6 ? ours0 * randomd(0.3, 1.0) : 0.0;
			//In half of the attacks we see the enemy on the way
			double enemyIn = randomd() < 0.5 ? randomd(20, 90) : 0.0, helpIn = sites[i].helpIn * randomd(0.7, 1.3) + enemyIn * 0.5, fall = randomd(60, 190);
			bool near = randomd() < sites[i].cover, feint = randomd() < feints && sites[i].exposed;
			if(!ours[i] || (dice > truth[i] && !feint))
				continue;
			bool real = dice <= truth[i];
			//A fleet does not attack a station that it sees and that is stronger, and an attacked system is attacked again more often
			if(real && strength < sites[i].defence)
				continue;
			if(real) {
				truth[i] = min(truth[i] * 2.0, 0.3);
				res.attacks += 1;
			}
			sites[i].danger = min(sites[i].danger + rules.dangerAttacked, 1.0);
			sites[i].exposed = true;
			double ready = 0, defence = sites[i].defence;
			if(policy == D_Battle || policy == D_Plan || policy == D_Endless) {
				double time = rules.reactionDelay;
				for(uint n = 0; n < rules.stationsPerBattle; ++n) {
					DefenceSite s = sites[i];
					s.danger = 1;
					s.attack = strength;
					s.help = help;
					s.fall = fall;
					//In a battle we know which planet they attack
					s.cover = 1;
					s.deadline = enemyIn + fall - time;
					s.enemyIn = max(enemyIn - time, 0.0);
					s.helpIn = max(helpIn - time, 0.0);
					array<DefenceSite@> l;
					l.insertLast(s);
					m.upkeep = income * rules.stationIncomePart - upkeep;
					m.laborStored = store;
					auto@ d = planStation(rules, l, m);
					if(d.site < 0) {
						if(n == 0 && store < 30 && storage > 0)
							res.empty += 1;
						break;
					}
					store = max(store - min(storeRate(rules, m) * d.buildTime, store), 0.0);
					bool fire = time + d.buildTime + rules.stationStartTime > enemyIn;
					buy(rules, d.kind, sites[i], built[i], m, upkeep, res);
					defence += d.kind.strength * (fire ? rules.stationUnderFirePart : 1.0);
					time += d.buildTime + rules.stationStartTime;
					ready = time;
				}
			}
			if(!real)
				continue;
			//Stations at another planet do not help
			double fight = near ? defence : 0.0;
			double start = max(ready, enemyIn), hold = holdTime(rules, fight, strength);
			//Our fleets come too late, or do not go into a fight that they lose
			if(helpIn > start + hold + fall)
				help = 0;
			if(help > 0 && fight > 0 && hold < helpIn - start) {
				double rest = sqrt(sqr(strength) - sqr(fight));
				res.net += (strength - rest) * rules.fleetStrengthCost * rules.enemyLossWeight;
				strength = rest;
				fight = 0;
				clear(rules, sites[i], built[i], upkeep);
			}
			if(help > 0 && winChance(rules, fight + help, strength) < 0.4)
				help = 0;
			double all = fight + help;
			res.net += attackDamage(rules, all, strength) - expectedLoss(rules, all, strength) * help * rules.fleetStrengthCost;
			if(luck < winChance(rules, all, strength))
				continue;
			ours[i] = false;
			res.net -= sites[i].value;
			res.lost += 1;
			clear(rules, sites[i], built[i], upkeep);
		}
	}
}

void buy(const CombatRules& rules, StationKind@ k, DefenceSite@ s, Built@ b, DefenceMeans@ m, double& upkeep, Result& res) {
	b.stations.insertLast(k);
	b.upkeep += k.upkeep;
	upkeep += k.upkeep;
	s.stations += 1;
	s.defence += k.strength;
	m.money -= k.cost;
	res.spent += k.cost;
	res.net -= k.cost;
	res.stations += 1;
}

void clear(const CombatRules& rules, DefenceSite@ s, Built@ b, double& upkeep) {
	upkeep -= b.upkeep;
	b.upkeep = 0;
	b.stations.length = 0;
	s.stations = 0;
	s.defence = 0;
}

double hour(uint policy, const CombatRules& rules, const string& name, double feints = 0) {
	const uint n = 1000;
	Result r;
	for(uint i = 0; i < n; ++i)
		empire(i + 1, policy, rules, r, feints);
	print(name + ": money " + int(r.net / n) + ", planets lost " + fixed(r.lost / n, 2) + " in " + fixed(r.attacks / n, 1) + " attacks, spent " + int(r.spent / n) + " on "
		+ fixed(r.stations / n, 1) + " stations, store empty " + fixed(r.empty / n, 1) + " times");
	return r.net / n;
}

void main() {
	CombatRules rules;
	rules.setDifficulty(2);
	singles(rules);
	array<double> net;
	for(uint p = 0; p < D_COUNT; ++p)
		net.insertLast(hour(p, rules, policyNames[p]));
	check(net[D_Battle] > net[D_None], "stations in a battle save more than they cost");
	check(net[D_Battle] > net[D_Ahead] && net[D_Plan] > net[D_Ahead], "and more than stations that we build only before an attack");
	check(net[D_Endless] > net[D_Battle], "an empty store makes them weaker");
	check(net[D_Plan] > net[D_Anywhere], "the place matters");
}

void sweep() {
	array<string> names = {"Easy", "Normal", "Hard", "above"};
	array<uint> show = {D_None, D_Ahead, D_Battle, D_Plan};
	for(int d = 0; d < 4; ++d) {
		CombatRules r;
		r.setDifficulty(d);
		for(uint p = 0; p < show.length; ++p)
			hour(show[p], r, names[d] + " " + policyNames[show[p]]);
	}
	array<double> feints = {0, 0.1, 0.3};
	for(uint i = 0; i < feints.length; ++i) {
		CombatRules r; r.setDifficulty(2);
		hour(D_None, r, "feints " + feints[i] + " none", feints[i]);
		hour(D_Battle, r, "feints " + feints[i] + " battle", feints[i]);
	}
	array<double> part = {0.02, 0.05, 0.08, 0.12, 0.2}, fleets = {0.5, 1, 2, 3, 5}, margins = {0, 0.5, 1, 2, 4}, fire = {0, 12, 20};
	for(uint i = 0; i < part.length; ++i) { CombatRules r; r.setDifficulty(2); r.stationIncomePart = part[i]; hour(D_Battle, r, "income part " + part[i] + " battle"); }
	for(uint i = 0; i < fleets.length; ++i) { CombatRules r; r.setDifficulty(2); r.stationMaxFleets = fleets[i]; hour(D_Battle, r, "at most fleets " + fleets[i] + " battle"); }
	for(uint i = 0; i < margins.length; ++i) { CombatRules r; r.setDifficulty(2); r.stationExposedMargin = margins[i]; hour(D_Ahead, r, "ahead margin " + margins[i]); hour(D_Plan, r, "plan margin " + margins[i]); }
	for(uint i = 0; i < fire.length; ++i) { CombatRules r; r.setDifficulty(2); r.stationUnderFireTime = fire[i]; hour(D_Battle, r, "under fire " + fire[i] + " battle"); }
}
