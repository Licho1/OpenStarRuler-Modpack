// Attack with all fleets, or keep some at home? Plays wars of 40 minutes on random maps, with both sides and all fleets.
// Our choices are the code of the mod: AttackChoice.as, Recall.as and BattleJudge.as. The enemy follows simple rules of a player.
// Fights use the model of fights.as. Strength 1 is one fleet, which costs 500.
const double FLEET_COST = 500;
const double FLIGHT_ACCEL = 3.36;
const double SPACING = 6500;
const double STEP = 4;
const double WAR = 2400;
//Fleets at one of their own places get new support ships: part of the full strength per second
const double REPAIR = 0.002;

enum Way {
	//No way back is counted. Raids with 70 % of the fleets at most, two attacks only when one more fleet is free, a siege calls fleets back at any price
	W_Limit,
	//Everybody may attack, nobody comes back
	W_AllIn,
	//Everybody may attack, and Recall.as decides who comes back
	W_Recall,
	//The same, but raids are limited to 70 %: the enemy is stronger there and only waits for an empty home
	W_RecallRaid,
	W_COUNT
};
array<string> wayNames = {"limit", "all in", "all in, recall", "recall, small raids"};

enum Enemy {
	//Only helps its own planets
	E_Defends,
	//Attacks our most valuable planet when our fleets are away
	E_Counter,
	//The same, and a small group flies to other planets and turns around
	E_Feint,
	//Attacks all the time
	E_Attacks,
	E_COUNT
};
array<string> enemyNames = {"defends", "counterattacks", "feints", "attacks"};

final class Place {
	vec3d position;
	bool ours = false;
	bool home = false;
	double value = 0;
	double hold = 0;
	double guard = 0;
	//Part of the siege that is done
	double siege = 0;
	//When we saw an attack on it for the first time
	Reaction seen;
	double pause = 0;
};

enum Task { T_Idle, T_Attack, T_Defend };

final class Fleet {
	bool ours = false;
	double full = 1;
	double strength = 1;
	vec3d from;
	Place@ to;
	double start = 0;
	double arrival = 0;
	uint task = T_Idle;
	double attackValue = 0;
	bool feint = false;
	bool here() const { return gameTime >= arrival; }
	vec3d where() const {
		if(here())
			return to.position;
		double part = (gameTime - start) / max(arrival - start, 0.01);
		part = part < 0.5 ? 2.0 * part * part : 1.0 - 2.0 * (1.0 - part) * (1.0 - part);
		return from + (to.position - from) * part;
	}
	void go(Place@ target, uint newTask, double when = 0) {
		if(to is target) {
			task = newTask;
			return;
		}
		vec3d now = where();
		from = now;
		@to = target;
		start = gameTime;
		arrival = max(gameTime + flight(now, target.position), when);
		task = newTask;
	}
};

double flight(const vec3d& a, const vec3d& b) {
	return 2.0 * sqrt(a.distanceTo(b) / FLIGHT_ACCEL);
}

final class War {
	array<Place@> places;
	array<Fleet@> fleets;
	uint way = 0, enemy = 0;
	double score = 0, won = 0, lost = 0, ownLost = 0, theirLost = 0;
	uint attacks = 0, recalls = 0, big = 0, homes = 0;
	double nextAttack = 0, nextEnemy = 0, nextFeint = 0;
	double warning = 0;
	array<double> luck;
};

