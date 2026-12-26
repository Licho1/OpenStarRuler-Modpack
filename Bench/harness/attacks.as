// Simulated attacks: a random map with our fleets at the border and enemy systems behind it. Compares ways to choose the attack.
// The choice is the code of the mod, the simulation is a simple model: fights follow the losses and the luck that were measured
// in real fights, the enemy sends all its fleets together when it sees us and when they are strong enough.
// Strength 1 is one fleet, which costs 500.
const double FLEET_COST = 500;
//Acceleration that gives the 88 seconds of a real flight over 6500
const double FLIGHT_ACCEL = 3.36;
const double USUAL_SPACING = 6500;
double SPACING = USUAL_SPACING;
//A hyperdrive jump of a usual fleet: time to charge, speed, and what it costs at which distance
const double JUMP_CHARGE = 15, JUMP_SPEED = 525;
//FTL that we have for one attack, and whether the enemy fleets jump too when they come to help
double ourFTL = 0;
bool enemyJumps = false;
//How long our flight may take
double maxTime = 600;
const uint WIDTH = 6, HEIGHT = 5;

enum Policy {
	P_Never,
	//The choice without AttackChoice.as: only border systems, unimportant planets first, enemy fleets next door do not count
	P_Border,
	//AttackChoice.as, but only border systems
	P_Near,
	P_Choice,
	//We are weaker than the enemy, so we only raid
	P_Raid,
	P_COUNT,
};
//How often we see where an enemy fleet is
double seenShare = 0.4;
array<string> policyNames = {"never", "border", "near", "choice", "raid"};

final class EnemySystem {
	vec3d position;
	uint column = 0;
	double defence = 0;
	double value = 0;
	int level = 0;
	double captureTime = 0;
};

final class EnemyFleet {
	double strength = 0;
	vec3d position;
	//Where and how long ago we saw it
	vec3d seenPosition;
	double age = 0;
};

final class Map {
	array<EnemySystem@> systems;
	array<EnemyFleet@> enemies;
	array<vec3d> ours;
	array<double> strength;
	double luck = 1, luck2 = 1;
	double warning = 0;
	bool seeThem = false;
	double dice = 0;
	bool conquest = true;
};

final class Result {
	double score = 0;
	bool attacked = false, taken = false, kept = false, left = false, beaten = false;
	double ownLost = 0;
};

const CombatRules WORLD;

double flight(const vec3d& a, const vec3d& b) {
	return 2.0 * sqrt(a.distanceTo(b) / FLIGHT_ACCEL);
}

double jumpFlight(const vec3d& a, const vec3d& b) {
	double distance = a.distanceTo(b);
	return distance < 3000.0 ? INFINITY : JUMP_CHARGE + distance / JUMP_SPEED;
}

double enemyFlight(const vec3d& a, const vec3d& b) {
	return enemyJumps ? min(flight(a, b), jumpFlight(a, b)) : flight(a, b);
}

double randomNormal() {
	double s = 0;
	for(uint i = 0; i < 12; ++i)
		s += randomd();
	return s - 6;
}

