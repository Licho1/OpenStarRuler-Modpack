// The enemy attacks two or three of our systems at the same moment. Compares three rules for fleets that already defend another system:
// they never leave it, they always leave it for the next attacked system, or FleetSharing.as decides.
// Every system decides on its own every 3 seconds, like in the game. Fights use the model of fights.as. Strength 1 is one fleet, which costs 500.
const double FLEET_COST = 500;
const double FLIGHT_ACCEL = 3.36;
const double STEP = 1;
const double LENGTH = 700;
//How long the planets hold
double holdMin = 90, holdMax = 240;
//The mod knows the flight time to the star. The fight begins earlier, and a fleet inside the system counts as there.
double starTime = 30;
//The real flight, measured in 53 fights of the game. Seconds after the arrival at the edge of the system until the fight begins and until a
//fleet is in orbit of the planet, where the capture stops. With a gathering, and for fleets that fly straight in
double gatherFight = 71, gatherOrbit = 135, directFight = 0, directOrbit = 60;
//The times differ by this much from fight to fight
double flightSpread = 12;

//R_Current is the rule of the mod: only a planet under siege calls fleets, and only from systems where nothing of us is under siege
enum Rule { R_Never, R_Always, R_Current, R_Share, R_COUNT };
array<string> ruleNames = {"never leave", "always leave", "as in the mod", "FleetSharing"};

final class Place {
	vec3d position;
	double value = 0, owned = 0, enemy = 0, enemyStart = 0, hold = 0, siege = 0;
	bool home = false, ours = true;
	double nextDecision = 0;
	double luck = 1;
	Reaction seen;
	//What we know about the time until it falls
	CaptureWatch watch;
};

final class Fleet {
	double full = 1, strength = 1;
	vec3d from;
	vec3d to;
	int task = -1;
	double start = 0, arrival = 0;
	//When it can fight and when it is in orbit
	double enter = 0, orbit = 0;
	uint changes = 0;
	vec3d where() const {
		if(gameTime >= arrival)
			return to;
		double part = (gameTime - start) / max(arrival - start, 0.01);
		part = part < 0.5 ? 2.0 * part * part : 1.0 - 2.0 * (1.0 - part) * (1.0 - part);
		return from + (to - from) * part;
	}
	void go(const vec3d& target) {
		vec3d now = where();
		from = now;
		to = target;
		start = gameTime;
		arrival = gameTime + flight(from, to);
		enter = orbit = INFINITY;
	}
};

double flight(const vec3d& a, const vec3d& b) {
	return 2.0 * sqrt(a.distanceTo(b) / FLIGHT_ACCEL);
}

double normal() {
	double s = 0;
	for(uint i = 0; i < 12; ++i)
		s += randomd();
	return s - 6;
}

final class Case {
	array<Place@> places;
	array<Fleet@> fleets;
	double lost = 0, ownLost = 0, theirLost = 0, income = 0;
	uint changes = 0, homes = 0, fell = 0;
};

vec3d somewhere(double size) {
	return vec3d(randomd(-size, size), 0, randomd(-size, size));
}

Case@ makeCase(uint seed) {
	randomSeed(seed);
	Case c;
	uint fleets = 3 + uint(randomd(0, 5.99));
	double total = 0;
	vec3d base = somewhere(15000), other = somewhere(15000);
	for(uint i = 0; i < fleets; ++i) {
		Fleet f;
		f.full = f.strength = randomd(0.6, 1.4);
		f.from = f.to = randomd() < 0.6 ? base : (randomd() < 0.6 ? other : somewhere(15000));
		total += f.full;
		c.fleets.insertLast(f);
	}
	uint places = 2 + uint(randomd(0, 1.99));
	for(uint i = 0; i < places; ++i) {
		Place p;
		p.position = somewhere(15000);
		double level = randomd();
		p.owned = p.value = level < 0.3 ? randomd(100, 600) : (level < 0.7 ? randomd(1000, 3000) : randomd(3000, 6500));
		p.enemy = p.enemyStart = total * randomd(0.2, 0.9);
		p.hold = randomd(holdMin, holdMax);
		p.luck = exp(normal() * 0.177);
		p.home = i == 0 && randomd() < 0.15;
		if(p.home)
			p.owned = p.value = 1500;
		c.places.insertLast(p);
	}
	return c;
}

double enemyOf(const Place@ p) { return p.enemy < p.enemyStart * 0.03 ? 0.0 : p.enemy; }

DefenceTask@ taskOf(Place@ p, const CombatRules& rules) {
	DefenceTask t;
	t.theirs = enemyOf(p);
	//Like War.stakes()
	t.value = (p.ours ? p.owned : 0.0) + (p.ours ? 0.0 : p.owned * rules.retakeValueFactor);
	if(p.home && p.ours)
		t.value += rules.supplyHomeValue;
	t.deadline = p.watch.timeLeft;
	if(t.deadline == INFINITY && p.ours)
		t.deadline = 90;
	return t;
}

