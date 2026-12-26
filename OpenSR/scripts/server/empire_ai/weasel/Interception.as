// Interception
// ------------
// Works out where an enemy fleet flies to, from what a player can see too: its position, speed and acceleration.
// Never use the true destination or the orders of an enemy. Works only with plain values, Bench/harness tests it.
//
// A fleet speeds up to the middle of its flight and then brakes. While it speeds up, every system on its line that it can still
// stop at is possible. When it brakes, the place where it stops is known.
//

import empire_ai.weasel.CombatRules;
import empire_ai.weasel.BattleJudge;

//A system that a fleet can fly to
final class FlightTarget {
	vec3d position;
	double radius = 0;
};

final class FleetTrack {
	vec3d position;
	//Direction at the start of the course
	vec3d course;
	double speed = 0;
	double accel = 0;
	double strength = 0;
	//When we saw it last
	double seen = -1;
	bool moving = false;
	bool braking = false;

	void save(SaveFile& file) {
		file << position;
		file << course;
		file << speed;
		file << accel;
		file << strength;
		file << seen;
		file << moving;
		file << braking;
	}

	void load(SaveFile& file) {
		file >> position;
		file >> course;
		file >> speed;
		file >> accel;
		file >> strength;
		file >> seen;
		file >> moving;
		file >> braking;
	}

	//Call this while we see the fleet
	void see(const CombatRules& rules, const vec3d& pos, const vec3d& velocity, const vec3d& acceleration, double str) {
		position = pos;
		strength = str;
		speed = velocity.length;
		bool moves = speed > rules.trackMinSpeed;
		vec3d dir;
		if(moves)
			dir = velocity / speed;
		if(seen < 0 || moves != moving || (moves && dir.dot(course) < rules.trackSameCourse)) {
			course = dir;
		}
		seen = gameTime;
		moving = moves;
		accel = acceleration.length;
		braking = moves && acceleration.dot(dir) < accel * -0.5;
	}

	//Distance that the fleet needs to stop
	double get_stopDistance() const {
		return accel > 0.0001 ? speed * speed / (accel * 2.0) : 0.0;
	}

	//Seconds of a flight over this distance that ends with a full stop
	double flightTime(double distance) const {
		if(accel <= 0.0001)
			return speed > 0 ? distance / speed : INFINITY;
		if(braking || distance <= stopDistance)
			return speed / accel;
		double top = sqrt((speed * speed + 2.0 * accel * distance) * 0.5);
		return (top * 2.0 - speed) / accel;
	}
};

//How likely the fleet flies to each of the systems (all together at most 1), and when it is there (gameTime).
//We have to pass all known systems, not only our own: a fleet that flies past us goes to another one.
void forecast(const CombatRules& rules, const FleetTrack& track, const array<FlightTarget@>& systems, array<double>& shares, array<double>& arrivals) {
	uint cnt = systems.length;
	shares.length = cnt;
	arrivals.length = cnt;
	double total = 0;
	vec3d stop = track.position + track.course * track.stopDistance;
	for(uint i = 0; i < cnt; ++i) {
		shares[i] = 0;
		arrivals[i] = INFINITY;
		auto@ sys = systems[i];
		vec3d line = sys.position - track.position;
		if(!track.moving) {
			if(line.length < sys.radius) {
				shares[i] = 1;
				arrivals[i] = track.seen;
				total += 1;
			}
			continue;
		}
		if(track.braking) {
			if(stop.distanceTo(sys.position) > sys.radius)
				continue;
			shares[i] = 1;
			total += 1;
			arrivals[i] = track.seen + track.flightTime(track.stopDistance);
			continue;
		}
		//It speeds up in this system, so it leaves. A fight in the system is not our business here
		if(line.length < sys.radius)
			continue;
		double along = line.dot(track.course);
		//It can still stop at the far edge
		if(along + sys.radius < max(track.stopDistance, 0.0) || along <= 0)
			continue;
		double miss = (line - track.course * along).length;
		double room = sys.radius + along * rules.trackSpread;
		if(miss > room)
			continue;
		//Near systems are more likely than systems far behind them
		double fit = (1.0 - 0.7 * miss / room) * rules.trackRange / (rules.trackRange + along);
		shares[i] = fit;
		total += fit;
		arrivals[i] = track.seen + track.flightTime(along);
	}
	if(track.moving && !track.braking)
		total += rules.trackElsewhere;
	if(total > 1.0 || (total > 0 && !track.braking && track.moving)) {
		for(uint i = 0; i < cnt; ++i)
			shares[i] /= total;
	}
}

