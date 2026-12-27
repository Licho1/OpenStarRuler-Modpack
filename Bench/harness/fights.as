// Simulated sieges: a planet of the AI is under attack, the fleets of the AI are at different distances.
// Compares ways to lead the fleets over many random situations. The judge is the code of the mod, the simulation is a simple model:
// the losses follow the exponent and the luck that were measured in real fights, flights take their time, planets fall after a while.
// Strength 1 is one fleet, which costs 500.
const double FLEET_COST = 500;
//A fleet is at the gathering this long before a straight flight would end in orbit of the planet
const double GATHER_LEAD = 22;
//Seconds from the gathering to the fight and to the orbit of the planet, where the capture stops: medians of 49 fights of the game with the
//straight flight. Fleets that stop at the edge of the system first need 63 and 127 seconds
double fightAfter = 44, orbitAfter = 92;
//Whether the AI calculates this time. Without it the plan uses CombatRules.gatherApproach
bool knowsFlight = true;
//How long the planets hold
double holdMin = 60, holdMax = 200;

enum Policy {
	P_Never,
	//Every fleet flies in at once
	P_Rush,
	//All fleets gather, go in when they are 1.22 times as strong, fight to the end
	P_Gather,
	P_Judge,
	P_COUNT,
};
array<string> policyNames = {"never", "rush", "gather", "judge"};

enum Where { W_Free, W_Flying, W_Waiting, W_Inside, W_Leaving };

final class SimFleet {
	double strength = 1;
	double start = 1;
	//Flight time to the system from where it is
	double eta = 0;
	uint where = W_Free;
	bool joined = false;
	bool gathering = false;
	//Flies in with the group that gathered
	bool entering = false;
	double timer = 0;
	//Seconds in the system until it is in orbit
	double orbit = 0;
};

//What happens in one situation, the same for every policy
final class Case {
	array<double> distance, strength;
	array<double> etaError;
	double enemy = 0;
	//A second enemy group that nobody knows about
	double second = 0, secondTime = 0;
	double value = 0, fallTime = 0;
	//Luck of our side in fights
	double luck = 1;
};

final class Outcome {
	double score = 0;
	double ownLost = 0;
	double enemyLost = 0;
	bool planetLost = false;
	bool fought = false;
	uint withdrawals = 0;
};

const CombatRules WORLD;
//How long before the enemy arrives the AI knows about it
double warning = 0;
//Whether the fleets gather in the system when they are there before the enemy
bool inside_ = true;
//Fleets shoot after they came near, and take less fire while they leave
double approachTime = 15, leaveTime = 20, leaveFire = 0.16;

double randomNormal() {
	double s = 0;
	for(uint i = 0; i < 12; ++i)
		s += randomd();
	return s - 6;
}

Case@ makeCase(uint seed, bool reinforcements) {
	randomSeed(seed);
	Case c;
	uint count = 1 + uint(randomd(0, 7.99));
	double near = randomd(40, 120), far = randomd(100, 260), farPart = randomd();
	for(uint i = 0; i < count; ++i) {
		c.distance.insertLast(randomd() < farPart ? far * randomd(0.9, 1.1) : near * randomd(0.9, 1.1));
		c.strength.insertLast(randomd(0.7, 1.3));
		c.etaError.insertLast(randomd(0.95, 1.15));
	}
	c.enemy = randomd(1, 8);
	if(reinforcements && randomd() < 0.3) {
		c.second = randomd(1, 8);
		c.secondTime = randomd(20, 300);
	}
	double r = randomd();
	c.value = r < 0.35 ? 100.0 : pow(10, randomd(2.3, 3.8));
	c.fallTime = randomd(holdMin, holdMax);
	c.luck = exp(randomNormal() * 0.177);
	return c;
}

double total(array<SimFleet@>& fleets, uint where) {
	double s = 0;
	for(uint i = 0; i < fleets.length; ++i) {
		if(fleets[i].where == where && (where != W_Inside || fleets[i].timer <= 0))
			s += fleets[i].strength;
	}
	return s;
}

