// Records how AI empires fight each other. Prints [CB] lines, analyze.py reads them.
// Strength values are sqrt(getFleetStrength()): this unit can be added up over fleets.
import systems;
from empire import ai_full_speed, Creeps;

const double END_TIME = 45.0 * 60.0;
const double SPEED = 10.0;

class Track {
	Ship@ ship;
	Empire@ emp;
	int id;
	Region@ region;
	double str = 0, maxStr = 0, supply = 1, hp = 1;
	vec3d pos;
	bool seen = false;
};

class Power {
	double own = 0, fleets = 0, planets = 0, orbitals = 0, creeps = 0;
	uint ownFleets = 0, enemyFleets = 0;
	string opImplConv() const {
		return "own="+int(own)+" ownN="+ownFleets+" ef="+int(fleets)+" efN="+enemyFleets
			+" ep="+int(planets)+" eo="+int(orbitals)+" cr="+int(creeps);
	}
};

array<Track@> tracks;
array<uint> contested;
double nextSample = 0, nextMinute = 0;
bool started = false;

string t() { return "[CB] t="+int(gameTime); }

bool isCombat(Ship@ ship) {
	if(ship is null || !ship.valid || ship.isStation || !ship.hasLeaderAI)
		return false;
	if(ship.blueprint.design.hasSubsystem(subsystem::TractorBeam))
		return false;
	return ship.getFleetMaxStrength() >= 1000.0;
}

// Strength in a system from the view of an empire
Power@ measure(Region@ reg, Empire@ emp) {
	Power p;
	if(reg is null)
		return p;
	array<Object@>@ objs = findInBox(reg.position - vec3d(reg.radius), reg.position + vec3d(reg.radius), ~0);
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		Object@ obj = objs[i];
		if(!obj.valid || obj.owner is null || obj.region !is reg)
			continue;
		if(!obj.isPlanet && !obj.isOrbital && !(obj.isShip && obj.hasLeaderAI))
			continue;
		double s = sqrt(max(obj.getFleetStrength(), 0.0));
		if(obj.owner is emp) {
			if(obj.isShip && !cast<Ship>(obj).isStation && isCombat(cast<Ship>(obj))) {
				p.own += s;
				p.ownFleets += 1;
			}
		}
		else if(obj.owner is Creeps)
			p.creeps += s;
		else if(!obj.owner.major || !emp.isHostile(obj.owner))
			continue;
		else if(obj.isPlanet)
			p.planets += s;
		else if(obj.isOrbital || cast<Ship>(obj).isStation)
			p.orbitals += s;
		else {
			p.fleets += s;
			p.enemyFleets += 1;
		}
	}
	return p;
}

string name(Region@ reg) { return reg is null ? "-" : ""+reg.SystemId; }

string describe(Track@ tr) {
	return " emp="+tr.emp.index+" ship="+tr.id+" str="+int(tr.str)+" max="+int(tr.maxStr)
		+" sup="+int(tr.supply*100)+" hp="+int(tr.hp*100);
}

// Hostile planets, own planets or neither
string side(Region@ reg, Empire@ emp) {
	if(reg is null)
		return "space";
	uint hostile = 0;
	for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
		Empire@ other = getEmpire(i);
		if(other.major && other !is emp && emp.isHostile(other))
			hostile |= other.mask;
	}
	bool own = reg.PlanetsMask & emp.mask != 0;
	bool foe = reg.PlanetsMask & hostile != 0;
	return own ? (foe ? "shared" : "own") : (foe ? "enemy" : "neutral");
}

void event(const string& what, Track@ tr, Region@ reg) {
	Power@ p = measure(reg, tr.emp);
	testLog(t()+" "+what+describe(tr)+" sys="+name(reg)+" side="+side(reg, tr.emp)+" "+string(p));
}

