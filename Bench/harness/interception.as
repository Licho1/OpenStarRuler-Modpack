// Tests of the flight forecast. The flights use the flight model of the game: speed up to the middle, then brake.
CombatRules rules;

FlightTarget@ spot(double x, double z, double radius = 1000) {
	FlightTarget t;
	t.position = vec3d(x, 0, z);
	t.radius = radius;
	return t;
}

//A fleet that flies as in the game
final class Flight {
	vec3d position, velocity, acceleration, goal;
	double accel = 2;
	bool turned = false;
	bool arrived = false;

	void fly(double time) {
		vec3d line = goal - position;
		double left = line.length;
		double speed = velocity.length;
		vec3d dir = line.normalized();
		double along = velocity.dot(dir);
		vec3d side = velocity - dir * along;
		if(left < 30 && speed < accel * 6) {
			arrived = true;
			velocity = vec3d();
			acceleration = vec3d();
			return;
		}
		//First stop the movement to the side or away, then speed up or brake on the line
		if(along < -0.5 || side.length > accel * time)
			acceleration = velocity.normalized(-accel);
		else if(along * along / (2.0 * accel) >= left - along * time)
			acceleration = dir * -min(accel * 1.1, along * along / (2.0 * max(left, 0.1)));
		else
			acceleration = dir * accel;
		position = position + velocity * time + acceleration * (time * time * 0.5);
		velocity = velocity + acceleration * time;
	}
};

string pct(array<double>& shares) {
	string l = "";
	for(uint i = 0; i < shares.length; ++i)
		l += int(shares[i] * 100 + 0.5) + " ";
	return l;
}

void main() {
	direct();
	passing();
	line();
	turnAround();
	lost();
	savedTrack();
	reactions();
	feints();
	entering();
	together();
	real(true);
}

//Everything a flight shows us, once per second
void direct() {
	array<FlightTarget@> systems = {spot(12000, 0), spot(0, 9000), spot(-7000, 0)};
	array<double> shares, arrivals;
	Flight f;
	f.goal = vec3d(12000, 0, 300);
	FleetTrack t;
	double real = 0, first = -1, sure = -1, worst = 0;
	array<double> guesses;
	for(uint i = 0; i < 400 && !f.arrived; ++i) {
		f.fly(1);
		gameTime += 1;
		t.see(rules, f.position, f.velocity, f.acceleration, 1);
		forecast(rules, t, systems, shares, arrivals);
		guesses.insertLast(shares[0] > 0.4 ? arrivals[0] : -1);
		if(first < 0 && shares[0] > 0.4)
			first = i;
		if(sure < 0 && t.braking)
			sure = i;
		real = i;
	}
	double end = gameTime;
	for(uint i = 5; i + 10 < guesses.length; ++i)
		worst = max(worst, abs(guesses[i] - end));
	print("direct: flight " + int(real) + " s, target known after " + int(first) + ", brakes after " + int(sure) + ", arrival wrong by at most " + int(worst) + " s\n");
	check(first >= 0 && first < 5, "the target is known at once when it is alone on the line");
	check(sure > real * 0.4 && sure < real * 0.6, "brakes in the middle");
	check(worst < 12, "arrival time");
}

void passing() {
	//Our system is half way to a system of somebody else
	array<FlightTarget@> systems = {spot(8000, 700), spot(20000, 0)};
	array<double> shares, arrivals;
	Flight f;
	f.goal = vec3d(20000, 0, 0);
	FleetTrack t;
	double passed = -1, high = 0;
	for(uint i = 0; i < 400 && !f.arrived; ++i) {
		f.fly(1);
		gameTime += 1;
		t.see(rules, f.position, f.velocity, f.acceleration, 1);
		forecast(rules, t, systems, shares, arrivals);
		high = max(high, shares[0]);
		if(passed < 0 && shares[0] == 0)
			passed = f.position.x;
	}
	print("passing: at most " + int(high * 100) + " %, ruled out at " + int(passed) + " of 8000\n");
	check(passed > 0 && passed < 5500, "a passing fleet is recognised before it is here");
	check(shares[1] == 1, "and we know where it stops");
}