bool inOrbit(array<SimFleet@>& fleets) {
	for(uint i = 0; i < fleets.length; ++i) {
		if(fleets[i].where == W_Inside && fleets[i].timer <= 0 && fleets[i].orbit <= 0 && fleets[i].strength > 0)
			return true;
	}
	return false;
}

//The fleet leaves the gathering
void enter(SimFleet@ f) {
	f.where = W_Flying;
	f.eta = fightAfter - approachTime;
	f.orbit = orbitAfter - fightAfter;
}

void damage(array<SimFleet@>& fleets, uint where, double part) {
	for(uint i = 0; i < fleets.length; ++i) {
		auto@ f = fleets[i];
		if(f.where != where || (where == W_Inside && f.timer > 0))
			continue;
		f.strength *= max(1.0 - part, 0.0);
		if(f.strength < f.start * 0.1) {
			f.strength = 0;
			f.joined = false;
			f.where = W_Free;
		}
	}
}

Outcome@ simulate(Case@ c, uint policy, CombatRules@ rules, bool verbose = false) {
	gameTime = 1000;
	Outcome out_;
	array<SimFleet@> fleets;
	double startStrength = 0;
	for(uint i = 0; i < c.distance.length; ++i) {
		SimFleet f;
		f.strength = f.start = c.strength[i];
		f.eta = c.distance[i];
		fleets.insertLast(f);
		startStrength += f.start;
	}
	double enemy = c.enemy, enemyTotal = c.enemy, captured = 0, retake = 0;
	bool secondCame = c.second <= 0, active = policy != P_Never, gathering = false, started = false;
	double gatherDeadline = 0, nextWeigh = 0, nextDecision = 0;
	Reaction attack;
	BattleJudge judge;
	CaptureWatch watch;

	for(uint tick = 0; tick < 900; ++tick) {
		gameTime += 1;
		if(!secondCame && tick >= c.secondTime) {
			secondCame = true;
			enemy += c.second;
			enemyTotal += c.second;
		}

		//Flights
		for(uint i = 0; i < fleets.length; ++i) {
			auto@ f = fleets[i];
			if(f.strength <= 0)
				continue;
			if(f.where == W_Inside) {
				if(f.timer <= 0)
					f.orbit -= 1;
				f.timer -= 1;
			}
			else if(f.where == W_Leaving) {
				f.timer -= 1;
				if(f.timer <= 0) {
					f.where = f.joined ? W_Flying : W_Free;
					f.eta = f.joined ? GATHER_LEAD : 60.0;
					f.orbit = 0;
				}
			}
			else if(f.where == W_Flying) {
				f.eta -= 1.0 / c.etaError[i];
				if(f.gathering && f.eta <= GATHER_LEAD) {
					f.eta = GATHER_LEAD;
					f.where = W_Waiting;
				}
				else if(f.eta <= 0) {
					f.where = W_Inside;
					f.timer = approachTime;
				}
			}
		}

		//Fight
		double inside = total(fleets, W_Inside), leaving = total(fleets, W_Leaving);
		bool enemyHere = tick >= warning;
		if(enemyHere && enemy > 0 && inside + leaving > 0) {
			out_.fought = true;
			double e = WORLD.lossExponent;
			double both = inside + enemy;
			double g = WORLD.lossSpeed * pow(both, 2.0 - e);
			double ourLoss = inside > 0 ? g * pow(enemy, e - 1.0) * (enemy / both + inside / both) / c.luck : 0.0;
			double theirLoss = inside > 0 ? g * pow(inside, e - 1.0) * c.luck : 0.0;
			if(inside > 0)
				damage(fleets, W_Inside, ourLoss / inside);
			if(leaving > 0)
				damage(fleets, W_Leaving, WORLD.lossSpeed * leaveFire * pow(enemy + leaving, 2.0 - e) * pow(enemy, e - 1.0) / leaving);
			enemy = max(enemy - theirLoss, 0.0);
			if(enemy < enemyTotal * 0.03)
				enemy = 0;
		}
		inside = total(fleets, W_Inside);

		//Capture, stops while a defender is there
		if(enemyHere && enemy > 0 && !inOrbit(fleets))
			captured = min(captured + 1.0 / c.fallTime, 1.0);
		else if(captured < 1.0)
			captured = max(captured - 1.0 / c.fallTime, 0.0);
		if(captured >= 1.0)
			out_.planetLost = true;
		if(out_.planetLost && enemy <= 0 && inside > 0)
			retake += 1;
		if(enemy <= 0 && secondCame && (!out_.planetLost || inside <= 0 || retake > 60))
			break;

		if(!active || enemy <= 0)
			continue;

		//The AI notices the attack
		if(!started) {
			if(!attack.ready(rules, true))
				continue;
			started = true;
		}
		watch.see(captured < 1.0 ? captured : 0.0);
		double fallTime = out_.planetLost ? INFINITY : watch.timeLeft;
		if(fallTime == INFINITY && !out_.planetLost)
			fallTime = rules.fallTimeGuess + max(warning - tick, 0.0);

		if(policy != P_Judge) {
			if(policy == P_Rush || !gathering) {
				for(uint i = 0; i < fleets.length; ++i) {
					auto@ f = fleets[i];
					if(f.where != W_Free || f.strength <= 0 || f.joined)
						continue;
					f.joined = true;
					f.where = W_Flying;
					f.gathering = policy == P_Gather;
				}
				if(policy == P_Gather) {
					gathering = true;
					gatherDeadline = gameTime + 300;
				}
			}
			if(policy == P_Gather) {
				bool allHere = true;
				for(uint i = 0; i < fleets.length; ++i)
					allHere = allHere && (fleets[i].strength <= 0 || fleets[i].where == W_Waiting || !fleets[i].gathering);
				double here = total(fleets, W_Waiting);
				if(here > 0 && allHere && here >= enemy * 1.22) {
					for(uint i = 0; i < fleets.length; ++i) {
						if(fleets[i].where == W_Waiting) {
							enter(fleets[i]);
							fleets[i].gathering = false;
						}
					}
				}
			}
			continue;
		}

		//The same steps as in War.as
		if(gathering) {
			double here = 0, all = 0, hereCost = 0, allCost = 0, rest = 0;
			bool allHere = true;
			for(uint i = 0; i < fleets.length; ++i) {
				auto@ f = fleets[i];
				if(!f.joined)
					continue;
				all += f.strength;
				allCost += f.start * FLEET_COST;
				if(f.where == W_Waiting) {
					here += f.strength;
					hereCost += f.start * FLEET_COST;
				}
				else {
					allHere = false;
					rest = max(rest, f.where == W_Leaving ? f.timer : f.eta - GATHER_LEAD);
				}
			}
			uint r = decideGathering(rules, here, all, neededStrength(rules, enemy, out_.planetLost ? c.value * rules.retakeValueFactor : c.value, FLEET_COST), allHere, false, gatherDeadline);
			if(r == GR_Wait && !out_.planetLost && goesEarly(rules, here, hereCost, all, allCost, rest, knowsFlight ? orbitAfter : rules.gatherApproach, enemy, c.value, fallTime))
				r = GR_Go;
			if(r == GR_Wait)
				continue;
			gathering = false;
			for(uint i = 0; i < fleets.length; ++i) {
				auto@ f = fleets[i];
				if(!f.joined)
					continue;
				f.gathering = false;
				if(f.where == W_Waiting) {
					f.where = W_Free;
					f.entering = r == GR_Go;
					if(r == GR_Go)
						enter(f);
				}
				if(r == GR_Abort) {
					f.joined = false;
					if(f.where == W_Flying)
						f.where = W_Free;
				}
			}
			if(verbose)
				print(int(gameTime - 1000) + ": gathering " + (r == GR_Go ? "go" : "abort") + " here " + fixed(here, 1) + " enemy " + fixed(enemy, 1));
			if(r == GR_Abort) {
				nextDecision = gameTime + rules.giveUpPause;
				judge.losing.due = -1;
			}
			continue;
		}
		if(gameTime < nextWeigh || gameTime < nextDecision)
			continue;
		nextWeigh = gameTime + rules.weighInterval;

		array<FightOption@> options;
		for(uint i = 0; i < fleets.length; ++i) {
			auto@ f = fleets[i];
			if(f.strength <= 0 || (f.where == W_Leaving && !f.joined))
				continue;
			FightOption o;
			o.index = i;
			o.strength = f.strength;
			o.cost = f.start * FLEET_COST;
			o.joined = f.joined;
			o.here = f.where == W_Inside || (f.where == W_Flying && f.entering);
			o.fighting = f.where == W_Inside && f.timer <= 0;
			o.arrival = o.here ? 0.0 : f.eta;
			o.entry = o.flight = o.arrival;
			if(knowsFlight)
				o.gatherExtra = orbitAfter - GATHER_LEAD;
			options.insertLast(o);
		}
		double comesIn = inside_ ? max(warning - tick, 0.0) : 0.0;
		if(comesIn > 0) {
			waitForEnemy(options, comesIn);
			fallTime -= comesIn;
		}
		uint d = judge.decide(rules, options, enemy, out_.planetLost ? c.value * rules.retakeValueFactor : c.value, fallTime, false, false);
		if(d == BD_Stay)
			continue;
		if(verbose)
			print(int(gameTime - 1000) + ": decision " + d + " enemy " + fixed(enemy, 1) + " here " + fixed(judge.here, 1) + " score " + int(judge.hereScore)
				+ " plan " + judge.plan.count + " str " + fixed(judge.plan.strength, 1) + " score " + int(judge.plan.score) + " in " + int(judge.plan.arrival) + " falls " + fixed(min(fallTime, 9999.0), 0));
		if(d == BD_Withdraw) {
			for(uint i = 0; i < fleets.length; ++i) {
				auto@ f = fleets[i];
				if(!f.joined)
					continue;
				f.joined = false;
				f.entering = false;
				if(f.where == W_Inside) {
					f.where = W_Leaving;
					f.timer = leaveTime;
					if(f.strength > 0)
						out_.withdrawals += 1;
				}
				else if(f.where != W_Leaving) {
					f.where = W_Free;
				}
			}
			nextDecision = gameTime + rules.giveUpPause;
			continue;
		}
		for(uint i = 0; i < judge.plan.count; ++i)
			fleets[int(options[i].index)].joined = true;
		for(uint i = 0; i < fleets.length; ++i) {
			auto@ f = fleets[i];
			if(!f.joined)
				continue;
			if(d == BD_Gather) {
				f.gathering = true;
				f.entering = false;
				if(f.where == W_Inside) {
					f.where = W_Leaving;
					f.timer = leaveTime;
				}
			}
			if(f.where == W_Free)
				f.where = W_Flying;
		}
		if(d == BD_Gather) {
			gathering = true;
			gatherDeadline = gameTime + min(judge.plan.arrival * 1.25 + 30.0, 240.0);
		}
	}

	double left = 0;
	for(uint i = 0; i < fleets.length; ++i)
		left += fleets[i].strength;
	out_.ownLost = startStrength - left;
	out_.enemyLost = enemyTotal - enemy;
	double part = !out_.planetLost ? (enemy > 0 ? 0.0 : 1.0) : (retake > 60 ? WORLD.retakeValueFactor : 0.0);
	//The planet falls later when the enemy stays there
	out_.score = c.value * part + (out_.enemyLost * WORLD.enemyLossWeight - out_.ownLost) * FLEET_COST;
	return out_;
}

