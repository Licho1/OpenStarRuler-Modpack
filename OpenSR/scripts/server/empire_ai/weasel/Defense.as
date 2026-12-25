// Defense
// -------
// What we know and decided about each of our systems that is under attack. A battle ends when its fleets withdraw, but
// the attack on the system goes on, so this is kept here and not in the battle.
//

import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.Reactions;

final class SystemDefense {
	Region@ region;
	//The attack on the system, seen by us
	Reaction attack;
	double lastAttacked = 0;
	//We gave the system up and do not decide again before this time
	double nextDecision = 0;
	//Progress of the enemy with the planet that falls first
	double captured = 0;
	double capturedTime = 0;
	double captureStart = 0;

	void save(SaveFile& file) {
		file << region;
		attack.save(file);
		file << lastAttacked;
		file << nextDecision;
		file << captured;
		file << capturedTime;
		file << captureStart;
	}

	void load(SaveFile& file) {
		file >> region;
		attack.load(file);
		file >> lastAttacked;
		file >> nextDecision;
		file >> captured;
		file >> capturedTime;
		file >> captureStart;
	}

	//Watches how fast the enemy captures our planets
	void watchCapture(AI& ai) {
		if(gameTime < capturedTime + 2.0)
			return;
		double now = 0;
		for(uint i = 0, cnt = region.planetCount; i < cnt; ++i) {
			Planet@ pl = region.planets[i];
			if(pl !is null && pl.owner is ai.empire)
				now = max(now, double(pl.capturePct));
		}
		//Nobody captures, or our ships drove the enemy back
		if(now <= 0.0 || now < captured)
			captureStart = 0;
		else if(captureStart <= 0)
			captureStart = gameTime;
		captured = now;
		capturedTime = gameTime;
	}

	//Seconds until the first planet falls
	double get_timeLeft() const {
		if(captureStart <= 0 || captured <= 0 || capturedTime < captureStart + 4.0)
			return INFINITY;
		return (1.0 - captured) * (capturedTime - captureStart) / captured;
	}
};

final class SystemDefenses {
	array<SystemDefense@> list;

	void save(SaveFile& file) {
		uint cnt = list.length;
		file << cnt;
		for(uint i = 0; i < cnt; ++i)
			list[i].save(file);
	}

	void load(SaveFile& file) {
		uint cnt = 0;
		file >> cnt;
		for(uint i = 0; i < cnt; ++i) {
			SystemDefense def;
			def.load(file);
			if(def.region !is null)
				list.insertLast(def);
		}
	}

	SystemDefense@ get(Region@ region) {
		for(uint i = 0, cnt = list.length; i < cnt; ++i) {
			if(list[i].region is region)
				return list[i];
		}
		SystemDefense def;
		@def.region = region;
		def.lastAttacked = gameTime;
		list.insertLast(def);
		return def;
	}

	//Forgets attacks that are over
	void clean() {
		for(int i = int(list.length) - 1; i >= 0; --i) {
			if(gameTime > list[i].lastAttacked + 30.0)
				list.removeAt(i);
		}
	}
};