War@ makeWar(uint seed, uint way, uint enemy) {
	randomSeed(seed);
	War w;
	w.way = way;
	w.enemy = enemy;
	for(uint x = 0; x < 5; ++x) {
		for(uint y = 0; y < 4; ++y) {
			Place p;
			p.position = vec3d((x + randomd(-0.25, 0.25)) * SPACING, 0, (y + randomd(-0.25, 0.25)) * SPACING);
			p.ours = x < 2;
			uint level = randomd() < 0.5 ? 0 : (randomd() < 0.6 ? 1 : 2);
			p.value = 100.0 + level * randomd(300, 1500);
			p.guard = p.ours ? 0.0 : (randomd() < 0.4 ? 0.0 : randomd(0.2, 1.0) * (1 + level * 0.5));
			p.hold = randomd(80, 150) + level * 30.0;
			w.places.insertLast(p);
		}
	}
	w.places[1].home = true;
	w.places[1].value = 6000;
	w.places[1].hold = 240;
	uint count = 3 + uint(randomd(0, 3.99));
	double total = 0;
	for(uint i = 0; i < count; ++i) {
		Fleet f;
		f.ours = true;
		f.full = f.strength = randomd(0.7, 1.3);
		total += f.full;
		@f.to = w.places[4 + uint(randomd(0, 3.99))];
		w.fleets.insertLast(f);
	}
	double theirs = total * randomd(0.4, 1.4);
	uint groups = 2 + uint(randomd(0, 1.99));
	for(uint i = 0; i < groups; ++i) {
		Fleet f;
		f.full = f.strength = i == 0 ? theirs * 0.75 : theirs * 0.25 / (groups - 1);
		f.feint = i == groups - 1;
		@f.to = w.places[12 + uint(randomd(0, 7.99))];
		w.fleets.insertLast(f);
	}
	for(uint i = 0; i < w.places.length; ++i)
		w.luck.insertLast(exp(normal() * 0.177));
	w.warning = randomd(10, 60);
	w.nextAttack = randomd(0, 60);
	return w;
}

double normal() {
	double s = 0;
	for(uint i = 0; i < 12; ++i)
		s += randomd();
	return s - 6;
}

double strengthAt(War& w, Place@ p, bool ours) {
	double s = p.ours == ours ? p.guard : 0.0;
	for(uint i = 0; i < w.fleets.length; ++i) {
		auto@ f = w.fleets[i];
		if(f.ours == ours && f.strength > 0 && f.to is p && f.here())
			s += f.strength;
	}
	return s;
}

void lose(War& w, Place@ p, bool ours, double amount) {
	double all = strengthAt(w, p, ours);
	if(all <= 0)
		return;
	double part = min(amount / all, 1.0);
	if(p.ours == ours)
		p.guard *= 1.0 - part;
	for(uint i = 0; i < w.fleets.length; ++i) {
		auto@ f = w.fleets[i];
		if(f.ours != ours || f.to !is p || !f.here() || f.strength <= 0)
			continue;
		double gone = f.strength * part;
		if(f.strength - gone < f.full * 0.05)
			gone = f.strength;
		f.strength -= gone;
		if(ours)
			w.ownLost += gone;
		else
			w.theirLost += gone;
	}
}

//Fights, sieges and repairs of one step
void world(War& w, const CombatRules& rules) {
	for(uint i = 0; i < w.places.length; ++i) {
		auto@ p = w.places[i];
		double a = strengthAt(w, p, true), b = strengthAt(w, p, false);
		if(a > 0 && b > 0) {
			double both = pow(a + b, 2.0 - rules.lossExponent) * rules.lossSpeed * STEP;
			lose(w, p, true, both * pow(b, rules.lossExponent - 1.0) / w.luck[i]);
			lose(w, p, false, both * pow(a, rules.lossExponent - 1.0) * w.luck[i]);
			continue;
		}
		double attackers = p.ours ? b : a;
		if(attackers <= 0) {
			p.siege = max(p.siege - STEP / p.hold, 0.0);
			continue;
		}
		p.siege += STEP / p.hold;
		if(p.siege < 1.0)
			continue;
		p.siege = 0;
		p.ours = !p.ours;
		p.guard = 0;
		if(p.ours) {
			w.won += p.value;
		}
		else {
			w.lost += p.value;
			if(p.home)
				w.homes += 1;
		}
	}
	for(uint i = 0; i < w.fleets.length; ++i) {
		auto@ f = w.fleets[i];
		if(f.strength > 0 && f.here() && f.to.ours == f.ours && strengthAt(w, f.to, !f.ours) <= 0)
			f.strength = min(f.strength + f.full * REPAIR * STEP, f.full);
	}
}