FightOption@ optionTo(const Case& c, uint fleet, uint place) {
	auto@ f = c.fleets[fleet];
	auto@ p = c.places[place];
	FightOption o;
	o.index = fleet;
	o.strength = f.strength;
	o.cost = f.strength * FLEET_COST;
	o.joined = f.task == int(place);
	o.here = o.joined && gameTime >= f.enter;
	o.arrival = o.here ? 0.0 : flight(f.where(), p.position);
	o.entry = o.arrival;
	if(!o.here)
		o.arrival += starTime;
	o.flight = o.arrival;
	o.fighting = o.here && enemyOf(p) > 0;
	return o;
}

bool besieged(const Place@ p) { return p.ours && enemyOf(p) > 0; }

//One decision of one attacked system
void decide(Case& c, uint at, uint rule, const CombatRules& rules) {
	auto@ p = c.places[at];
	if(!p.seen.ready(rules, true) || gameTime < p.nextDecision)
		return;
	auto@ task = taskOf(p, rules);
	array<FightOption@> options;
	array<array<FightOption@>> others(c.places.length);
	bool any = false, waiting = false;
	for(uint i = 0; i < c.fleets.length; ++i) {
		auto@ f = c.fleets[i];
		if(f.strength < f.full * 0.2)
			continue;
		if(f.task >= 0 && f.task != int(at)) {
			//Nobody holds a fleet after its fight
			if(enemyOf(c.places[f.task]) > 0 || !c.places[f.task].ours) {
				if(rule != R_Always && rule != R_Current)
					others[f.task].insertLast(optionTo(c, i, f.task));
				else if(p.ours && (rule == R_Always || !besieged(c.places[f.task]) && besieged(p)))
					options.insertLast(optionTo(c, i, at));
				continue;
			}
		}
		auto@ o = optionTo(c, i, at);
		options.insertLast(o);
		if(o.joined) {
			any = true;
			if(!o.here)
				waiting = true;
		}
	}
	//A group that gathers waits until it enters
	if(any && waiting)
		return;
	//A battle that runs asks nobody else in the old rule
	if((rule == R_Always || rule == R_Current) && any) {
		for(int i = int(options.length) - 1; i >= 0; --i) {
			if(!options[i].joined && c.fleets[options[i].index].task >= 0)
				options.removeAt(i);
		}
	}
	if(rule == R_Share && task.theirs > 0) {
		double best = 0;
		array<FightOption@> take;
		for(uint i = 0; i < c.places.length; ++i) {
			if(others[i].length == 0)
				continue;
			array<FightOption@> busy;
			for(uint n = 0; n < others[i].length; ++n)
				busy.insertLast(optionTo(c, others[i][n].index, at));
			double gain = 0;
			uint count = fleetsToTake(rules, task, options, busy, taskOf(c.places[i], rules), others[i], gain);
			if(gain <= best)
				continue;
			best = gain;
			busy.length = count;
			take = busy;
		}
		for(uint i = 0; i < take.length; ++i)
			options.insertLast(take[i]);
	}
	if(task.theirs <= 0 && p.ours)
		return;
	options.sortAsc();
	auto@ plan = planFight(rules, options, task.theirs, task.value, task.deadline, task.mustFight);
	if(plan.count == 0) {
		for(uint i = 0; i < options.length; ++i) {
			auto@ f = c.fleets[options[i].index];
			if(f.task == int(at)) {
				if(options[i].fighting)
					hit(c, f, f.strength * rules.withdrawLoss);
				f.task = -1;
				f.go(p.position + vec3d(4000, 0, 0));
			}
		}
		p.nextDecision = gameTime + rules.giveUpPause;
		return;
	}
	double arrival = 0;
	for(uint i = 0; i < plan.count; ++i) {
		auto@ f = c.fleets[options[i].index];
		if(f.task != int(at)) {
			if(f.task >= 0) {
				c.changes += 1;
				auto@ old = c.places[f.task];
				if(enemyOf(old) > 0 && gameTime >= f.enter)
					hit(c, f, f.strength * rules.withdrawLoss);
				//A defence without fleets is given up, and looks again after a pause
				if(rule == R_Always || rule == R_Current)
					old.nextDecision = gameTime + rules.giveUpPause;
			}
			f.task = at;
			f.go(p.position);
		}
		arrival = max(arrival, f.arrival);
	}
	double late = normal() * flightSpread;
	for(uint i = 0; i < plan.count; ++i) {
		auto@ f = c.fleets[options[i].index];
		//Fleets that fight already do not wait
		if(options[i].here)
			continue;
		f.enter = plan.gather ? arrival + max(gatherFight + late, 0.0) : f.arrival + directFight;
		f.orbit = plan.gather ? arrival + max(gatherOrbit + late, 0.0) : f.arrival + max(directOrbit + late, 0.0);
		f.orbit = max(f.orbit, f.enter);
	}
}