void sample() {
	for(uint i = 0, cnt = tracks.length; i < cnt; ++i)
		tracks[i].seen = false;
	for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
		Empire@ emp = getEmpire(i);
		if(!emp.major)
			continue;
		for(uint n = 0, ncnt = emp.fleetCount; n < ncnt; ++n) {
			Ship@ ship = cast<Ship>(emp.fleets[n]);
			Track@ tr;
			for(uint k = 0, kcnt = tracks.length; k < kcnt; ++k) {
				if(tracks[k].ship is ship) {
					@tr = tracks[k];
					break;
				}
			}
			if(tr is null) {
				if(!isCombat(ship))
					continue;
				@tr = Track();
				@tr.ship = ship;
				@tr.emp = emp;
				tr.id = ship.id;
				@tr.region = ship.region;
				tracks.insertLast(tr);
				testLog(t()+" NEW emp="+emp.index+" ship="+tr.id+" size="+int(ship.blueprint.design.size)
					+" max="+int(sqrt(ship.getFleetMaxStrength()))+" sys="+name(ship.region));
			}
			if(!ship.valid)
				continue;
			tr.seen = true;
			tr.str = sqrt(max(ship.getFleetStrength(), 0.0));
			tr.maxStr = sqrt(max(ship.getFleetMaxStrength(), 0.0));
			tr.supply = ship.MaxSupply > 0 ? ship.Supply / ship.MaxSupply : 1.0;
			tr.hp = ship.blueprint.currentHP / ship.blueprint.design.totalHP;
			tr.pos = ship.position;
			Region@ reg = ship.region;
			if(reg !is tr.region) {
				if(tr.region !is null)
					event("LEAVE", tr, tr.region);
				@tr.region = reg;
				if(reg !is null)
					event("ENTER", tr, reg);
			}
		}
	}
	for(int i = int(tracks.length) - 1; i >= 0; --i) {
		if(!tracks[i].seen) {
			event("LOST", tracks[i], tracks[i].region);
			tracks.removeAt(i);
		}
	}

	if(contested.length != systemCount)
		contested.length = systemCount;
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		Region@ reg = getSystem(i).object;
		uint now = reg.ContestedMask & reg.PlanetsMask;
		uint diff = now ^ contested[i];
		if(diff == 0)
			continue;
		contested[i] = now;
		for(uint n = 0, ncnt = getEmpireCount(); n < ncnt; ++n) {
			Empire@ emp = getEmpire(n);
			if(!emp.major || diff & emp.mask == 0)
				continue;
			testLog(t()+" "+(now & emp.mask != 0 ? "SIEGE" : "CLEAR")+" emp="+emp.index+" sys="+i+" "+string(measure(reg, emp)));
		}
	}
}

array<int> planetIds;
array<int> planetOwners;
void planets() {
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		Region@ reg = getSystem(i).object;
		for(uint n = 0, ncnt = reg.planetCount; n < ncnt; ++n) {
			Planet@ pl = reg.planets[n];
			if(pl is null)
				continue;
			int owner = pl.owner !is null && pl.owner.major ? int(pl.owner.index) : -1;
			int at = planetIds.find(pl.id);
			if(at < 0) {
				planetIds.insertLast(pl.id);
				planetOwners.insertLast(owner);
				continue;
			}
			if(planetOwners[at] == owner)
				continue;
			if(planetOwners[at] >= 0)
				testLog(t()+" PLANET sys="+i+" planet="+pl.id+" from="+planetOwners[at]+" to="+owner);
			planetOwners[at] = owner;
		}
	}
}

void minute() {
	planets();
	for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
		Empire@ emp = getEmpire(i);
		if(!emp.major)
			continue;
		string wars = "";
		for(uint n = 0; n < cnt; ++n) {
			Empire@ other = getEmpire(n);
			if(other.major && other !is emp && emp.isHostile(other))
				wars += ""+other.index;
		}
		string where = "";
		double total = 0, most = 0;
		uint num = 0, idle = 0;
		for(uint k = 0, kcnt = tracks.length; k < kcnt; ++k) {
			Track@ tr = tracks[k];
			if(tr.emp !is emp)
				continue;
			num += 1;
			total += tr.str;
			most += tr.maxStr;
			if(tr.ship.valid && !tr.ship.hasOrders)
				idle += 1;
			where += name(tr.region)+":"+int(tr.str)+",";
		}
		testLog(t()+" MIN emp="+emp.index+" wars="+(wars.length == 0 ? "-" : wars)+" planets="+emp.planetCount
			+" fleets="+num+" idle="+idle+" str="+int(total)+" max="+int(most)+" where="+where);
	}
}

bool test_ai_combat(double elapsed) {
	if(!started) {
		started = true;
		ai_full_speed.value = 1.0;
		playerEmpire.initBasicAI();
		gameSpeed = SPEED;
	}
	if(gameTime >= nextSample) {
		nextSample = gameTime + 1.0;
		sample();
	}
	if(gameTime >= nextMinute) {
		nextMinute = gameTime + 60.0;
		minute();
	}
	return gameTime >= END_TIME;
}