Map@ makeMap(uint seed, bool conquest = true) {
	randomSeed(seed);
	Map m;
	m.conquest = conquest;
	array<vec3d> border;
	for(uint x = 0; x < WIDTH; ++x) {
		for(uint y = 0; y < HEIGHT; ++y) {
			vec3d p((x + randomd(-0.25, 0.25)) * SPACING, 0, (y + randomd(-0.25, 0.25)) * SPACING);
			if(x < 2) {
				border.insertLast(p);
				continue;
			}
			if(x > 4)
				continue;
			EnemySystem s;
			s.position = p;
			s.column = x - 2;
			s.level = randomd() < 0.5 ? 0 : (randomd() < 0.6 ? 1 : 2);
			s.value = 100.0 + (s.level == 0 ? 0.0 : s.level * randomd(300, 1500));
			s.defence = randomd() < 0.4 ? 0.0 : randomd(0.2, 2.0) * (1 + s.level * 0.5);
			s.captureTime = randomd(60, 150);
			m.systems.insertLast(s);
		}
	}
	uint count = 2 + uint(randomd(0, 6.99));
	double total = 0;
	for(uint i = 0; i < count; ++i) {
		m.ours.insertLast(border[uint(randomd(0, border.length - 0.01))]);
		m.strength.insertLast(randomd(0.7, 1.3));
		total += m.strength[i];
	}
	double theirs = total * (conquest ? randomd(0.4, 1.8) : randomd(1.1, 3.0));
	//Most of them are together. Sometimes they are far away, in another war
	uint groups = 1 + uint(randomd(0, 2.99));
	bool away = randomd() < 0.35;
	for(uint i = 0; i < groups; ++i) {
		EnemyFleet f;
		f.strength = groups == 1 ? theirs : (i == 0 ? theirs * 0.7 : theirs * 0.3 / (groups - 1));
		f.position = away && i == 0 ? vec3d(SPACING * randomd(7, 11), 0, SPACING * randomd(0, 4)) : m.systems[uint(randomd(0, m.systems.length - 0.01))].position;
		f.age = randomd() < seenShare ? 0.0 : randomd(10, 900);
		f.seenPosition = f.position;
		//It flew on after we saw it
		if(f.age > 0 && randomd() < min(f.age / 200.0, 0.9))
			f.position = m.systems[uint(randomd(0, m.systems.length - 0.01))].position;
		m.enemies.insertLast(f);
	}
	m.luck = exp(randomNormal() * 0.177);
	m.luck2 = exp(randomNormal() * 0.177);
	m.warning = randomd(0, 80);
	m.seeThem = randomd() < 0.8;
	m.dice = randomd();
	return m;
}

array<FightOption@>@ optionsFor(Map@ m, EnemySystem@ sys) {
	array<FightOption@> l;
	for(uint i = 0; i < m.ours.length; ++i) {
		FightOption o;
		o.index = i;
		o.strength = m.strength[i];
		o.cost = o.strength * FLEET_COST;
		o.arrival = o.entry = o.flight = flight(m.ours[i], sys.position);
		o.jump = jumpFlight(m.ours[i], sys.position);
		o.jumpCost = 25.0 + 0.45 * sqrt(m.ours[i].distanceTo(sys.position));
		l.insertLast(o);
	}
	shareFTL(l, ourFTL);
	dropLate(l, maxTime);
	l.sortAsc();
	return l;
}

AttackTarget@ targetFor(Map@ m, EnemySystem@ sys) {
	AttackTarget t;
	t.defence = sys.defence;
	t.value = sys.value;
	t.captureTime = sys.captureTime;
	for(uint i = 0; i < m.enemies.length; ++i) {
		EnemyGroup g;
		g.strength = m.enemies[i].strength;
		g.travel = flight(m.enemies[i].seenPosition, sys.position);
		g.age = m.enemies[i].age;
		t.others.insertLast(g);
	}
	t.loss = sys.value - 100.0;
	t.conquest = m.conquest;
	return t;
}

//Strength of the enemy that is in this system now
double visibleIn(Map@ m, EnemySystem@ sys) {
	double s = sys.defence;
	for(uint i = 0; i < m.enemies.length; ++i) {
		if(m.enemies[i].seenPosition.distanceTo(sys.position) < 1)
			s += m.enemies[i].strength;
	}
	return s;
}

