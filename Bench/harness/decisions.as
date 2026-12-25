// Tests of single decisions. Strengths are in fleets of strength 1, one fleet costs 500.
CombatRules rules;
const double FLEET_COST = 500;

FightOption@ fleet(double arrival, bool joined = false, bool here = false, bool fighting = false, double strength = 1) {
	FightOption o;
	o.arrival = arrival;
	o.entry = arrival;
	o.strength = strength;
	o.cost = strength * FLEET_COST;
	o.joined = joined;
	o.here = here;
	o.fighting = fighting;
	return o;
}

array<FightOption@>@ group(uint count, double arrival, bool joined = false, bool here = false, bool fighting = false) {
	array<FightOption@> l;
	for(uint i = 0; i < count; ++i)
		l.insertLast(fleet(arrival, joined, here, fighting));
	return l;
}

void add(array<FightOption@>& to, array<FightOption@>& from) {
	for(uint i = 0; i < from.length; ++i)
		to.insertLast(from[i]);
}

string name(uint d) {
	return d == BD_Stay ? "stay" : (d == BD_Fight ? "fight" : (d == BD_Gather ? "gather" : "withdraw"));
}

//Asks until the reaction delay is over, as long as the answer is "stay"
uint ask(BattleJudge& judge, array<FightOption@>& options, double theirs, double value, double deadline = INFINITY, bool mustFight = false, bool isAttack = false) {
	uint d = judge.decide(rules, options, theirs, value, deadline, mustFight, isAttack);
	for(uint i = 0; i < 30 && d == BD_Stay && judge.losing.due >= 0; ++i) {
		gameTime += 3;
		d = judge.decide(rules, options, theirs, value, deadline, mustFight, isAttack);
	}
	return d;
}

void expect(const string& what, uint got, uint want) {
	check(got == want, what + ": " + name(got) + " instead of " + name(want));
}

void main() {
	odds();
	defense();
	neighbour();
	inFight();
	hysteresis();
	attack();
	expensive();
	delayAfterGathering();
	delays();
	gathering();
	sameAnswer();
	capture();
	team();
	saves();
	sanity();
}

void odds() {
	check(winChance(rules, 0, 1) == 0, "no fleets, no chance");
	check(winChance(rules, 1, 0) == 1, "no enemy, sure win");
	check(abs(winChance(rules, 2, 2) - 0.5) < 0.001, "equal is a coin flip");
	check(expectedLoss(rules, 1, 1) == 1 && expectedLoss(rules, 1, 5) == 1, "the weaker side loses everything");
	check(expectedLoss(rules, 1, 0) == 0, "no loss without an enemy");
	double last = 1;
	for(double s = 1.05; s < 6; s += 0.05) {
		double l = expectedLoss(rules, s, 1);
		check(l < last && l > 0, "loss falls with more strength");
		last = l;
	}
}

void defense() {
	{ BattleJudge j; auto@ o = group(4, 100); expect("food planet, equal enemy", ask(j, o, 4, rules.minPlanetValue), BD_Withdraw); }
	{ BattleJudge j; auto@ o = group(4, 100); expect("food planet, weak enemy", ask(j, o, 2, rules.minPlanetValue), BD_Fight); }
	{
		BattleJudge j; auto@ o = group(4, 100);
		expect("food planet, one small raider", ask(j, o, 0.05, rules.minPlanetValue), BD_Fight);
		check(j.plan.count == 1, "one fleet is enough against a raider");
	}
	{ BattleJudge j; auto@ o = group(4, 100); expect("valuable planet, equal enemy", ask(j, o, 4, 5000), BD_Fight); }
	{ BattleJudge j; auto@ o = group(4, 100); expect("valuable planet, twice the enemy", ask(j, o, 8, 5000), BD_Withdraw); }
	{ BattleJudge j; auto@ o = group(4, 100); expect("home planet, twice the enemy", ask(j, o, 8, 5000, INFINITY, true), BD_Fight); }
	{ BattleJudge j; array<FightOption@> o; expect("no fleets at all", ask(j, o, 2, 5000), BD_Withdraw); }
	{ BattleJudge j; auto@ o = group(4, 100); expect("enemy is gone", ask(j, o, 0, 5000), BD_Stay); }
	{
		BattleJudge j; auto@ o = group(2, 40); add(o, group(3, 160));
		expect("a second group tips the odds", ask(j, o, 3, 3000), BD_Gather);
		check(j.plan.count == 5, "all five fleets are planned");
	}
	{
		//The near fleets are enough, the far ones stay free
		BattleJudge j; auto@ o = group(3, 40); add(o, group(3, 200));
		expect("near fleets are enough", ask(j, o, 1, 1000, 100), BD_Fight);
		check(j.plan.count == 3, "only the near fleets fight");
	}
}