void hit(Case& c, Fleet@ f, double amount) {
	amount = min(amount, f.strength);
	f.strength -= amount;
	c.ownLost += amount;
}

void world(Case& c, const CombatRules& rules) {
	for(uint i = 0; i < c.places.length; ++i) {
		auto@ p = c.places[i];
		double ours = 0;
		bool orbit = false;
		for(uint n = 0; n < c.fleets.length; ++n) {
			auto@ f = c.fleets[n];
			if(f.task == int(i) && gameTime >= f.enter)
				ours += f.strength;
			if(f.task == int(i) && gameTime >= f.orbit && f.strength > 0.05)
				orbit = true;
		}
		double theirs = enemyOf(p);
		if(ours > 0.05 && theirs > 0) {
			double both = pow(ours + theirs, 2.0 - rules.lossExponent) * rules.lossSpeed * STEP;
			double a = both * pow(theirs, rules.lossExponent - 1.0) / p.luck, b = both * pow(ours, rules.lossExponent - 1.0) * p.luck;
			for(uint n = 0; n < c.fleets.length; ++n) {
				auto@ f = c.fleets[n];
				if(f.task == int(i) && gameTime >= f.enter)
					hit(c, f, a * f.strength / ours);
			}
			b = min(b, p.enemy);
			p.enemy -= b;
			c.theirLost += b;
		}
		if(p.ours ? theirs > 0 && !orbit : (orbit && theirs <= 0)) {
			p.siege += STEP / p.hold;
			if(p.siege >= 1) {
				p.siege = 0;
				p.ours = !p.ours;
				if(!p.ours) {
					c.fell += 1;
					if(p.home)
						c.homes += 1;
				}
			}
		}
		else {
			p.siege = max(p.siege - STEP / p.hold, 0.0);
		}
		p.watch.see(p.ours ? p.siege : 0.0);
		//A planet that the enemy has costs its value in 700 seconds
		if(!p.ours)
			c.income += (p.owned + (p.home ? rules.supplyHomeValue : 0.0)) * STEP / LENGTH;
	}
}

final class Sums {
	double score = 0, lost = 0, ownLost = 0, theirLost = 0, changes = 0, fell = 0, homes = 0;
};

Sums@ play(uint rule, const CombatRules& rules, uint count) {
	Sums s;
	for(uint i = 0; i < count; ++i) {
		auto@ c = makeCase(i + 1);
		uint start = i % c.places.length;
		for(gameTime = 0; gameTime < LENGTH; gameTime += STEP) {
			if(int(gameTime) % 3 == 0) {
				for(uint n = 0; n < c.places.length; ++n)
					decide(c, (start + n) % c.places.length, rule, rules);
			}
			world(c, rules);
		}
		double lost = 0;
		for(uint n = 0; n < c.places.length; ++n) {
			auto@ p = c.places[n];
			//A planet that fell and came back is worth less
			lost += p.ours ? 0.0 : (p.owned + (p.home ? rules.supplyHomeValue : 0.0)) * 0.5;
		}
		lost += c.income * 0.5;
		s.score += (c.theirLost * rules.enemyLossWeight - c.ownLost) * FLEET_COST / count - lost / count;
		s.lost += lost / count;
		s.ownLost += c.ownLost / count;
		s.theirLost += c.theirLost / count;
		s.changes += double(c.changes) / c.fleets.length / count;
		s.fell += double(c.fell) / count;
		s.homes += double(c.homes) / count;
	}
	gameTime = 0;
	return s;
}

Sums@ line(const string& name, uint rule, const CombatRules& rules, uint count) {
	auto@ s = play(rule, rules, count);
	print(name + ": score " + int(s.score) + ", value lost " + int(s.lost) + ", planets fell " + fixed(s.fell, 2) + ", own fleets lost " + fixed(s.ownLost, 2)
		+ ", theirs " + fixed(s.theirLost, 2) + ", changes per fleet " + fixed(s.changes, 2) + ", home fell " + fixed(s.homes, 3));
	return s;
}

FightOption@ option(uint index, double strength, double arrival, bool fighting = false) {
	FightOption o;
	o.index = index;
	o.strength = strength;
	o.cost = strength * FLEET_COST;
	o.arrival = o.entry = o.flight = arrival;
	o.fighting = fighting;
	return o;
}