//Returns the number of fleets, 0: no attack
uint choose(Map@ m, uint policy, const CombatRules& rules, EnemySystem@& where, double& expected) {
	if(policy == P_Never)
		return 0;
	if(policy == P_Border) {
		double all = 0, totalWeight = 0;
		for(uint i = 0; i < m.strength.length; ++i)
			all += m.strength[i];
		for(uint i = 0; i < m.systems.length; ++i) {
			auto@ sys = m.systems[i];
			double theirs = visibleIn(m, sys);
			if(sys.column != 0 || all < theirs * sqrt(1.5))
				continue;
			double w = 1.0 / (1.0 + sys.level) * (theirs <= 0 ? 2.0 : (all > theirs * 2.0 ? 6.0 : 1.0));
			totalWeight += w;
			if(randomd() < w / totalWeight)
				@where = sys;
		}
		if(where is null)
			return 0;
		auto@ l = optionsFor(m, where);
		double str = 0, theirs = visibleIn(m, where);
		for(uint i = 0; i < l.length; ++i) {
			if(i * 2 >= l.length && str >= theirs * 2.0)
				return i;
			str += l[i].strength;
		}
		return l.length;
	}
	array<AttackPlan@> plans;
	array<EnemySystem@> places;
	for(uint i = 0; i < m.systems.length; ++i) {
		if(policy == P_Near && m.systems[i].column != 0)
			continue;
		plans.insertLast(planAttack(rules, optionsFor(m, m.systems[i]), targetFor(m, m.systems[i])));
		places.insertLast(m.systems[i]);
	}
	int best = pickAttack(rules, plans);
	if(best < 0)
		return 0;
	@where = places[best];
	expected = plans[best].score;
	return plans[best].count;
}

//Our strength and theirs after a fight to the end
void fight(double& ours, double& theirs, double luck) {
	double o = ours * luck;
	if(o > theirs) {
		ours *= 1.0 - expectedLoss(WORLD, o, theirs);
		theirs = 0;
	}
	else {
		theirs *= 1.0 - expectedLoss(WORLD, theirs, o);
		ours = 0;
	}
}

Result@ simulate(Map@ m, EnemySystem@ sys, uint count, const CombatRules& rules) {
	Result r;
	if(count == 0)
		return r;
	r.attacked = true;
	auto@ l = optionsFor(m, sys);
	double ours = 0, cost = 0;
	for(uint i = 0; i < count; ++i) {
		ours += l[i].strength;
		cost += l[i].cost;
	}
	double start = ours, startTheirs = 0;
	double arrival = l[count - 1].arrival;
	if(arrival - l[0].arrival > rules.gatherSpread)
		arrival += rules.gatherApproach;
	double time = arrival;

	//All enemy fleets come together, when they think that they can win
	double help = 0, helpTime = 0;
	for(uint i = 0; i < m.enemies.length; ++i) {
		double t = max(arrival - m.warning, 0.0) + enemyFlight(m.enemies[i].position, sys.position);
		help += m.enemies[i].strength;
		helpTime = max(helpTime, t);
		startTheirs += m.enemies[i].strength;
	}
	bool comes = help > ours * 0.9;
	//Small groups that are in the system fight anyway
	double here = sys.defence;
	for(uint i = 0; i < m.enemies.length; ++i) {
		if(m.enemies[i].position.distanceTo(sys.position) < 1) {
			here += m.enemies[i].strength;
			help -= m.enemies[i].strength;
		}
	}
	startTheirs += sys.defence;
	double theirsHere = here;
	double enemyLost = 0;

	//We see when it is too strong before we go in
	if(winChance(rules, ours, here) < 0.35 && m.seeThem) {
		r.left = true;
		r.score = -cost * (rules.fleetUseCost + rules.fleetTimeCost * time / 60.0);
		return r;
	}
	fight(ours, here, m.luck);
	enemyLost += theirsHere - here;
	time += theirsHere > 0 ? 40.0 : 0.0;
	double done = time + sys.captureTime;
	if(ours <= 0) {
		r.beaten = true;
	}
	else if(comes && help > 0 && helpTime < done) {
		//They come before we have the planet
		if(m.seeThem && winChance(rules, ours, help) < 0.5) {
			r.left = true;
		}
		else {
			double before = help;
			fight(ours, help, m.luck2);
			enemyLost += before - help;
			if(ours > 0)
				r.taken = r.kept = true;
			else
				r.beaten = true;
		}
	}
	else {
		r.taken = true;
		r.kept = !comes || help <= 0 || winChance(rules, ours, help) > 0.5;
	}
	r.ownLost = (start - ours) * FLEET_COST;
	r.score = (r.taken ? sys.value * (r.kept ? 1.0 : rules.raidValueFactor) : 0.0)
		+ enemyLost * FLEET_COST * rules.enemyLossWeight - r.ownLost
		- cost * (rules.fleetUseCost + rules.fleetTimeCost * done / 60.0);
	return r;
}