Place@ nearest(War& w, const vec3d& from, bool ours) {
	Place@ best;
	for(uint i = 0; i < w.places.length; ++i) {
		auto@ p = w.places[i];
		if(p.ours == ours && strengthAt(w, p, !ours) <= 0 && (best is null || p.position.distanceTo(from) < best.position.distanceTo(from)))
			@best = p;
	}
	return best;
}

void goHome(War& w, Fleet@ f) {
	auto@ p = nearest(w, f.where(), f.ours);
	f.task = T_Idle;
	if(p !is null)
		f.go(p, T_Idle);
}

//Enemy strength that is at the place, or that comes in this time
double coming(War& w, Place@ p, bool ours, double time, double& first) {
	double s = 0;
	first = INFINITY;
	for(uint i = 0; i < w.fleets.length; ++i) {
		auto@ f = w.fleets[i];
		if(f.ours != ours || f.strength <= 0 || f.to !is p || f.arrival > gameTime + time)
			continue;
		s += f.strength;
		first = min(first, max(f.arrival - gameTime, 0.0));
	}
	return s;
}

void enemyMoves(War& w) {
	double main = 0;
	double away = 0, all = 0;
	for(uint i = 0; i < w.fleets.length; ++i) {
		auto@ f = w.fleets[i];
		if(!f.ours) {
			//Leaves when it loses
			if(f.strength > 0 && f.here() && !f.to.ours && f.task != T_Idle && strengthAt(w, f.to, true) <= 0)
				f.task = T_Idle;
			if(f.strength > 0 && f.here() && strengthAt(w, f.to, true) > strengthAt(w, f.to, false) * 1.3)
				goHome(w, f);
			if(f.strength > 0)
				main += f.strength;
			continue;
		}
		all += f.strength;
		if(f.task == T_Attack)
			away += f.strength;
	}
	if(gameTime < w.nextEnemy)
		return;
	w.nextEnemy = gameTime + 10.0;
	//Help for own places
	for(uint i = 0; i < w.places.length; ++i) {
		auto@ p = w.places[i];
		if(p.ours)
			continue;
		double first = 0;
		double theirs = coming(w, p, true, w.warning, first);
		if(theirs <= 0 || main < theirs * 0.9)
			continue;
		for(uint n = 0; n < w.fleets.length; ++n) {
			auto@ f = w.fleets[n];
			if(!f.ours && f.strength > 0 && (f.task == T_Idle || w.enemy == E_Defends))
				f.go(p, T_Defend);
		}
	}
	if(w.enemy == E_Defends)
		return;
	for(uint n = 0; n < w.fleets.length; ++n) {
		auto@ f = w.fleets[n];
		if(f.ours || f.strength <= 0)
			continue;
		if(w.enemy == E_Feint && f.feint) {
			//Turns around when it is almost there
			if(!f.here() && f.to.ours && f.arrival - gameTime < 15.0)
				goHome(w, f);
			else if(f.here() && gameTime > w.nextFeint) {
				w.nextFeint = gameTime + 200.0;
				Place@ goal;
				for(uint i = 0; i < w.places.length; ++i) {
					if(w.places[i].ours && (goal is null || randomd() < 0.4))
						@goal = w.places[i];
				}
				if(goal !is null)
					f.go(goal, T_Attack);
			}
			continue;
		}
		if(f.task != T_Idle || !f.here() || f.strength < f.full * 0.6)
			continue;
		if(w.enemy != E_Attacks && away < all * 0.5)
			continue;
		Place@ goal;
		double best = 0;
		for(uint i = 0; i < w.places.length; ++i) {
			auto@ p = w.places[i];
			if(!p.ours || strengthAt(w, p, true) > f.strength * 0.8)
				continue;
			double score = p.value / (60.0 + flight(f.where(), p.position));
			if(score > best) {
				best = score;
				@goal = p;
			}
		}
		if(goal !is null)
			f.go(goal, T_Attack);
	}
}