void line() {
	array<FlightTarget@> systems = {spot(6000, 0), spot(12000, 0), spot(18000, 0)};
	array<double> shares, arrivals;
	for(uint goal = 0; goal < 3; ++goal) {
		Flight f;
		f.goal = systems[goal].position;
		FleetTrack t;
		string l = "line, target " + goal + ":";
		double known = -1;
		uint n = 0;
		for(uint i = 0; i < 400 && !f.arrived; ++i) {
			f.fly(1);
			gameTime += 1;
			t.see(rules, f.position, f.velocity, f.acceleration, 1);
			forecast(rules, t, systems, shares, arrivals);
			if(i % 25 == 2)
				l += "  " + i + "s " + pct(shares);
			if(known < 0 && shares[goal] > 0.99)
				known = i;
			n = i;
		}
		print(l + " known after " + int(known) + " of " + n + " s\n");
		check(known >= 0 && known <= n * 0.6, "the target of three on a line is known when the fleet brakes");
	}
}

void turnAround() {
	array<FlightTarget@> systems = {spot(15000, 0), spot(0, 0)};
	array<double> shares, arrivals;
	Flight f;
	f.goal = vec3d(15000, 0, 0);
	FleetTrack t;
	double gone = -1;
	for(uint i = 0; i < 400 && !f.arrived; ++i) {
		if(i == 40)
			f.goal = vec3d();
		f.fly(1);
		gameTime += 1;
		t.see(rules, f.position, f.velocity, f.acceleration, 1);
		forecast(rules, t, systems, shares, arrivals);
		if(i >= 40 && gone < 0 && shares[0] < 0.2)
			gone = i;
	}
	print("turn around at 40 s: threat gone after " + int(gone) + " s\n");
	check(gone >= 40 && gone <= 43, "a fleet that turns around is recognised at once");
	check(shares[1] == 1, "it is at home again");
}

//We see the fleet only for a short time
void lost() {
	array<FlightTarget@> systems = {spot(12000, 0), spot(0, 9000)};
	array<double> shares, arrivals;
	Flight f;
	f.goal = vec3d(12000, 0, 0);
	FleetTrack t;
	double promise = 0;
	for(uint i = 0; i < 400 && !f.arrived; ++i) {
		f.fly(1);
		gameTime += 1;
		if(i > 10 && i < 25)
			t.see(rules, f.position, f.velocity, f.acceleration, 1);
		forecast(rules, t, systems, shares, arrivals);
		if(i == 60)
			promise = arrivals[0];
	}
	check(abs(promise - gameTime) < 12, "arrival from an old sight: wrong by " + int(promise - gameTime) + " s");
}

void savedTrack() {
	FleetTrack a, b;
	a.see(rules, vec3d(1, 2, 3), vec3d(50, 0, 0), vec3d(-2, 0, 0), 7);
	SaveFile file;
	a.save(file);
	b.load(file);
	check(b.position.z == 3 && b.course.x == 1 && b.speed == 50 && b.accel == 2 && b.strength == 7 && b.seen == a.seen
		&& b.moving && b.braking && file.pos == file.data.length, "save and load");
}

//Flies one fleet and asks every second whether the AI prepares. Returns how often the answer changed.
uint watchFlight(Flight& f, array<FlightTarget@>& systems, Threat& threat, FleetTrack& t, double& prepared, double seenFrom = 0, double seenTo = 10000) {
	array<double> shares, arrivals;
	uint changes = 0;
	prepared = -1;
	for(uint i = 0; i < 400 && !f.arrived; ++i) {
		f.fly(1);
		gameTime += 1;
		if(i >= seenFrom && i < seenTo)
			t.see(rules, f.position, f.velocity, f.acceleration, 1);
		if(t.seen < 0)
			continue;
		forecast(rules, t, systems, shares, arrivals);
		bool before = threat.active;
		threat.add(rules, t, shares[0], arrivals[0]);
		if(threat.decide(rules, 5) != before) {
			changes += 1;
			if(prepared < 0)
				prepared = gameTime;
		}
	}
	return changes;
}