final class Sum {
	double score = 0, lost = 0;
	uint attacks = 0, taken = 0, kept = 0, left = 0, beaten = 0, deep = 0;
};

Sum@ run(uint policy, const CombatRules& rules, uint maps) {
	Sum s;
	for(uint i = 0; i < maps; ++i) {
		auto@ m = makeMap(i + 1, policy != P_Raid);
		EnemySystem@ where;
		double expected = 0;
		uint count = choose(m, policy, rules, where, expected);
		auto@ r = simulate(m, where, count, WORLD);
		s.score += r.score / maps;
		s.lost += r.ownLost / maps;
		if(r.attacked) s.attacks += 1;
		if(r.taken) s.taken += 1;
		if(r.kept) s.kept += 1;
		if(r.left) s.left += 1;
		if(r.beaten) s.beaten += 1;
		if(r.attacked && where.column != 0) s.deep += 1;
	}
	return s;
}

void show(const string& name, Sum@ s, uint maps) {
	double p = 100.0 / maps;
	print(name + ": score " + int(s.score) + ", attacks " + int(s.attacks * p) + " % (behind the border " + int(s.deep * p) + "), taken " + int(s.taken * p)
		+ ", kept " + int(s.kept * p) + ", left " + int(s.left * p) + ", beaten " + int(s.beaten * p) + ", own losses " + int(s.lost));
}

//Shares FTL between three fleets
void jumps(const CombatRules& rules) {
	array<FightOption@> l;
	for(uint i = 0; i < 3; ++i) {
		FightOption o;
		o.index = i; o.strength = 1; o.cost = FLEET_COST;
		o.arrival = o.entry = o.flight = 300 + i * 50;
		o.jump = 130 - i * 10; o.jumpCost = 100;
		l.insertLast(o);
	}
	l[1].jump = INFINITY;
	check(shareFTL(l, 150) == 50 && l[2].arrival == 110 && l[0].arrival == 300, "the fleet that is there first jumps, the FTL is not enough for the next one");
	check(l[1].arrival == 350, "a fleet without a drive flies");
	l[2].arrival = 400; l[2].jump = 500;
	check(shareFTL(l, 1000) == 900 && l[0].arrival == 130 && l[2].arrival == 400, "nobody pays for a jump that saves no time");
	l[2].joined = true;
	dropLate(l, 200);
	check(l.length == 2 && l[0].index == 0 && l[1].index == 2, "late fleets are left out, but not the ones that are on the way");

}

//Maps with long distances: short flights only, long flights, and long flights with FTL. In the last lines the enemy jumps too, which our choice does not know
void distances(const CombatRules& rules, uint maps) {
	SPACING = USUAL_SPACING * 3.0;
	array<double> scores;
	for(uint enemy = 0; enemy < 2; ++enemy) {
		enemyJumps = enemy == 1;
		for(uint way = 0; way < 4; ++way) {
			maxTime = way == 0 ? 240 : 600;
			ourFTL = way == 2 ? 300 : (way == 3 ? 125 : 0);
			auto@ s = run(P_Choice, rules, maps);
			show("far map" + string(enemyJumps ? ", enemy jumps" : "") + (way == 0 ? ", up to 240 s" : (way == 1 ? ", up to 600 s" : ", up to 600 s, FTL " + int(ourFTL))), s, maps);
			scores.insertLast(s.score);
		}
	}
	SPACING = USUAL_SPACING; maxTime = 600; ourFTL = 0; enemyJumps = false;
	check(scores[1] > scores[0], "long flights are worth it");
	check(scores[2] > scores[1], "and more with FTL");
	check(scores[5] > scores[4] && scores[6] > scores[5], "also when the enemy fleets jump");
}