FightOption@ optionTo(Fleet@ f, uint index, Place@ p) {
	FightOption o;
	o.index = index;
	o.strength = f.strength;
	o.cost = f.strength * FLEET_COST;
	o.arrival = f.to is p ? max(f.arrival - gameTime, 0.0) : flight(f.where(), p.position);
	o.entry = o.flight = o.arrival;
	o.here = f.to is p && f.here();
	o.joined = f.to is p && f.task == T_Defend;
	return o;
}

void defend(War& w, const CombatRules& rules) {
	for(uint i = 0; i < w.places.length; ++i) {
		auto@ p = w.places[i];
		double comesIn = 0;
		//A human sees where they fly, and so does ThreatMap.as
		double theirs = p.ours ? coming(w, p, false, w.warning, comesIn) : 0.0;
		if(!p.seen.ready(rules, theirs > 0)) {
			if(theirs <= 0) {
				for(uint n = 0; n < w.fleets.length; ++n) {
					if(w.fleets[n].ours && w.fleets[n].task == T_Defend && w.fleets[n].to is p)
						w.fleets[n].task = T_Idle;
				}
			}
			continue;
		}
		double deadline = comesIn + p.hold * (1.0 - p.siege);
		bool siege = comesIn <= 0;
		array<FightOption@> free, all;
		double busyCost = 0, busyBack = 0, attackValue = 0, attackStrength = 0;
		Place@ goal;
		for(uint n = 0; n < w.fleets.length; ++n) {
			auto@ f = w.fleets[n];
			if(!f.ours || f.strength <= 0 || (f.task == T_Defend && f.to !is p))
				continue;
			auto@ o = optionTo(f, n, p);
			if(f.task != T_Attack) {
				if(f.strength > f.full * 0.4) {
					free.insertLast(o);
					all.insertLast(o);
				}
				continue;
			}
			//One attack is asked at a time
			if(goal !is null && f.to !is goal)
				continue;
			@goal = f.to;
			all.insertLast(o);
			busyCost += o.cost;
			busyBack = max(busyBack, o.arrival);
			attackValue = f.attackValue;
			attackStrength += f.strength;
		}
		array<FightOption@>@ use = free;
		free.sortAsc();
		all.sortAsc();
		auto@ plan = planFight(rules, free, theirs, p.value, deadline, p.home);
		if(goal !is null && w.way == W_Limit) {
			if(siege && goal.siege < 0.75) {
				@use = all;
				@plan = planFight(rules, all, theirs, p.value, deadline, p.home);
			}
		}
		else if(goal !is null && w.way >= W_Recall) {
			auto@ both = planFight(rules, all, theirs, p.value, deadline, p.home);
			RecallQuestion q;
			q.deadline = deadline;
			q.back = busyBack;
			double there = 0;
			double enemyThere = strengthAt(w, goal, false);
			if(strengthAt(w, goal, true) > 0 && enemyThere <= 0)
				q.captureLeft = goal.hold * (1.0 - goal.siege);
			q.attackScore = fightScore(rules, attackStrength, enemyThere, attackValue, busyCost);
			q.leaveCost = strengthAt(w, goal, true) > 0 && enemyThere > 0 ? busyCost * rules.withdrawLoss : 0.0;
			q.without = plan.count == 0 ? 0.0 : plan.score;
			q.withThem = both.count == 0 ? 0.0 : both.score;
			q.cost = busyCost;
			if(p.home && plan.score < 0)
				q.without = -p.value * 0.5;
			if(decideRecall(rules, q) == RA_Leave) {
				w.recalls += 1;
				@use = all;
				@plan = both;
			}
		}
		for(uint n = 0; n < plan.count; ++n)
			w.fleets[use[n].index].go(p, T_Defend);
		for(uint n = plan.count; n < use.length; ++n) {
			auto@ f = w.fleets[use[n].index];
			if(f.task == T_Defend && f.to is p)
				goHome(w, f);
		}
	}
}

