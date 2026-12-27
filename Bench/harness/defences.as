// Are defences that an AI empire builds ahead of time worth their price? Plays the military side of one empire for a game of 105 minutes,
// with the same attacks and the same dice for every way to spend the money. Money for defences is missing in the fleets.
// All numbers of the table GAME come from mixed long games of Bench/combat (50 empires on Hard, 70 on Normal), the numbers of the
// defences from the game itself (Bench/combat/tests/scripts/server/tests/worth.as on the branch feature/defences).
const double CYCLE = 3;

//At minute: strength of all fleets, strength of a ship per size, income, attacks on one empire until the next line, median attack, its spread
final class Minute {
	double at, fleets, perSize, income, attacks, attack, spread;
	Minute() {}
	Minute(double a, double f, double p, double i, double n, double s, double d) { at = a; fleets = f; perSize = p; income = i; attacks = n; attack = s; spread = d; }
};
array<Minute@> hardGame = {
	Minute(25, 4900, 36, 2140, 0.2, 6000, 0.4), Minute(37, 9000, 33, 3900, 1.16, 7900, 0.6), Minute(52, 21000, 36, 6500, 1.02, 16200, 0.8),
	Minute(68, 39000, 38, 7900, 0.82, 22000, 0.75), Minute(83, 56000, 41, 8400, 0.74, 33100, 0.6), Minute(98, 69000, 43, 8600, 0.30, 50000, 0.9), Minute(106, 74000, 44, 8650, 0, 50000, 0.9)};
array<Minute@> normalGame = {
	Minute(25, 5560, 32, 1980, 0, 6000, 0.4), Minute(37, 9500, 32, 3400, 0.05, 11200, 0.6), Minute(52, 22000, 35, 5400, 0.30, 13900, 0.75),
	Minute(68, 40000, 37, 7100, 0.80, 27100, 0.55), Minute(83, 59000, 39, 8000, 0.93, 45300, 0.55), Minute(98, 74000, 42, 8250, 0.76, 48200, 0.65), Minute(106, 80000, 44, 8330, 0, 48000, 0.65)};

//Price of a fleet per size with its support ships, and strength of the ready-made platform per size at the start of the game
//What the ships of a fleet cost per size in one cycle (measured: 1.1 to 1.25). Fleets that we do not have cost nothing, so that we can buy others for
//this money. Late in the game the upkeep limits the fleets.
const double FLEET_PRICE = 9.1, FLEET_UPKEEP = 1.15, PLATFORM = 15.6, START_SIZE_STRENGTH = 30;

final class Defence {
	string name;
	double cost = 0, upkeep = 0, strength = 0;
	//Whether it helps every planet of the system, and how long a protected system resists after the fight
	bool whole = false;
	double protect = 0;
	Defence() {}
	Defence(const string& n, double c, double u, double s, bool w = false, double p = 0) { name = n; cost = c; upkeep = u; strength = s; whole = w; protect = p; }
};
//A platform of another size. Upkeep of ship designs grows with the square root of the size.
Defence@ platform(int size) { return Defence("platform " + size, 2.5 * size, 3.7 * sqrt(double(size)), PLATFORM * size); }

final class Place {
	array<double> values;
	double best = 0, all = 0;
	double danger = 0, known = 0, cover = 1, helpIn = 0;
	array<Defence@> built;
	void count() {
		best = 0; all = 0;
		for(uint i = 0; i < values.length; ++i) { best = max(best, values[i]); all += values[i]; }
	}
};

final class Sum {
	double planets = 0, value = 0, stations = 0, lostStations = 0, spent = 0, fleets = 0, attacks = 0, away = 0, held = 0, killed = 0;
};

double at(const array<Minute@>& game, double minute, uint what) {
	uint i = 0;
	while(i + 2 < game.length && game[i + 1].at <= minute) ++i;
	auto@ a = game[i]; auto@ b = game[i + 1];
	double p = max(min((minute - a.at) / (b.at - a.at), 1.0), 0.0);
	if(what == 0) return a.fleets + (b.fleets - a.fleets) * p;
	if(what == 1) return a.perSize + (b.perSize - a.perSize) * p;
	if(what == 2) return a.income + (b.income - a.income) * p;
	if(what == 3) return a.attacks / (b.at - a.at);
	if(what == 4) return a.attack + (b.attack - a.attack) * p;
	return a.spread;
}

double normal() {
	double s = 0;
	for(uint i = 0; i < 12; ++i) s += randomd();
	return s - 6.0;
}

//Seconds until this attack has destroyed a defence that stands alone. Measured: 13 % of the strength of the attack lives for 28 s.
double lives(double defence, double attack) {
	if(defence >= attack)
		return INFINITY;
	double part = defence / attack;
	return 105.0 * log((1.0 + part) / (1.0 - part));
}

final class Plan {
	Defence@ kind;
	uint most = 0;
	double from = 30;
	//Part of the income that may go into defences
	double part = 0.1;
	//The size follows the attacks of the time: this part of the median attack
	double follow = 0;
	//Part of the real price and upkeep that we pay
	double price = 1;
	//Every attack goes to the most valuable place, and the defence reaches all of it
	bool sure = false;
	//Strength of the attacks
	double attacks = 1;
};