void main() {
	CombatRules rules;
	singles(rules);
	jumps(rules);
	distances(rules, 3000);
	const uint maps = 3000;
	array<Sum@> sums;
	for(uint p = 0; p < P_COUNT; ++p) {
		sums.insertLast(run(p, rules, maps));
		show(policyNames[p], sums[p], maps);
	}
	check(sums[P_Choice].score > sums[P_Border].score * 1.2, "the choice is better than the old one");
	check(sums[P_Choice].beaten < sums[P_Border].beaten, "and loses fewer groups");
	check(sums[P_Choice].attacks > maps / 2, "and still attacks often");
	check(sums[P_Raid].score > 0 && sums[P_Raid].attacks > maps / 10, "raids of a weaker empire are worth it");
	check(sums[P_Raid].beaten < sums[P_Raid].attacks / 10, "and the fleets come back");
}

//Single cases with a known right answer
void singles(const CombatRules& rules) {
	array<FightOption@> four;
	for(uint i = 0; i < 4; ++i) {
		FightOption o;
		o.strength = 1; o.cost = FLEET_COST; o.arrival = o.entry = 100;
		four.insertLast(o);
	}
	AttackTarget t;
	t.value = t.loss = 1500; t.captureTime = 90; t.defence = 0.5;
	auto@ p = planAttack(rules, four, t);
	check(p.count >= 1 && p.count <= 3, "weakly defended valuable planet: go, but not with everybody (" + p.count + ")");
	EnemyGroup main;
	main.strength = 6; main.travel = 60;
	t.others.insertLast(main);
	check(planAttack(rules, four, t).count == 0, "their main force is near: do not go");
	main.travel = 300;
	auto@ far = planAttack(rules, four, t);
	check(far.count != 0, "their main force is far away: go");
	check(far.score < p.score, "but it is worth less, they take it back");
	t.value = 100;
	check(planAttack(rules, four, t).count <= 2, "a cheap planet is not worth many fleets");
	t.value = 1500; t.defence = 5;
	check(planAttack(rules, four, t).count == 0, "strong static defence: do not go");
	t.defence = 0.5; t.captureTime = 260;
	check(planAttack(rules, four, t).count == 0, "the capture takes too long");
	t.captureTime = 90; main.strength = 1;  main.travel = 20;
	check(planAttack(rules, four, t).count >= 3, "a small group near: go with more fleets");
	//Raids: the enemy is far away, but much stronger than we are
	main.strength = 8; main.travel = 300;
	auto@ raid = planAttack(rules, four, t);
	check(raid.count != 0 && raid.raid && raid.count <= 2, "they can take it back: a raid, and half of the fleets stay (" + raid.count + ")");
	check(raid.worth < t.value * 0.5, "a raid is worth less than the planet");
	t.loss = 0;
	check(planAttack(rules, four, t).count == 0, "also a strong empire does not raid a planet that the enemy does not miss");
	t.loss = 1500; t.conquest = false;
	check(planAttack(rules, four, t).raid, "a weaker empire raids");
	four[0].strength *= 1.06; four[1].strength *= 1.06;
	check(planAttack(rules, four, t).raid, "also when the nearest two of four fleets are slightly stronger than the others");
	four[0].strength /= 1.06; four[1].strength /= 1.06;
	t.raidAllowed = false;
	check(planAttack(rules, four, t).count == 0, "no raid in the pause");
	t.raidAllowed = true; t.loss = 0;
	check(planAttack(rules, four, t).count == 0, "no raid on a planet that the enemy does not miss");
	t.loss = 1500; t.captureTime = 300;
	check(planAttack(rules, four, t).count == 0, "no raid when their main force is back before the planet falls");
	t.captureTime = 90; t.defence = 1.8;
	check(planAttack(rules, four, t).count == 0 && planAttack(rules, four, t).stop == AS_Raid, "no raid that needs all fleets");
	t.defence = 0.5; t.others.length = 0;
	t.conquest = true;
	check(!planAttack(rules, four, t).raid, "without other fleets we keep the planet");
	t.conquest = false;
	auto@ weak = planAttack(rules, four, t);
	check(weak.raid && weak.count != 0 && weak.count <= 2, "a weaker empire only raids");
	array<FightOption@> one;
	one.insertLast(four[0]);
	check(planAttack(rules, one, t).count == 0, "the last fleet stays at home");
	check(planAttack(rules, one, t, 3.0).raid, "the only ready fleet of three raids");
	check(planAttack(rules, one, t, 3.0, 1.0).raid, "also when one of the other two already attacks");
	check(planAttack(rules, one, t, 3.0, 2.0).count == 0, "but not when both others already attack");
	one.insertLast(four[1]);
	check(planAttack(rules, one, t, 2.0).count <= 1, "one of two fleets stays at home");
	t.conquest = true;
	t.supply = 30;
	for(uint i = 0; i < 4; ++i)
		four[i].supply = 12;
	check(planAttack(rules, four, t).count >= 3, "a loyal planet needs the supplies of several fleets");
	t.supply = 60;
	check(planAttack(rules, four, t).count == 0, "not enough supplies for the capture");

	//The scenario raid_away of Bench/combat: a planet of level 3 with loyalty 13 and one fleet, the main force of 7 fleets far away
	AttackTarget rear;
	rear.value = 7000; rear.loss = 2400; rear.captureTime = 180; rear.defence = 1137; rear.conquest = false;
	rear.supply = 13 * 4000 * 1.4;
	EnemyGroup away;
	away.strength = 7 * 1137; away.travel = 480;
	rear.others.insertLast(away);
	array<FightOption@> six;
	for(uint i = 0; i < 6; ++i) {
		FightOption o;
		o.strength = i < 3 ? 1204 : 1137;
		o.cost = FLEET_COST; o.supply = 33500;
		o.arrival = o.entry = 110;
		six.insertLast(o);
	}
	auto@ staged = planAttack(rules, six, rear);
	check((staged.count == 3 || staged.count == 4) && staged.raid, "three or four of six fleets raid the valuable planet behind the border (" + staged.count + ", chance " + fixed(staged.chance, 2) + ")");
	away.travel = 120;
	check(planAttack(rules, six, rear).count == 0, "but not when the main force is near");
	away.travel = 480;
	six.length = 4;
	check(planAttack(rules, six, rear).count == 0, "and two of four fleets do not have the supplies for it");
}