void singles(const CombatRules& rules) {
	array<FightOption@> free, busy, stay;
	for(uint i = 0; i < 6; ++i) {
		busy.insertLast(option(i, 1, 60 + i));
		stay.insertLast(option(i, 1, 60 + i));
	}
	DefenceTask here, there;
	here.theirs = there.theirs = 4;
	here.deadline = there.deadline = 90;
	here.value = 1250;
	there.value = 5850;
	double gain = 0;
	check(fleetsToTake(rules, here, free, busy, there, stay, gain) == 0, "a cheap planet gets no fleets of a valuable one");
	here.value = 5850;
	there.value = 1250;
	check(fleetsToTake(rules, here, free, busy, there, stay, gain) >= 5, "a valuable planet gets the fleets of a cheap one");
	there.value = 5850;
	check(fleetsToTake(rules, here, free, busy, there, stay, gain) == 0, "fleets do not change between equal planets");
	there.value = 5700;
	check(fleetsToTake(rules, here, free, busy, there, stay, gain) == 0, "and not for a small difference");
	here.theirs = there.theirs = 1.5;
	uint count = fleetsToTake(rules, here, free, busy, there, stay, gain);
	check(count >= 2 && count <= 4, "two weak attacks: the fleets are shared, " + count + " go");
	here.theirs = there.theirs = 4;
	here.value = there.value = 5850;
	//The mod counts it like this
	here.value += rules.supplyHomeValue;
	check(fleetsToTake(rules, here, free, busy, there, stay, gain) >= 5, "the home planet comes first");
	here.value = 5850;
	there.value = 3000;
	uint before = fleetsToTake(rules, here, free, busy, there, stay, gain);
	for(uint i = 0; i < stay.length; ++i)
		stay[i].fighting = true;
	check(before > 0 && fleetsToTake(rules, here, free, busy, there, stay, gain) <= before, "a fight that runs holds the fleets longer");
	//The fleets enter the system of the home planet now, and the flight time to the star is longer than the planet holds
	there.value = 1250 + rules.supplyHomeValue;
	there.deadline = 56;
	here.value = 5750;
	here.deadline = 131;
	for(uint i = 0; i < stay.length; ++i) {
		stay[i].fighting = false;
		stay[i].arrival = 60;
		stay[i].entry = 2;
		busy[i].arrival = busy[i].entry = 102;
	}
	check(fleetsToTake(rules, here, free, busy, there, stay, gain) == 0, "fleets that arrive now stay to save the home planet");
	for(uint i = 0; i < stay.length; ++i)
		stay[i].entry = stay[i].arrival;
	check(fleetsToTake(rules, here, free, busy, there, stay, gain) >= 5, "fleets that cannot arrive in time go");
	there.theirs = 0;
	there.value = 0;
	check(fleetsToTake(rules, here, free, busy, there, stay, gain) >= 5, "nobody stays where nothing is left to do");
}

void main() {
	CombatRules rules;
	singles(rules);
	array<Sums@> sums;
	for(uint r = 0; r < R_COUNT; ++r)
		sums.insertLast(line(ruleNames[r], r, rules, 1000));
	check(sums[R_Share].score > sums[R_Never].score && sums[R_Share].score > sums[R_Always].score, "sharing by value is the best rule");
	check(sums[R_Share].changes < sums[R_Always].changes, "fleets change their goal less often");
}

//The rules with the time that the mod assumed, with the measured time, and with a straight flight to the planet
void approach() {
	for(uint n = 0; n < 3; ++n) {
		gatherFight = n == 0 ? 35 : (n == 1 ? 71 : 83);
		gatherOrbit = n == 0 ? 35 : (n == 1 ? 135 : 83);
		directOrbit = n == 0 ? 0 : (n == 1 ? 60 : 30);
		print(n == 0 ? "--- assumed: 35 s" : (n == 1 ? "--- measured: fight after 71 s, orbit after 135 s" : "--- straight flight: orbit after 83 s"));
		for(uint k = 0; k < 2; ++k) {
			holdMin = k == 0 ? 90 : 220;
			holdMax = k == 0 ? 240 : 260;
			print("planets hold for " + int(holdMin) + " to " + int(holdMax) + " s");
			for(uint r = 0; r < R_COUNT; ++r) {
				CombatRules rules;
				line("  " + ruleNames[r], r, rules, 1500);
			}
			CombatRules second;
			second.shareNearTime = -1;
			line("  FleetSharing version 2", R_Share, second, 1500);
		}
	}
}

void sweep() {
	array<double> margins = {0.0, 0.05, 0.1, 0.15, 0.2, 0.3};
	for(uint i = 0; i < margins.length; ++i) {
		CombatRules rules;
		rules.shareMargin = margins[i];
		line("margin " + margins[i], R_Share, rules, 2000);
	}
	CombatRules rules;
	line("never leave", R_Never, rules, 2000);
	line("always leave", R_Always, rules, 2000);
}