//human: the attacks come from a player who attacks with a large part of the fleets, twice as often
void play(uint seed, const array<Minute@>& game, Plan@ plan, const CombatRules& rules, bool human, Sum& sum) {
	randomSeed(seed);
	array<Place@> places;
	array<int> levels = {0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 1,1,1,1,1,1,1,1,1, 2,2,2,2, 3, 4};
	array<double> worth = {100, 1250, 2500, 4000, 5000};
	for(uint i = 0; i < 14; ++i) {
		Place p;
		p.danger = i == 0 ? 0.3 : (randomd() < 0.4 ? 1.0 : (randomd() < 0.5 ? 0.35 : 0.1));
		p.known = p.danger * randomd(0.6, 1.4);
		p.cover = randomd(0.5, 1.0);
		p.helpIn = randomd(40, 200);
		if(plan.sure) { p.danger = i == 0 ? 1.0 : 0.0; p.known = p.danger; p.cover = 1; }
		places.insertLast(p);
	}
	for(uint i = 0; i < levels.length; ++i)
		//The planets of level 3 and 4 are at home
		places[levels[i] >= 3 ? (levels[i] == 4 ? 0 : 1) : uint(randomd(0, 13.99))].values.insertLast(worth[levels[i]] * (levels[i] > 0 ? 1.3 : 1.0));
	//Size of the ships that are missing, because their money went into defences or they were lost
	double missing = 0, saved = 0;
	for(double m = 25; m < 105; m += CYCLE) {
		double perSize = at(game, m, 1), scale = perSize / START_SIZE_STRENGTH;
		double upkeep = 0;
		uint count = 0;
		for(uint i = 0; i < places.length; ++i) {
			places[i].count();
			for(uint n = 0; n < places[i].built.length; ++n) upkeep += places[i].built[n].upkeep * plan.price;
			count += places[i].built.length;
		}
		missing = max(missing + (upkeep - missing * FLEET_UPKEEP) / FLEET_PRICE, 0.0);
		sum.spent += upkeep;
		//One defence per cycle, at the place where most of the value is in danger
		if(plan.most > 0 && m >= plan.from) {
			saved += at(game, m, 2) * plan.part;
			Defence@ kind = plan.kind;
			if(plan.follow > 0)
				@kind = platform(int(max(min(at(game, m + 10, 4) * plan.follow / scale / PLATFORM, 4096.0), 128.0)));
			int best = -1; double most = 0;
			for(uint i = 0; i < places.length; ++i) {
				double score = places[i].known * (kind.whole ? places[i].all : places[i].best);
				if(places[i].built.length == 0 && score > most) { most = score; best = i; }
			}
			if(best >= 0 && count < plan.most && saved >= kind.cost * plan.price) {
				places[best].built.insertLast(kind);
				saved = 0;
				missing += kind.cost * plan.price / FLEET_PRICE;
				sum.spent += kind.cost * plan.price;
				sum.stations += 1;
			}
		}
		//The same dice for every plan
		double dice = randomd(), power = normal(), other = randomd(1500, 4500), free = randomd() < 0.6 ? randomd(0.3, 1.0) : 0.0, seen = randomd() < 0.5 ? randomd(20, 90) : 0.0;
		double luck = exp(normal() * 0.35), near = randomd(), fall = randomd(90, 190);
		array<double> taste;
		for(uint i = 0; i < places.length; ++i) taste.insertLast(randomd(0.7, 1.3) * (randomd() < places[i].danger ? 1.0 : 0.0));
		if(dice >= at(game, m, 3) * CYCLE * (human ? 2.0 : 1.0))
			continue;
		double ours = max(at(game, m, 0) - missing * perSize, 0.0);
		double attack = human ? at(game, m, 0) * randomd(0.6, 1.4) : at(game, m, 4) * exp(power * at(game, m, 5));
		attack *= plan.attacks;
		//The attacker looks for the best place, and leaves us alone when another empire is a better target
		int goal = -1; double top = human ? 0.0 : other;
		for(uint i = 0; i < places.length; ++i) {
			if(places[i].values.length == 0) continue;
			double def = 0;
			for(uint n = 0; n < places[i].built.length; ++n) def += places[i].built[n].strength * scale;
			double score = (600.0 + (places[i].best + (places[i].all - places[i].best) * 0.5) * 1.5) * taste[i] * winChance(rules, attack, def * places[i].cover);
			if(score > top) { top = score; goal = i; }
		}
		if(goal < 0) { sum.away += 1; continue; }
		sum.attacks += 1;
		auto@ p = places[goal];
		p.known = 1;
		double defence = 0, wait = 0;
		for(uint n = 0; n < p.built.length; ++n) {
			if(!p.built[n].whole && near >= p.cover) continue;
			defence += p.built[n].strength * scale;
			wait = max(wait, p.built[n].protect);
		}
		attack *= luck;
		double help = free * ours, comes = max(p.helpIn - seen, 0.0), hold = lives(defence, attack);
		if(comes > hold + wait + fall) help = 0;
		double before = attack;
		bool gone = false;
		if(help > 0 && hold < comes) { attack = sqrt(sqr(attack) - sqr(defence)); defence = 0; gone = true; }
		if(help > 0 && winChance(rules, defence + help, attack) < 0.4) help = 0;
		double all = defence + help;
		bool win = all > attack;
		sum.killed += (before - attack) + expectedLoss(rules, attack, all) * attack;
		missing += expectedLoss(rules, all, attack) * help / perSize;
		if(!win || gone) {
			for(uint n = 0; n < p.built.length; ++n)
				if(p.built[n].whole || near < p.cover) sum.lostStations += 1;
			if(near < p.cover || p.built.length > 0 && p.built[0].whole) p.built.length = 0;
		}
		if(win) { sum.held += 1; continue; }
		//They take the best planet, and half of the others
		uint most = 0;
		for(uint i = 1; i < p.values.length; ++i) if(p.values[i] > p.values[most]) most = i;
		sum.value += p.values[most]; sum.planets += 1;
		p.values.removeAt(most);
		for(int i = int(p.values.length) - 1; i >= 0; --i) {
			if(randomd() < 0.5) { sum.value += p.values[i]; sum.planets += 1; p.values.removeAt(i); }
		}
	}
	sum.fleets += max(at(game, 105, 0) - missing * at(game, 105, 1), 0.0);
}