//One number changed at a time
void sweep() {
	const uint maps = 3000;
	array<double> unseen = {0.0, 0.15, 0.3, 0.5, 1.0}, forget = {200, 600, 1200};
	for(uint i = 0; i < unseen.length; ++i) { CombatRules r; r.unseenFleetPart = unseen[i]; show("unseen part " + unseen[i], run(P_Choice, r, maps), maps); }
	for(uint i = 0; i < forget.length; ++i) { CombatRules r; r.unseenFleetTime = forget[i]; show("unseen time " + forget[i], run(P_Choice, r, maps), maps); }
	array<double> warn = {0, 20, 45, 70}, chance = {0.5, 0.6, 0.7, 0.8, 0.9}, margin = {0, 15, 40};
	for(uint i = 0; i < warn.length; ++i) { CombatRules r; r.attackWarning = warn[i]; show("warning " + warn[i], run(P_Choice, r, maps), maps); }
	for(uint i = 0; i < chance.length; ++i) { CombatRules r; r.attackMinChance = chance[i]; show("min chance " + chance[i], run(P_Choice, r, maps), maps); }
	for(uint i = 0; i < margin.length; ++i) { CombatRules r; r.attackMargin = margin[i]; show("margin " + margin[i], run(P_Choice, r, maps), maps); }
	array<double> part = {0.34, 0.5, 0.67, 1.0}, minLoss = {0, 300, 500, 900};
	for(uint i = 0; i < part.length; ++i) { CombatRules r; r.raidFleetPart = part[i]; show("raid part " + part[i], run(P_Raid, r, maps), maps); }
	for(uint i = 0; i < minLoss.length; ++i) { CombatRules r; r.raidMinLoss = minLoss[i]; show("raid min loss " + minLoss[i], run(P_Raid, r, maps), maps); }
}