void attack(War& w, const CombatRules& rules) {
	double total = 0, away = 0;
	uint ready = 0;
	bool attacking = false;
	for(uint n = 0; n < w.fleets.length; ++n) {
		auto@ f = w.fleets[n];
		if(!f.ours || f.strength <= 0)
			continue;
		total += f.strength;
		if(f.task == T_Attack) {
			attacking = true;
			away += f.strength;
			if(f.to.ours || (f.here() && winChance(rules, strengthAt(w, f.to, true), strengthAt(w, f.to, false)) < 0.35))
				goHome(w, f);
			continue;
		}
		if(f.task == T_Idle) {
			if(f.here() && !f.to.ours)
				goHome(w, f);
			if(f.strength > f.full * 0.75)
				ready += 1;
		}
	}
	if(gameTime < w.nextAttack || ready == 0)
		return;
	w.nextAttack = gameTime + 20.0;
	if(w.way == W_Limit && attacking && ready <= 1)
		return;
	array<AttackPlan@> plans;
	array<Place@> goals;
	array<array<FightOption@>> options;
	for(uint i = 0; i < w.places.length; ++i) {
		auto@ p = w.places[i];
		if(p.ours)
			continue;
		bool busy = false;
		array<FightOption@> l;
		for(uint n = 0; n < w.fleets.length; ++n) {
			auto@ f = w.fleets[n];
			if(!f.ours || f.strength <= 0)
				continue;
			if(f.to is p)
				busy = true;
			if(f.task == T_Idle && f.strength > f.full * 0.75)
				l.insertLast(optionTo(f, n, p));
		}
		if(busy)
			continue;
		l.sortAsc();
		AttackTarget t;
		t.defence = p.guard;
		t.value = p.value;
		t.loss = p.value - 100.0;
		t.captureTime = p.hold;
		for(uint n = 0; n < w.fleets.length; ++n) {
			auto@ f = w.fleets[n];
			if(f.ours || f.strength <= 0)
				continue;
			if(f.to is p && f.here()) {
				t.defence += f.strength;
				continue;
			}
			EnemyGroup g;
			g.strength = f.strength;
			g.travel = flight(f.where(), p.position);
			g.age = (n + uint(gameTime / 200.0)) % 2 == 0 ? 0.0 : 200.0;
			t.others.insertLast(g);
		}
		plans.insertLast(planAttack(rules, l, t, total, away));
		goals.insertLast(p);
		options.insertLast(l);
	}
	int best = pickAttack(rules, plans);
	if(best < 0)
		return;
	w.attacks += 1;
	auto@ plan = plans[best];
	if(plan.strength + away > total * 0.71)
		w.big += 1;
	double when = gameTime + options[best][plan.count - 1].arrival;
	for(uint n = 0; n < plan.count; ++n) {
		auto@ f = w.fleets[options[best][n].index];
		f.go(goals[best], T_Attack, when);
		f.attackValue = plan.worth;
	}
}

final class Sums {
	double score = 0, won = 0, lost = 0, ownLost = 0, theirLost = 0, attacks = 0, recalls = 0, big = 0, homes = 0;
};