const uint CASES = 1500;

void row(const string& name, CombatRules@ rules, uint policy, bool reinforcements, double low = 0, double high = 99) {
	double score = 0, own = 0, their = 0, saved = 0, withdrawn = 0, worst = 0;
	uint n = 0, valuable = 0;
	for(uint i = 0; i < CASES; ++i) {
		auto@ c = makeCase(i, reinforcements);
		double ours = 0;
		for(uint k = 0; k < c.strength.length; ++k)
			ours += c.strength[k];
		double odds = ours / c.enemy;
		if(odds < low || odds >= high)
			continue;
		auto@ o = simulate(c, policy, rules);
		n += 1;
		score += o.score;
		own += o.ownLost;
		their += o.enemyLost;
		if(o.withdrawals > 0)
			withdrawn += 1;
		if(c.value > 100) {
			valuable += 1;
			if(!o.planetLost)
				saved += 1;
		}
	}
	print(name + "  n " + n + "  score " + fixed(score / n, 0) + "  own lost " + fixed(own / n, 2) + "  enemy lost " + fixed(their / n, 2)
		+ "  never lost the planet " + fixed(100.0 * saved / valuable, 0) + "%  withdrew " + fixed(100.0 * withdrawn / n, 0) + "%");
}

//Checks the model against the real fights
void model() {
	CombatRules rules;
	for(uint n = 0; n < 3; ++n) {
		double ours = n == 0 ? 4.0 : (n == 1 ? 3.0 : 6.0), theirs = n == 0 ? 2.0 : (n == 1 ? 1.0 : 5.0);
		Case c;
		for(uint i = 0; i < uint(ours); ++i) {
			c.distance.insertLast(1);
			c.strength.insertLast(1);
			c.etaError.insertLast(1);
		}
		c.enemy = theirs;
		c.fallTime = 1000;
		auto@ o = simulate(c, P_Rush, rules);
		print(fixed(ours, 0) + " against " + fixed(theirs, 0) + ": the winner keeps " + fixed(1 - o.ownLost / ours, 2) + ", enemy lost " + fixed(o.enemyLost / theirs, 2)
			+ ", seconds " + int(gameTime - 1000 - rules.reactionDelay - approachTime));
	}
}