void reactions() {
	for(int diff = 0; diff < 4; ++diff) {
		rules.setDifficulty(diff);
		Flight f;
		f.goal = vec3d(12000, 0, 0);
		array<FlightTarget@> systems = {spot(12000, 0), spot(0, 9000)};
		Threat threat;
		FleetTrack t;
		double prepared = 0;
		uint changes = watchFlight(f, systems, threat, t, prepared);
		print("difficulty " + diff + ": prepares " + int(gameTime - prepared) + " s before the fleet is there\n");
		check(changes == 1 && threat.active, "one decision for one attack");
		check(gameTime - prepared > 60, "early enough");
	}
	rules.setDifficulty(2);
	{
		//Seen only between the seconds 5 and 40
		Flight f;
		f.goal = vec3d(12000, 0, 0);
		array<FlightTarget@> systems = {spot(12000, 0)};
		Threat threat;
		FleetTrack t;
		double prepared = 0;
		check(watchFlight(f, systems, threat, t, prepared, 5, 40) == 1 && threat.active, "goes on when the fleet is out of sight");
		array<double> shares, arrivals;
		for(uint i = 0; i < 60; ++i) {
			gameTime += 1;
			forecast(rules, t, systems, shares, arrivals);
			threat.add(rules, t, shares[0], arrivals[0]);
			threat.decide(rules, 5);
		}
		check(!threat.active, "gives up when nobody arrives");
	}
	{
		Flight f;
		f.goal = vec3d(12000, 0, 0);
		array<FlightTarget@> systems = {spot(12000, 0)};
		Threat threat;
		FleetTrack t;
		array<double> shares, arrivals;
		bool any = false;
		for(uint i = 0; i < 400 && !f.arrived; ++i) {
			f.fly(1);
			gameTime += 1;
			t.see(rules, f.position, f.velocity, f.acceleration, 0.1);
			forecast(rules, t, systems, shares, arrivals);
			threat.add(rules, t, shares[0], arrivals[0]);
			any = any || threat.decide(rules, 5);
		}
		check(!any, "nobody reacts to a scout");
	}
}

//A human who flies towards our system and back again, as often as they can
//Fleets count either as coming or as being in the system, never as both
void entering() {
	array<FlightTarget@> systems = {spot(12000, 0), spot(0, 9000)};
	for(int diff = 0; diff < 4; ++diff) {
		rules.setDifficulty(diff);
		array<Flight> f(3);
		array<FleetTrack> t(3);
		Threat threat;
		array<double> shares, arrivals;
		double most = 0;
		uint wrong = 0;
		bool prepared = false;
		for(uint i = 0; i < f.length; ++i) {
			f[i].goal = systems[0].position;
			f[i].position = vec3d(-600.0 * i, 0, 0);
		}
		for(uint s = 0; s < 300; ++s) {
			gameTime += 1;
			double inside = 0;
			for(uint i = 0; i < f.length; ++i) {
				if(!f[i].arrived)
					f[i].fly(1);
				t[i].see(rules, f[i].position, f[i].arrived ? vec3d() : f[i].velocity, f[i].arrived ? vec3d() : f[i].acceleration, 1);
				if(f[i].position.distanceTo(systems[0].position) < systems[0].radius) {
					inside += 1;
					threat.entered(t[i]);
					continue;
				}
				forecast(rules, t[i], systems, shares, arrivals);
				threat.add(rules, t[i], shares[0], arrivals[0]);
			}
			threat.decide(rules, 5);
			prepared = prepared || threat.active;
			most = max(most, inside + threat.strength);
			if(inside == f.length && threat.active)
				wrong += 1;
		}
		check(prepared, "prepares for three fleets");
		check(most < 3.01, "nobody counts twice: " + fixed(most, 1));
		check(wrong == 0, "the threat ends when all fleets are inside");
		check(threat.falseAlarms == 0, "an enemy that comes is no false alarm");
	}
	//A scout in the system does not end the threat of a big fleet that is out of sight for a moment
	Threat threat;
	FleetTrack big, scout;
	big.strength = 3;
	scout.strength = 0.1;
	for(uint s = 0; s < 40; ++s) {
		gameTime += 1;
		if(s != 30)
			threat.add(rules, big, 1, gameTime + 60);
		threat.entered(scout);
		threat.decide(rules, 5);
	}
	check(threat.active, "a scout in the system does not end a threat");
	rules.setDifficulty(2);
}