//A fleet from the next system needs almost as long to the planet as the others, but it meets the enemy at the edge much earlier
void neighbour() {
	BattleJudge j;
	array<FightOption@> o = {fleet(93), fleet(95), fleet(98), fleet(100), fleet(101)};
	for(uint i = 0; i < o.length; ++i)
		o[i].entry = i == 0 ? 25 : 60 + i;
	expect("fleets that enter far apart", ask(j, o, 3, 1000), BD_Gather);
	check(j.plan.count == 5, "the neighbour waits for all five");
	o[0].entry = 58;
	expect("fleets that enter together", ask(j, o, 3, 1000), BD_Fight);
}

void inFight() {
	{
		//Two fleets hold, three come soon: they wait for each other outside
		BattleJudge j; auto@ o = group(2, 0, true, true, true); add(o, group(3, 60));
		expect("hopeless alone, good with the second group", ask(j, o, 3.5, 3000), BD_Gather);
	}
	{
		BattleJudge j; auto@ o = group(3, 0, true, true, true); add(o, group(2, 60));
		expect("winning alone, more on the way", ask(j, o, 2, 3000), BD_Fight);
	}
	{ BattleJudge j; auto@ o = group(3, 0, true, true, true); expect("many more enemies arrive", ask(j, o, 9, 1000), BD_Withdraw); }
	{ BattleJudge j; auto@ o = group(3, 0, true, true, true); expect("home planet is never left", ask(j, o, 9, 1000, INFINITY, true), BD_Stay); }
	{ BattleJudge j; auto@ o = group(3, 0, true, true, true); add(o, group(1, 60)); expect("clearly winning, one more fleet is far away", ask(j, o, 1.5, 3000), BD_Stay); }
	{ BattleJudge j; auto@ o = group(3, 0, true, true, true); expect("clearly winning", ask(j, o, 1.5, 0), BD_Stay); }
	//The planet that fell adds its own strength to the enemy while the fleets enter
	{ BattleJudge j; auto@ o = group(4, 30, true, true); expect("even fight to take back a valuable planet, enemy 7 % stronger", ask(j, o, 4.28, 2875), BD_Stay); }
	{ BattleJudge j; auto@ o = group(4, 9, true); expect("fleets enter now, enemy as strong, valuable", ask(j, o, 4, 5000), BD_Stay); }
}

//Small changes of the enemy strength must not switch between fighting and leaving
void hysteresis() {
	for(double value = 0; value <= 6000; value += 500) {
		double enter = 0, leave = 99;
		for(double e = 0.2; e < 12; e += 0.02) {
			BattleJudge a;
			auto@ free = group(4, 100);
			if(a.decide(rules, free, e, value, INFINITY, false, false) == BD_Fight)
				enter = e;
			BattleJudge b;
			b.losing.due = 0;
			auto@ inside = group(4, 0, true, true, true);
			if(leave > 90 && b.decide(rules, inside, e, value, INFINITY, false, false) == BD_Withdraw)
				leave = e;
		}
		print("value " + fixed(value, 0) + ": 4 fleets enter against up to " + fixed(enter, 2) + ", leave from " + fixed(leave, 2));
		check(leave > enter * 1.04, "gap between entering and leaving at value " + fixed(value, 0));
	}
}

void attack() {
	{ BattleJudge j; auto@ o = group(3, 0, true, true, true); expect("attack: trap", ask(j, o, 9, 1000, INFINITY, false, true), BD_Withdraw); }
	{ BattleJudge j; auto@ o = group(2, 0, true, true, true); add(o, group(1, 85)); expect("attack: winning 2:1, a third fleet is far away", ask(j, o, 1, 1000, INFINITY, false, true), BD_Stay); }
	{ BattleJudge j; auto@ o = group(2, 9, true); add(o, group(1, 85)); expect("attack: two fleets fly in, a third is far away", ask(j, o, 1, 1000, INFINITY, false, true), BD_Stay); }
	{ BattleJudge j; auto@ o = group(3, 0, true, true, true); add(o, group(2, 10)); expect("attack: even fight, two fleets are next to it", ask(j, o, 3, 1000, INFINITY, false, true), BD_Fight); }
	{ BattleJudge j; auto@ o = group(3, 0, true, true, true); add(o, group(2, 200)); expect("attack: even fight, over before two more fleets come", ask(j, o, 3, 1000, INFINITY, false, true), BD_Stay); }
	{ BattleJudge j; auto@ o = group(4, 0, true, true, true); add(o, group(4, 100)); uint d = ask(j, o, 5, 1000, INFINITY, false, true); check(d != BD_Gather, "an attack does not gather again"); }
}