void show(const string& name, const array<Minute@>& game, Plan@ plan, bool human) {
	CombatRules rules;
	rules.setDifficulty(2);
	Sum s;
	const uint n = 3000;
	for(uint i = 0; i < n; ++i) play(i + 1, game, plan, rules, human, s);
	print(name + ": planets lost " + fixed(s.planets / n, 2) + ", value " + int(s.value / n) + ", attacks " + fixed(s.attacks / n, 2) + " (elsewhere " + fixed(s.away / n, 2)
		+ "), repelled " + int(100.0 * s.held / max(s.attacks, 1.0)) + " %, spent " + int(s.spent / n) + " on " + fixed(s.stations / n, 1) + " (" + fixed(s.lostStations / n, 1)
		+ " destroyed), our fleets at the end " + int(s.fleets / n / 100) / 10.0 + "k, enemy loses " + int(s.killed / n / 100) / 10.0 + "k");
}

void all(const array<Minute@>& game, bool human) {
	Plan none;
	show("nothing", game, none, human);
	array<Defence@> kinds = {Defence("outpost with supports", 540, 30, 2000, true, 0), platform(128), platform(512), platform(1024), platform(2048)};
	array<uint> most = {2, 4, 8};
	for(uint k = 0; k < kinds.length; ++k) {
		for(uint i = 0; i < most.length; ++i) {
			Plan p; @p.kind = kinds[k]; p.most = most[i];
			show(kinds[k].name + ", at most " + most[i], game, p, human);
		}
	}
	array<double> follow = {0.5, 1.0, 1.5};
	for(uint k = 0; k < follow.length; ++k) {
		for(uint i = 0; i < most.length; ++i) {
			Plan p; @p.kind = kinds[1]; p.most = most[i]; p.follow = follow[k];
			show("platform of " + int(follow[k] * 100) + " % of an attack, at most " + most[i], game, p, human);
		}
	}
}

//How good do the conditions have to be?
void best() {
	array<double> prices = {1, 0.5, 0.25, 0}, attacks = {1, 0.5, 0.25};
	array<Defence@> kinds = {Defence("outpost with supports", 540, 30, 2000, true, 0), platform(128), platform(512), platform(1024)};
	for(uint h = 0; h < 2; ++h) {
		print(h == 0 ? "--- Hard, attacks of AI empires" : "--- Hard, attacks of a strong player");
		for(uint a = 0; a < attacks.length; ++a) {
			for(uint sure = 0; sure < 2; ++sure) {
				string c = "attacks " + int(attacks[a] * 100) + " %" + (sure == 1 ? ", always at home" : "");
				Plan none; none.attacks = attacks[a]; none.sure = sure == 1;
				show(c + ": nothing", hardGame, none, h == 1);
				for(uint k = 0; k < kinds.length; ++k) {
					for(uint i = 0; i < prices.length; ++i) {
						if(prices[i] < 1 && (a > 0 || sure == 1)) continue;
						Plan p; @p.kind = kinds[k]; p.most = 2; p.price = prices[i]; p.attacks = attacks[a]; p.sure = sure == 1;
						show(c + ": " + kinds[k].name + " for " + int(prices[i] * 100) + " % of the price", hardGame, p, h == 1);
					}
				}
			}
		}
	}
}

void main() {
	print("--- Hard, attacks of AI empires"); all(hardGame, false);
	print("--- Hard, attacks of a strong player"); all(hardGame, true);
	print("--- Normal, attacks of AI empires"); all(normalGame, false);
	print("--- Normal, attacks of a strong player"); all(normalGame, true);
}