//Where one fleet flies to. The arrays have one value for every system
final class FlightForecast {
	const FleetTrack@ track;
	array<double> shares, arrivals;

	bool fliesWith(const CombatRules& rules, const FlightForecast& other) const {
		return track.position.distanceTo(other.track.position) < rules.trackGroupRange && track.course.dot(other.track.course) >= rules.trackSameCourse;
	}
};

//How likely the fleet flies to this system. Fleets that fly together have the same answer, so that we never count only a part of the group.
double groupShare(const CombatRules& rules, const array<FlightForecast@>& flights, uint flight, uint system, const FlightTarget& target) {
	auto@ me = flights[flight];
	double sum = 0;
	uint count = 0;
	for(uint i = 0, cnt = flights.length; i < cnt; ++i) {
		auto@ other = flights[i];
		//The first ones can be there already
		if(i != flight && (!me.fliesWith(rules, other) || other.track.position.distanceTo(target.position) < target.radius))
			continue;
		sum += other.shares[system];
		count += 1;
	}
	return sum / double(count);
}

//The enemy is not here yet. For the judge the time starts when it arrives: fleets that are faster are already here then.
void waitForEnemy(array<FightOption@>& options, double comesIn) {
	for(uint i = 0, cnt = options.length; i < cnt; ++i) {
		options[i].arrival = max(options[i].arrival - comesIn, 0.0);
		options[i].entry = max(options[i].entry - comesIn, 0.0);
	}
}

//The enemy fleets that fly to one of our systems
final class Threat {
	Reaction coming;
	Reaction leaving;
	bool active = false;
	double pausedUntil = 0;
	//How often nobody came, and when that was the last time
	double falseAlarms = 0;
	double lastFalseAlarm = 0;
	//Strength of all fleets that probably come, and when the first one is here (gameTime)
	double strength = 0;
	double arrival = INFINITY;

	//Values that are collected for the next decision
	double nextStrength = 0;
	double nextArrival = INFINITY;
	double insideStrength = 0;

	void save(SaveFile& file) {
		coming.save(file);
		leaving.save(file);
		file << active;
		file << pausedUntil;
		file << falseAlarms;
		file << lastFalseAlarm;
		file << strength;
		file << arrival;
	}

	void load(SaveFile& file) {
		coming.load(file);
		leaving.load(file);
		file >> active;
		file >> pausedUntil;
		file >> falseAlarms;
		file >> lastFalseAlarm;
		file >> strength;
		file >> arrival;
	}

	//Call this for every enemy fleet, then decide()
	void add(const CombatRules& rules, const FleetTrack& track, double share, double arrives) {
		if(share < (active ? rules.threatKeepShare : rules.threatShare))
			return;
		if(gameTime > arrives + rules.threatLate && gameTime > track.seen + rules.threatLate)
			return;
		nextStrength += track.strength;
		nextArrival = min(nextArrival, arrives);
	}

	//Call this for every enemy fleet that is in the system now. It counts there, so it is not on the way any more.
	void entered(const FleetTrack& track) {
		insideStrength += track.strength;
	}

	//Call this when the enemy is here: the threat was real
	void arrived() {
		falseAlarms = 0;
	}

	void end() {
		coming.due = -1;
		leaving.due = -1;
		active = false;
		strength = 0;
		arrival = INFINITY;
	}

	//Returns whether we prepare for an attack on this system. ourStrength: all fleets of the empire
	bool decide(const CombatRules& rules, double ourStrength) {
		bool comes = nextStrength > ourStrength * rules.threatMinStrength;
		if(comes) {
			strength = nextStrength;
			arrival = nextArrival;
		}
		bool allInside = !comes && insideStrength > ourStrength * rules.threatMinStrength;
		nextStrength = 0;
		nextArrival = INFINITY;
		insideStrength = 0;
		if(active && allInside) {
			end();
			return false;
		}
		if(!active) {
			leaving.ready(rules, false);
			if(gameTime < pausedUntil) {
				coming.ready(rules, false);
				return false;
			}
			active = coming.ready(rules, comes);
			return active;
		}
		coming.ready(rules, false);
		//Our fleets go on until we had the time to notice that nobody comes
		if(leaving.ready(rules, !comes)) {
			end();
			if(gameTime > lastFalseAlarm + rules.threatForget)
				falseAlarms = 0;
			pausedUntil = gameTime + rules.threatPause * pow(2.0, falseAlarms);
			falseAlarms = min(falseAlarms + 1.0, double(rules.threatPauseSteps));
			lastFalseAlarm = gameTime;
		}
		return active;
	}
};