//Expensive fleets start an attack at 1.22 times the strength, and then go on
void expensive() {
	for(double cost = 500; cost < 100000; cost *= 2) {
		array<FightOption@> o;
		auto@ f = fleet(100, true);
		f.cost = cost;
		o.insertLast(f);
		BattleJudge j;
		j.losing.due = 0;
		check(j.decide(rules, o, 1.0 / 1.22, max(1000.0, cost * rules.attackValuePart), INFINITY, false, true) == BD_Stay, "attack goes on, cost " + int(cost));
	}
}

//The enemy gets stronger while we gather: a new event with its own delay
void delayAfterGathering() {
	BattleJudge j;
	auto@ o = group(2, 0, true, true, true); add(o, group(3, 60));
	check(ask(j, o, 3.5, 3000) == BD_Gather, "gathers");
	gameTime += 90;
	auto@ all = group(5, 0, true, true);
	check(j.decide(rules, all, 12, 3000, INFINITY, false, false) == BD_Stay, "does not react at once after the gathering");
	check(ask(j, all, 12, 3000) == BD_Withdraw, "but later");
}

void delays() {
	for(int diff = 0; diff < 4; ++diff) {
		CombatRules r;
		r.setDifficulty(diff);
		double low = 999, high = 0;
		for(uint i = 0; i < 300; ++i) {
			Reaction re;
			double start = gameTime;
			while(!re.ready(r, true))
				gameTime += 0.25;
			low = min(low, gameTime - start);
			high = max(high, gameTime - start);
		}
		check(low >= r.reactionDelay * (1 - r.reactionSpread) - 0.01 && high <= r.reactionDelay * (1 + r.reactionSpread) + 0.3, "delay of difficulty " + diff);
		check(high - low > r.reactionDelay * r.reactionSpread, "delay is random");
	}
	Reaction re;
	re.ready(rules, true);
	gameTime += 100;
	re.ready(rules, false);
	check(!re.ready(rules, true), "a new event starts a new delay");
}

void gathering() {
	double dl = gameTime + 60;
	check(decideGathering(rules, 1, 4, 3, false, false, dl) == GR_Wait, "waits for the others");
	check(decideGathering(rules, 4, 4, 3, true, false, dl) == GR_Go, "all are here");
	check(decideGathering(rules, 2, 4, 3, false, true, dl) == GR_Abort, "found too early");
	check(decideGathering(rules, 3.5, 4, 3, false, true, dl) == GR_Go, "found, but strong enough");
	check(decideGathering(rules, 4, 4, 5, true, false, dl) == GR_Wait && dl <= gameTime + rules.gatherExtraTime, "too weak: short wait");
	gameTime += 61;
	check(decideGathering(rules, 4, 4, 5, true, false, dl) == GR_Abort, "time is over");
	dl = gameTime - 1;
	check(decideGathering(rules, 3.2, 4, 3, false, false, dl) == GR_Go, "time is over, enough are here");
}

//A gathering must not start a fight that is called off at once
void sameAnswer() {
	for(double theirs = 0.1; theirs < 9; theirs += 0.1) {
		for(double value = 100; value < 7000; value *= 1.5) {
			double need = neededStrength(rules, theirs, value, FLEET_COST);
			BattleJudge j;
			j.losing.due = 0;
			array<FightOption@> o;
			o.insertLast(fleet(0, true, true, false, need * 1.01));
			check(j.decide(rules, o, theirs, value, INFINITY, false, false) == BD_Stay, "goes in and stays, enemy " + fixed(theirs, 1) + " value " + int(value));
		}
	}
}

void capture() {
	CaptureWatch w;
	check(w.timeLeft == INFINITY, "no capture");
	double start = gameTime;
	double worst = 0;
	for(uint i = 0; i <= 60; ++i) {
		w.see(min(i / 80.0, 1.0));
		if(i > 12)
			worst = max(worst, abs(w.timeLeft - (80.0 - i)));
		gameTime += 1;
	}
	check(worst < 8, "time to fall is off by " + fixed(worst, 1));
	gameTime += 3;
	w.see(0.2);
	check(w.timeLeft == INFINITY, "the enemy was driven back");
}