//Four fleets side by side fly to a system, and other systems are near their line. We prepare for all four or for nobody.
void together() {
	uint partly = 0, partlyAlone = 0, prepared = 0;
	for(uint seed = 1; seed <= 200; ++seed) {
		randomSeed(seed);
		array<FlightTarget@> systems = {spot(12000, 0), spot(randomd(12000, 20000), randomd(800, 2500)), spot(randomd(15000, 25000), randomd(-2500, -800))};
		array<Flight> f(4);
		array<FleetTrack> t(4);
		for(uint i = 0; i < f.length; ++i) {
			f[i].position = vec3d(randomd(-600, 600), 0, randomd(-600, 600));
			f[i].goal = systems[0].position;
		}
		Threat threat, alone;
		bool was = false, wasAlone = false;
		for(uint s = 0; s < 60; ++s) {
			gameTime += 1;
			array<FlightForecast@> flights;
			for(uint i = 0; i < f.length; ++i) {
				f[i].fly(1);
				t[i].see(rules, f[i].position, f[i].velocity, f[i].acceleration, 1);
				FlightForecast flight;
				@flight.track = t[i];
				forecast(rules, t[i], systems, flight.shares, flight.arrivals);
				flights.insertLast(flight);
			}
			for(uint i = 0; i < f.length; ++i) {
				if(flights[i].arrivals[0] == INFINITY)
					continue;
				threat.add(rules, t[i], groupShare(rules, flights, i, 0, systems[0]), flights[i].arrivals[0]);
				alone.add(rules, t[i], flights[i].shares[0], flights[i].arrivals[0]);
			}
			if(threat.decide(rules, 5) && !was) {
				was = true;
				prepared += 1;
				if(threat.strength < 3.99)
					partly += 1;
			}
			if(alone.decide(rules, 5) && !wasAlone) {
				wasAlone = true;
				if(alone.strength < 3.99)
					partlyAlone += 1;
			}
		}
	}
	print("four fleets together: prepares in " + prepared + " of 200, for a part of them in " + partly + ", without groups in " + partlyAlone + "\n");
	check(prepared > 100, "prepares for a group");
	check(partly == 0 && partlyAlone > 0, "never for a part of the group");
}

void feints() {
	array<FlightTarget@> systems = {spot(12000, 0), spot(0, 0)};
	for(int diff = 0; diff < 4; ++diff) {
		rules.setDifficulty(diff);
		string l = "feints for 10 minutes, difficulty " + diff + ":";
		for(double turn = 10; turn <= 85; turn += 15) {
			Flight f;
			Threat threat;
			FleetTrack t;
			array<double> shares, arrivals;
			uint orders = 0;
			double start = gameTime, busy = 0, nextTurn = gameTime + turn;
			bool out_ = true;
			f.goal = systems[0].position;
			while(gameTime < start + 600) {
				f.arrived = false;
				f.fly(1);
				gameTime += 1;
				if((out_ && gameTime >= nextTurn) || (!out_ && f.arrived)) {
					out_ = !out_;
					f.goal = systems[out_ ? 0 : 1].position;
					nextTurn = gameTime + turn;
				}
				t.see(rules, f.position, f.velocity, f.acceleration, 1);
				forecast(rules, t, systems, shares, arrivals);
				bool before = threat.active;
				threat.add(rules, t, shares[0], arrivals[0]);
				if(threat.decide(rules, 5))
					busy += 1;
				if(threat.active && !before)
					orders += 1;
			}
			l += "  " + int(turn) + "s " + orders + "x " + int(busy / 6) + "%";
			check(orders <= 4, "our fleets do not run back and forth: " + orders);
		}
		print(l + "\n");
	}
	rules.setDifficulty(2);
}

