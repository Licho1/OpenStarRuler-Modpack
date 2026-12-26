// Enemy memory
// ------------
// Remembers how strong the enemy was in a system when we last saw it. Fleets that leave a system for a moment come
// back, so an empty system is not weak yet. What we remember gets smaller with time.
//

import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.searches;

final class SeenEnemy {
	Region@ region;
	double strength = 0;
	double time = 0;
};

final class EnemyMemory {
	array<SeenEnemy@> seen;

	void save(SaveFile& file) {
		uint cnt = seen.length;
		file << cnt;
		for(uint i = 0; i < cnt; ++i) {
			file << seen[i].region;
			file << seen[i].strength;
			file << seen[i].time;
		}
	}

	void load(SaveFile& file) {
		uint cnt = 0;
		file >> cnt;
		for(uint i = 0; i < cnt; ++i) {
			SeenEnemy enemy;
			file >> enemy.region;
			file >> enemy.strength;
			file >> enemy.time;
			if(enemy.region !is null)
				seen.insertLast(enemy);
		}
	}

	int find(Region@ region) {
		for(uint i = 0, cnt = seen.length; i < cnt; ++i) {
			if(seen[i].region is region)
				return i;
		}
		return -1;
	}

	//Strength that we still expect in the system
	double expected(AI& ai, Region@ region) {
		int index = find(region);
		if(index < 0)
			return 0;
		double left = 1.0 - (gameTime - seen[index].time) / ai.behavior.enemyMemoryTime;
		if(left <= 0) {
			seen.removeAt(index);
			return 0;
		}
		return seen[index].strength * left * left;
	}

	//Call this when we see the system
	void see(AI& ai, Region@ region, double strength) {
		if(strength > 0 && strength >= expected(ai, region))
			replace(region, strength);
	}

	//Call this when we know that nothing else is left, for example after a battle
	void replace(Region@ region, double strength) {
		int index = find(region);
		if(strength <= 0) {
			if(index >= 0)
				seen.removeAt(index);
			return;
		}
		if(index < 0) {
			SeenEnemy enemy;
			@enemy.region = region;
			index = seen.length;
			seen.insertLast(enemy);
		}
		seen[index].strength = strength;
		seen[index].time = gameTime;
	}
};

//Strength of the enemies in the system that the empire can see. Hidden ships do not count.
double getVisibleStrength(Region@ region, uint enemyMask, Empire@ viewer) {
	auto@ objs = findAll(region, enemyMask);
	double str = 0.0;
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		Object@ obj = objs[i];
		if(!obj.valid || obj.region !is region || obj.owner is null || obj.owner.mask & enemyMask == 0 || !obj.isVisibleTo(viewer))
			continue;
		if(obj.isShip) {
			if(!obj.hasLeaderAI || obj.getFleetStrength() < 100.0)
				continue;
		}
		else if(!obj.isOrbital && !obj.isPlanet)
			continue;
		str += sqrt(obj.getFleetStrength());
	}
	return str * str;
}