void main() {
	model();
	CombatRules rules;
	for(uint r = 0; r < 2; ++r) {
		print(r == 0 ? "--- no surprises" : "--- a second enemy group can arrive");
		for(uint p = 0; p < P_COUNT; ++p)
			row(policyNames[p], rules, p, r == 1);
		for(uint p = 0; p < P_COUNT; ++p)
			row("  even odds (0.7-1.4): " + policyNames[p], rules, p, r == 1, 0.7, 1.4);
	}
}

//What it is worth to see the enemy before it arrives
void warned() {
	CombatRules rules;
	for(uint n = 0; n < 2; ++n) {
	inside_ = n == 1;
	print(inside_ ? "--- gather in the system" : "--- gather outside");
	for(warning = 0; warning <= 120; warning += 30) {
		row("warning " + int(warning) + " s", rules, P_Judge, true);
		row("   even odds (0.7-1.4)", rules, P_Judge, true, 0.7, 1.4);
		row("   better odds (1.4-3)", rules, P_Judge, true, 1.4, 3);
	}
	}
	warning = 0;
	inside_ = true;
}

//Cases where another policy did much better than the judge
void regret() {
	CombatRules rules;
	double sum = 0;
	array<uint> count(P_COUNT);
	array<uint> bad;
	array<double> size;
	for(uint i = 0; i < CASES; ++i) {
		auto@ c = makeCase(i, true);
		double mine = simulate(c, P_Judge, rules).score, best = mine;
		uint who = P_Judge;
		for(uint p = 0; p < P_Judge; ++p) {
			double s = simulate(c, p, rules).score;
			if(s > best + 1) {
				best = s;
				who = p;
			}
		}
		count[who] += 1;
		sum += best - mine;
		if(best - mine > 1500) {
			bad.insertLast(i);
			size.insertLast(best - mine);
		}
	}
	print("mean regret " + fixed(sum / CASES, 0) + ", best: never " + count[0] + " rush " + count[1] + " gather " + count[2] + " judge " + count[3] + ", bad cases " + bad.length);
	for(uint k = 0; k < bad.length && k < 12; ++k) {
		auto@ c = makeCase(bad[k], true);
		string fleets = "";
		for(uint i = 0; i < c.distance.length; ++i)
			fleets += " " + fixed(c.strength[i], 1) + "@" + int(c.distance[i]);
		print("== case " + bad[k] + " regret " + int(size[k]) + " enemy " + fixed(c.enemy, 1) + " second " + fixed(c.second, 1) + "@" + int(c.secondTime) + " value " + int(c.value)
			+ " falls " + int(c.fallTime) + " luck " + fixed(c.luck, 2) + " fleets" + fleets);
		for(uint p = 0; p < P_COUNT; ++p) {
			auto@ o = simulate(c, p, rules, p == P_Judge);
			print("   " + policyNames[p] + " " + int(o.score) + " own lost " + fixed(o.ownLost, 1) + " enemy lost " + fixed(o.enemyLost, 1) + (o.planetLost ? " planet lost" : ""));
		}
	}
}