void saves() {
	BattleJudge a, b;
	auto@ o = group(3, 0, true, true, true);
	a.decide(rules, o, 9, 1000, INFINITY, false, false);
	check(a.losing.due > gameTime, "pending reaction");
	CaptureWatch w, x;
	w.see(0.1); gameTime += 5; w.see(0.3); gameTime += 5; w.see(0.5);
	SaveFile f;
	a.save(f); w.save(f);
	b.load(f); x.load(f);
	check(f.pos == f.data.length, "everything is read");
	check(b.losing.due == a.losing.due, "reaction survives");
	check(x.timeLeft == w.timeLeft, "capture survives");
}

//Random situations: rules that always have to hold
void sanity() {
	for(uint n = 0; n < 20000; ++n) {
		randomSeed(n);
		array<FightOption@> o;
		uint cnt = uint(randomd(0, 9));
		double joined = 0;
		for(uint i = 0; i < cnt; ++i) {
			bool j = randomd() < 0.4, h = j && randomd() < 0.6;
			auto@ f = fleet(h ? 0.0 : randomd(5, 250), j, h, h, randomd(0.2, 2));
			f.index = i;
			o.insertLast(f);
			if(j) joined += f.strength;
		}
		double theirs = randomd(0, 10), value = pow(10, randomd(2, 4));
		bool must = randomd() < 0.1, isAttack = randomd() < 0.3;
		BattleJudge j;
		j.losing.due = 0;
		double deadline = randomd() < 0.5 ? INFINITY : randomd(20, 200);
		uint d = j.decide(rules, o, theirs, value, deadline, must, isAttack);
		check(o.length == cnt && j.plan.count <= cnt, "plan fits");
		check(!(must && d == BD_Withdraw && cnt > 0), "home is not given up, case " + n);
		if(d == BD_Fight || d == BD_Gather)
			check(j.plan.count > 0 && (must || j.plan.score > 0), "a fight has a gain, case " + n);
		//More enemies never turn "leave" into "fight" for the same fleets
		if(d == BD_Withdraw && !must) {
			BattleJudge k;
			k.losing.due = 0;
			uint e = k.decide(rules, o, theirs * 1.5, value, deadline, must, isAttack);
			if(e == BD_Fight || e == BD_Gather) {
				string l = "";
				for(uint i = 0; i < o.length; ++i)
					l += " " + fixed(o[i].strength, 2) + "@" + int(o[i].arrival) + (o[i].joined ? "j" : "") + (o[i].here ? "h" : "");
				print("  case " + n + ": enemy " + fixed(theirs, 2) + " value " + int(value) + " deadline " + int(min(deadline, 9999.0)) + (isAttack ? " attack" : "") + l
					+ ", first here " + fixed(j.here, 2) + " score " + int(j.hereScore) + " plan " + j.plan.count + " " + int(j.plan.score)
					+ ", second score " + int(k.hereScore) + " plan " + k.plan.count + " " + int(k.plan.score));
			}
			check(e == BD_Withdraw || e == BD_Stay || theirs <= 0, "stronger enemy, case " + n + ": " + name(e));
		}
	}
}

string text(array<uint>@ team) {
	string l = "";
	for(uint i = 0; i < team.length; ++i)
		l += team[i] + " ";
	return l;
}

void team() {
	{ array<double> s = {33500, 20000, 33500}; auto@ t = captureTeam(s, 6000); check(t.length == 1 && t[0] == 1, "one fleet is enough, the emptiest that can: " + text(t)); }
	{ array<double> s = {33500, 20000, 30000}; auto@ t = captureTeam(s, 36000); check(t.length == 2 && t[0] == 0 && t[1] == 2, "loyalty 6 needs two: " + text(t)); }
	{ array<double> s = {10000, 12000}; check(captureTeam(s, 36000).length == 0, "too few supplies together"); }
	{ array<double> s; check(captureTeam(s, 1).length == 0, "no fleets"); }
	for(uint n = 0; n < 5000; ++n) {
		array<double> s;
		double total = 0, needed = randomd(1, 90000);
		for(uint i = 0, cnt = uint(randomd(1, 8)); i < cnt; ++i) {
			s.insertLast(randomd(0, 33500));
			total += s[i];
		}
		auto@ t = captureTeam(s, needed);
		double have = 0, least = INFINITY;
		for(uint i = 0; i < t.length; ++i) {
			have += s[t[i]];
			least = min(least, s[t[i]]);
			check(t.find(t[i]) == int(i), "every fleet once");
		}
		check((t.length != 0) == (total >= needed), "a team exactly when the supplies are enough");
		check(t.length == 0 || (have >= needed && have - least < needed), "nobody too many");
	}
}