//The flights of the game: time, position, velocity, acceleration, FTL and goal in every row
void real(bool verbose) {
	loadFlights();
	uint early = 0, wrong = 0, count = 0;
	for(uint m = 0; m < mapFlights.length; ++m) {
		array<FlightTarget@> systems;
		for(uint i = 0; i < mapSystems[m].length; i += 4) {
			FlightTarget t;
			t.position = vec3d(mapSystems[m][i], mapSystems[m][i+1], mapSystems[m][i+2]);
			t.radius = mapSystems[m][i+3];
			systems.insertLast(t);
		}
		auto@ d = mapFlights[m];
		for(uint id = 0; id < 9; ++id) {
			FleetTrack t;
			array<double> shares, arrivals, sharesThen, arrivalGuess;
			array<double> times;
			double known = -1, end = 0, leave = -1, falseTime = 0;
			uint falseTargets = 0;
			array<bool> alarmed(systems.length, false);
			for(uint r = 0; r + 15 <= d.length; r += 15) {
				if(uint(d[r]) != id)
					continue;
				gameTime = d[r+1];
				t.see(rules, vec3d(d[r+2], d[r+3], d[r+4]), vec3d(d[r+5], d[r+6], d[r+7]), vec3d(d[r+8], d[r+9], d[r+10]), 1);
				vec3d goal(d[r+12], d[r+13], d[r+14]);
				end = gameTime;
				if(!t.moving)
					continue;
				if(leave < 0)
					leave = gameTime;
				forecast(rules, t, systems, shares, arrivals);
				bool anyWrong = false;
				for(uint i = 0; i < systems.length; ++i) {
					bool right = goal.distanceTo(systems[i].position) < systems[i].radius;
					if(right) {
						sharesThen.insertLast(shares[i]);
						times.insertLast(gameTime);
						arrivalGuess.insertLast(arrivals[i]);
						if(known < 0 && shares[i] >= rules.threatShare)
							known = gameTime;
					}
					else if(shares[i] >= rules.threatShare) {
						anyWrong = true;
						if(!alarmed[i]) {
							alarmed[i] = true;
							falseTargets += 1;
						}
					}
				}
				if(anyWrong)
					falseTime += 2;
			}
			double worst = 0;
			for(uint i = 0; i < times.length; ++i) {
				if(times[i] >= known && known > 0 && arrivalGuess[i] != INFINITY)
					worst = max(worst, abs(arrivalGuess[i] - end));
			}
			count += 1;
			if(known > 0 && end - known > (end - leave) * 0.5)
				early += 1;
			if(falseTargets > 0)
				wrong += 1;
			if(verbose)
				print("real " + m + "/" + id + ": flight " + int(end - leave) + " s, target known " + (known > 0 ? "" + int(end - known) : "never") + " s before the end, arrival wrong by at most "
					+ int(worst) + " s, wrong targets " + falseTargets + " for " + int(falseTime) + " s\n");
		}
	}
	print("real flights: " + early + " of " + count + " known before the middle, " + wrong + " with a wrong target\n");
}

void tune() {
	for(double elsewhere = 0; elsewhere < 0.7; elsewhere += 0.15) {
		for(double spread = 0.02; spread < 0.12; spread += 0.03) {
			rules.trackElsewhere = elsewhere;
			rules.trackSpread = spread;
			print("elsewhere " + elsewhere + " spread " + spread + "  ");
			real(false);
		}
	}
}