Sums@ play(uint way, uint enemy, const CombatRules& given, uint count) {
	CombatRules rules = given;
	if(way != W_Limit && way < W_RecallRaid)
		rules.raidFleetPart = 1.0;
	Sums s;
	for(uint i = 0; i < count; ++i) {
		auto@ w = makeWar(i + 1, way, enemy);
		for(gameTime = 0; gameTime < WAR; gameTime += STEP) {
			enemyMoves(w);
			defend(w, rules);
			attack(w, rules);
			world(w, rules);
		}
		double score = w.won - w.lost + (w.theirLost * rules.enemyLossWeight - w.ownLost) * FLEET_COST;
		s.score += score / count;
		s.won += w.won / count;
		s.lost += w.lost / count;
		s.ownLost += w.ownLost / count;
		s.theirLost += w.theirLost / count;
		s.attacks += double(w.attacks) / count;
		s.recalls += double(w.recalls) / count;
		s.big += double(w.big) / count;
		s.homes += double(w.homes) / count;
	}
	gameTime = 0;
	return s;
}

array<double> table(const CombatRules& rules, uint count) {
	array<double> scores;
	for(uint e = 0; e < E_COUNT; ++e) {
		print("enemy " + enemyNames[e]);
		for(uint w = 0; w < W_COUNT; ++w) {
			auto@ s = play(w, e, rules, count);
			print("  " + wayNames[w] + ": score " + int(s.score) + ", won " + int(s.won) + ", lost " + int(s.lost) + ", own fleets lost " + fixed(s.ownLost, 1)
				+ ", theirs " + fixed(s.theirLost, 1) + ", attacks " + fixed(s.attacks, 1) + " (with almost all " + fixed(s.big, 1) + "), called back " + fixed(s.recalls, 1)
				+ ", capital lost " + fixed(s.homes, 2));
			scores.insertLast(s.score);
		}
	}
	return scores;
}

void main() {
	CombatRules rules;
	singles(rules);
	//A fixed set of maps, so the result is always the same
	auto@ before = play(W_Limit, E_Attacks, rules, 30);
	auto@ now = play(W_Recall, E_Attacks, rules, 30);
	check(now.score > before.score, "all fleets with a way back are better than a fixed limit when the enemy attacks too");
}

//All ways against all enemies, with details
void wars() {
	CombatRules rules;
	table(rules, 60);
}

//Only the ways that can be used in the game
void best() {
	CombatRules rules;
	for(uint d = 1; d <= 2; ++d) {
		rules.setDifficulty(d);
		print("difficulty " + d);
		for(uint w = 0; w < W_COUNT; ++w) {
			if(w != W_AllIn)
				line(wayNames[w], w, rules, 80);
		}
	}
}

void singles(const CombatRules& rules) {
	RecallQuestion q;
	q.deadline = 200; q.back = 100; q.attackScore = 500; q.withThem = 2000; q.cost = 1000;
	check(decideRecall(rules, q) == RA_Wait, "there is still time");
	q.deadline = 115;
	check(decideRecall(rules, q) == RA_Leave, "now they have to go");
	q.captureLeft = 10;
	check(decideRecall(rules, q) == RA_Wait, "but they finish the capture first");
	q.captureLeft = 60; q.attackScore = 2500;
	check(decideRecall(rules, q) == RA_Stay, "the planet that they take is worth more");
	q.attackScore = 500; q.without = 1900;
	check(decideRecall(rules, q) == RA_Stay, "the others can defend it alone");
	q.without = 0; q.leaveCost = 1500;
	check(decideRecall(rules, q) == RA_Stay, "leaving the fight costs too much");
}

//One number changed at a time, only the ways and enemies for which it matters
void sweep() {
	array<double> spare = {10, 25, 60, 120, 1000};
	for(uint i = 0; i < spare.length; ++i) {
		CombatRules r;
		r.recallSpare = spare[i];
		line("spare " + spare[i], W_Recall, r, 60);
	}
}

void line(const string& name, uint way, const CombatRules& rules, uint count) {
	string text = name + ":";
	double all = 0;
	for(uint e = 0; e < E_COUNT; ++e) {
		auto@ s = play(way, e, rules, count);
		all += s.score;
		text += " " + enemyNames[e] + " " + int(s.score) + " (won " + int(s.won) + ", lost " + int(s.lost) + ")";
	}
	print(text + ", together " + int(all));
}