//Changes one number at a time
void sweep() {
	array<string> names = {"as it is", "withdrawLoss 0.15", "withdrawLoss 0.25", "withdrawLoss 0.5", "changeMargin 0", "changeMargin 0.2", "winSharpness 3.5", "winSharpness 7",
		"lossSpeed / 2", "lossSpeed * 2", "retakeValue 0.2", "retakeValue 0.8", "fleetUseCost 0", "fleetUseCost 0.1", "gatherSpread 4", "gatherSpread 20",
		"fallTimeGuess 50", "fallTimeGuess 130", "delay 4", "delay 30", "delay 60", "lossExponent 1.25", "lossExponent 1.75"};
	for(uint i = 0; i < names.length; ++i) {
		CombatRules r;
		switch(i) {
			case 1: r.withdrawLoss = 0.15; break;
			case 2: r.withdrawLoss = 0.25; break;
			case 3: r.withdrawLoss = 0.5; break;
			case 4: r.changeMargin = 0; break;
			case 5: r.changeMargin = 0.2; break;
			case 6: r.winSharpness = 3.5; break;
			case 7: r.winSharpness = 7; break;
			case 8: r.lossSpeed /= 2; break;
			case 9: r.lossSpeed *= 2; break;
			case 10: r.retakeValueFactor = 0.2; break;
			case 11: r.retakeValueFactor = 0.8; break;
			case 12: r.fleetUseCost = 0; break;
			case 13: r.fleetUseCost = 0.1; break;
			case 14: r.gatherSpread = 4; break;
			case 15: r.gatherSpread = 20; break;
			case 16: r.fallTimeGuess = 50; break;
			case 17: r.fallTimeGuess = 130; break;
			case 18: r.reactionDelay = 4; break;
			case 19: r.reactionDelay = 30; break;
			case 20: r.reactionDelay = 60; break;
			case 21: r.lossExponent = 1.25; break;
			case 22: r.lossExponent = 1.75; break;
		}
		row(names[i], r, P_Judge, true);
	}
}

//What the straight flight and the calculated time are worth
void approach() {
	array<string> names = {"stops at the edge, plan with 35 s", "stops at the edge, real time", "straight flight, plan with 35 s", "straight flight, real time"};
	for(uint n = 0; n < 3; ++n) {
		holdMin = n == 0 ? 60 : (n == 1 ? 180 : 240);
		holdMax = n == 0 ? 200 : (n == 1 ? 240 : 360);
		print("--- planets that hold for " + int(holdMin) + " to " + int(holdMax) + " s, a second enemy group can arrive");
		for(uint i = 0; i < names.length; ++i) {
			CombatRules rules;
			fightAfter = i < 2 ? 63 : 44;
			orbitAfter = i < 2 ? 127 : 92;
			knowsFlight = i % 2 == 1;
			row(names[i], rules, P_Judge, true);
			row("     better odds (1.2-3)", rules, P_Judge, true, 1.2, 3);
		}
	}
	holdMin = 60;
	holdMax = 200;
}
