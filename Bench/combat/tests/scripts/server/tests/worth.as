// What static defences are worth against fleets, for the same money. First a table with price and strength of every defence,
// then a fight of every one against human fleets, each in its own system. Prints [SC] lines.
import object_creation;
import resources;
import ship_groups;
import systems;
import orbitals;
import buildings;
import statuses;
import bool ready(double elapsed) from "tests.staged";
import Ship@ spawn(Empire@ emp, Region@ reg, double angle, double dist) from "tests.staged";
import Planet@ settle(Region@ reg, Empire@ emp) from "tests.staged";

class Site {
	string name;
	Region@ region;
	Planet@ planet;
	array<Object@> defence;
	array<Ship@> attackers;
	uint fleets = 2;
	double money = 0, upkeep = 0, labor = 0, start = 0, attack = 0, killed = -1;
	int loyalty = 0;
};
array<Site@> sites;
Empire@ us;
int step = 0;
double begin = 0, nextLog = 0, orderAt = 0;

string time() { return "[SC] t="+int(gameTime); }

double str(Object@ obj) {
	if(obj is null || !obj.valid || !obj.hasLeaderAI)
		return 0;
	return sqrt(max(obj.getFleetStrength(), 0.0));
}

void pay(Site@ site, const Design@ dsg, uint count = 1) {
	site.money += getBuildCost(dsg) * count;
	site.upkeep += getMaintenanceCost(dsg) * count;
	site.labor += getLaborCost(dsg) * count;
}

void addSupports(Site@ site, Object@ lead, double money, const string& type = "Heavy Gunship") {
	const Design@ sup = us.getDesign(type);
	double left = min(double(int(lead.SupplyCapacity) - int(lead.SupplyUsed)) / sup.size, money / getBuildCost(sup));
	for(uint i = 0; i < uint(max(left, 0.0)); ++i) {
		createShip(lead.position, sup, us, lead, free=true);
		pay(site, sup);
	}
}

vec3d beside(Planet@ pl) { return pl.position + vec3d(pl.OrbitSize * 0.6, 0, 0); }

Orbital@ outpost(Site@ site) {
	auto@ type = getOrbitalModule("TradeOutpost");
	Orbital@ orb = createOrbital(beside(site.planet), type, us);
	site.money += type.buildCost;
	site.upkeep += type.maintenance;
	site.labor += type.laborCost;
	site.defence.insertLast(orb);
	return orb;
}

Ship@ station(Site@ site) {
	const Design@ dsg = us.getDesign("Defense Platform");
	Ship@ ship = createShip(beside(site.planet), dsg, us, free=true);
	ship.autoFillSupports = false;
	pay(site, dsg);
	site.defence.insertLast(ship);
	return ship;
}

Site@ add(const string& name, uint fleets) {
	Site site;
	site.name = name;
	site.fleets = fleets;
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		Region@ reg = getSystem(i).object;
		if(reg.planetCount == 0 || reg.PlanetsMask != 0 || reg.position.distanceTo(us.Homeworld.position) < 20000.0)
			continue;
		bool used = false;
		for(uint n = 0; n < sites.length; ++n)
			used = used || sites[n].region is reg;
		if(used)
			continue;
		@site.region = reg;
		break;
	}
	if(site.region is null) {
		testFail("not enough systems");
		return site;
	}
	@site.planet = settle(site.region, us);
	sites.insertLast(site);
	return site;
}

bool test_worth(double elapsed) {
	if(step == 0) {
		if(!ready(elapsed))
			return false;
		for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
			if(getEmpire(i).major && getEmpire(i) !is playerEmpire)
				@us = getEmpire(i);
		}
		us.ContactMask |= playerEmpire.mask;
		playerEmpire.ContactMask |= us.mask;
		us.setHostile(playerEmpire, true);
		playerEmpire.setHostile(us, true);
		add("planet_alone", 1);
		add("outpost_empty", 1);
		add("outpost_full", 2);
		add("outpost_full", 3);
		add("outpost_full", 4);
		add("planet_supports", 1);
		add("platform", 1);
		add("platform", 2);
		add("platform", 3);
		add("fleet", 1);
		add("outpost_gunships", 2);
		step = 1;
		begin = gameTime + 2.0;
		return false;
	}
	if(gameTime < begin)
		return false;
	if(step == 1) {
		for(uint i = 0; i < sites.length; ++i) {
			auto@ site = sites[i];
			if(site.name.findFirst("outpost") >= 0)
				outpost(site);
			else if(site.name.findFirst("platform") >= 0)
				station(site);
			else if(site.name == "fleet") {
				Ship@ ship = spawn(us, site.region, 0.0, 0.3);
				pay(site, ship.blueprint.design);
				site.defence.insertLast(ship);
			}
			else
				site.defence.insertLast(site.planet);
		}
		step = 2;
		//The outpost gets its support capacity in its first ticks
		begin = gameTime + 3.0;
		return false;
	}
	if(step == 2) {
		for(uint i = 0; i < sites.length; ++i) {
			auto@ site = sites[i];
			if(site.name == "outpost_full")
				addSupports(site, site.defence[0], INFINITY);
			else if(site.name == "outpost_gunships")
				addSupports(site, site.defence[0], INFINITY, "Gunship");
			else if(site.name == "planet_supports")
				addSupports(site, site.planet, 430.0);
			else if(site.name == "fleet") {
				const Design@ sup = us.getDesign("Heavy Gunship");
				pay(site, sup, site.defence[0].supportCount);
			}
			site.loyalty = site.planet.getLoyaltyFacing(playerEmpire);
		}
		step = 21;
		//Outposts protect the loyalty of planets after 90 seconds
		begin = gameTime + 95.0;
		return false;
	}
	if(step == 21) {
		for(uint i = 0; i < sites.length; ++i) {
			auto@ site = sites[i];
			for(uint n = 0; n < site.fleets; ++n)
				site.attackers.insertLast(spawn(playerEmpire, site.region, 3.14 + n * 0.3, 1.0));
		}
		step = 3;
		//The strength of new fleets is known after some ticks
		begin = gameTime + 3.0;
		return false;
	}
	if(step == 3) {
		for(uint i = 0; i < sites.length; ++i) {
			auto@ site = sites[i];
			Object@ d = site.defence[0];
			for(uint n = 0; n < site.attackers.length; ++n)
				site.attack += str(site.attackers[n]);
			site.start = str(d);
			testLog(time()+" WORTH "+site.name+" money="+int(site.money)+" upkeep="+int(site.upkeep)+" labor="+int(site.labor)
				+" hp="+int(d.getFleetHP())+" dps="+int(d.getFleetDPS())+" str="+int(site.start)+" supports="+d.supportCount+" slots="+d.SupplyUsed+"/"+d.SupplyCapacity
				+" effect="+d.getFleetEffectiveness()+" loyalty="+site.planet.getLoyaltyFacing(playerEmpire)+" protected="+site.planet.isProtected(playerEmpire)
				+" attack="+int(site.attack));
		}
		for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
			const Design@ dsg = playerEmpire.designs[i];
			testLog(time()+" DESIGN "+dsg.name+" size="+int(dsg.size)+" money="+getBuildCost(dsg)+" upkeep="+getMaintenanceCost(dsg)+" labor="+getLaborCost(dsg)
				+" hp="+int(dsg.totalHP)+" dps="+int(dsg.total(SV_DPS))+" slots="+int(dsg.total(SV_SupportCapacity)));
		}
		begin = gameTime;
		step = 4;
		return false;
	}
	if(gameTime >= orderAt) {
		orderAt = gameTime + 5.0;
		for(uint i = 0; i < sites.length; ++i) {
			auto@ site = sites[i];
			for(uint n = 0; n < site.attackers.length; ++n) {
				Ship@ ship = site.attackers[n];
				if(!ship.valid || ship.hasOrders)
					continue;
				if(site.defence[0].valid && site.defence[0] !is site.planet)
					ship.addAttackOrder(site.defence[0]);
				else if(site.planet.owner is us)
					ship.addCaptureOrder(site.planet);
			}
		}
	}
	for(uint i = 0; i < sites.length; ++i) {
		auto@ site = sites[i];
		if(site.killed < 0 && (!site.defence[0].valid || (site.defence[0] is site.planet && site.planet.owner !is us)))
			site.killed = gameTime - begin;
	}
	if(gameTime >= nextLog) {
		nextLog = gameTime + 60.0;
		for(uint i = 0; i < sites.length; ++i) {
			auto@ site = sites[i];
			double left = 0;
			uint alive = 0;
			for(uint n = 0; n < site.attackers.length; ++n) {
				left += str(site.attackers[n]);
				alive += site.attackers[n].valid ? 1 : 0;
			}
			testLog(time()+" FIGHT "+site.name+" fleets="+site.fleets+" after="+int(gameTime - begin)+" defence="+int(str(site.defence[0]))+"/"+int(site.start)
				+" attack="+int(left)+"/"+int(site.attack)+" alive="+alive+"/"+site.fleets+" killed="+int(site.killed)
				+" loyalty="+(site.planet.owner is us ? ""+site.planet.getLoyaltyFacing(playerEmpire) : "taken"));
		}
	}
	return gameTime > begin + 305.0;
}

// Can we finish a defence when the enemy is already there? Two human fleets besiege every planet, then the planet itself builds,
// with as much labor as a warehouse gives (100 in 60 seconds).
class Work {
	Site@ site;
	double distance = 0;
	bool isStation = false;
	double early = 0; // seconds between the order and the moment when the fleets start in the system
	Orbital@ orb;
	Object@ done;
	double finished = -1, gone = -1, guarded = -1, taken = -1;
	bool started = false, ordered = false;
};
array<Work@> works;

void order(Work@ w) {
	Planet@ pl = w.site.planet;
	double near = INFINITY;
	for(uint n = 0; n < w.site.attackers.length; ++n)
		near = min(near, w.site.attackers[n].position.distanceTo(pl.position));
	//Away from the star, or along the orbit of the planet when that leaves the system
	vec3d dir = (pl.position - w.site.region.position).normalized();
	vec3d pos = pl.position + vec3d(-dir.z, 0, dir.x) * w.distance;
	if(pos.distanceTo(w.site.region.position) > w.site.region.radius * 0.95)
		pos = pl.position - dir * w.distance;
	pl.canBuildShips = true;
	pl.canBuildOrbitals = true;
	testLog(time()+" BUILD "+name(w)+" enemy at "+int(near)+" siege="+pl.isUnderSiege);
	if(w.isStation)
		pl.buildStation(us.getDesign("Defense Platform"), pos);
	else
		pl.buildOrbital(getOrbitalModule("TradeOutpost").id, pos);
}

string name(Work@ w) {
	return (w.isStation ? "platform" : "outpost")+" at "+int(w.distance)+" early="+int(w.early)+" fleets="+w.site.fleets;
}

void addWork(double distance, bool isStation, uint fleets = 2, double early = 0) {
	Work w;
	@w.site = add("build", fleets);
	w.distance = distance;
	w.isStation = isStation;
	w.early = early;
	works.insertLast(w);
}

Object@ findDefence(Work@ w) {
	Region@ reg = w.site.region;
	array<Object@>@ objs = findInBox(reg.position - vec3d(reg.radius), reg.position + vec3d(reg.radius), us.mask);
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		if(!objs[i].valid || objs[i].owner !is us || objs[i].region !is reg)
			continue;
		if(objs[i].isOrbital) {
			@w.orb = cast<Orbital>(objs[i]);
			if(!w.orb.isDisabled)
				return w.orb;
		}
		Ship@ ship = cast<Ship>(objs[i]);
		if(ship !is null && ship.isStation)
			return ship;
	}
	return null;
}

bool test_worth_build(double elapsed) {
	if(step == 0) {
		if(!ready(elapsed))
			return false;
		for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
			if(getEmpire(i).major && getEmpire(i) !is playerEmpire)
				@us = getEmpire(i);
		}
		us.setHostile(playerEmpire, true);
		playerEmpire.setHostile(us, true);
		//The last two times leave room for the 90 seconds that an outpost needs to protect the planet
		for(uint i = 0; i < 2; ++i) {
			addWork(60, i == 1);
			addWork(500, i == 1);
			addWork(1000, i == 1);
			addWork(60, i == 1, 1);
			addWork(60, i == 1, 2, 30);
			addWork(60, i == 1, 2, 100);
		}
		us.addBonusBudget(20000);
		step = 1;
		begin = gameTime + 3.0;
		orderAt = begin + 100.0;
		return false;
	}
	if(gameTime < begin)
		return false;
	if(step == 1) {
		for(uint i = 0; i < works.length; ++i) {
			auto@ w = works[i];
			if(w.early > 0 && !w.ordered && gameTime >= orderAt - w.early) {
				w.ordered = true;
				w.site.planet.modLaborIncome(100.0 / 60.0);
				order(w);
			}
		}
		if(gameTime < orderAt)
			return false;
		for(uint i = 0; i < works.length; ++i) {
			auto@ site = works[i].site;
			if(!works[i].ordered)
				site.planet.modLaborIncome(100.0 / 60.0);
			for(uint n = 0; n < site.fleets; ++n) {
				Ship@ ship = spawn(playerEmpire, site.region, n * 0.3, 0.5);
				ship.addCaptureOrder(site.planet);
				site.attackers.insertLast(ship);
			}
		}
		step = 2;
		begin = gameTime + 40.0;
		return false;
	}
	if(step == 2) {
		for(uint i = 0; i < works.length; ++i) {
			if(!works[i].ordered)
				order(works[i]);
		}
		step = 3;
		orderAt = gameTime;
		return false;
	}
	for(uint i = 0; i < works.length; ++i) {
		auto@ w = works[i];
		if(w.finished < 0) {
			@w.done = findDefence(w);
			w.started = w.started || w.orb !is null;
			if(w.done !is null)
				w.finished = gameTime - orderAt;
		}
		if(w.finished >= 0 && w.gone < 0 && !w.done.valid)
			w.gone = gameTime - orderAt;
		if(w.guarded < 0 && w.site.planet.isProtected(playerEmpire))
			w.guarded = gameTime - orderAt;
		if(w.taken < 0 && w.site.planet.owner !is us)
			w.taken = gameTime - orderAt;
	}
	if(gameTime >= nextLog) {
		nextLog = gameTime + 30.0;
		for(uint i = 0; i < works.length; ++i) {
			auto@ w = works[i];
			testLog(time()+" WORK "+name(w)+" after="+int(gameTime - orderAt)+" started="+w.started
				+" finished="+int(w.finished)+" destroyed="+int(w.gone)+" protected="+int(w.guarded)+" taken="+int(w.taken)
				+" str="+int(str(w.done))+" loyalty="+(w.site.planet.owner is us ? w.site.planet.getLoyaltyFacing(playerEmpire) : 0));
		}
	}
	return gameTime > orderAt + 185.0;
}

// How long does a planet hold out in a siege, and what helps it? Every planet is in its own system and has the loyalty of level 2.
// A plan is a list of words: loyal (loyalty of level 3), sup (support ships in all slots), slots (100 more slots than usual), stream=N (N labor per minute for free
// support ships, like a planet that the empire defends), deploy=T (a reserve of 15 labor, one barracks, sent T seconds after the
// fleets come), and grid, cannon, outpost, platform, support (the station of the artifact) =T: ordered T seconds after they come.
class Siege {
	Site@ site;
	array<string> words;
	array<double> times;
	array<bool> given;
	double sieged = -1, taken = -1, peak = 0;
	uint sups = 0;
	vec2i pos;
};
array<Siege@> sieges;

void addSiege(const string& plan, uint fleets) {
	Siege g;
	@g.site = add(plan, fleets);
	if(g.site.planet is null)
		return;
	array<string>@ parts = plan.split(" ");
	for(uint i = 0; i < parts.length; ++i) {
		int at = parts[i].findFirst("=");
		g.words.insertLast(at < 0 ? parts[i] : parts[i].substr(0, at));
		g.times.insertLast(at < 0 ? -INFINITY : toDouble(parts[i].substr(at + 1)));
		g.given.insertLast(false);
	}
	sieges.insertLast(g);
}

//Tries one place after the other. Returns true when the building is there.
bool ground(Siege@ g, const string& name) {
	Planet@ pl = g.site.planet;
	uint type = getBuildingType(name).id;
	for(uint n = 0; n < 40; ++n) {
		if(pl.getBuildingCount(type) > 0)
			return true;
		pl.buildBuilding(type, g.pos);
		g.pos.x += 1;
		if(g.pos.x > 24) {
			g.pos.x = 0;
			g.pos.y = (g.pos.y + 1) % 16;
		}
	}
	return pl.getBuildingCount(type) > 0;
}

bool give(Siege@ g, const string& word, double value, double time) {
	Planet@ pl = g.site.planet;
	if(word == "stream") {
		pl.modResource(TR_Defense, value / 2.0);
		return true;
	}
	if(word == "sup") {
		addSupports(g.site, pl, INFINITY);
		return true;
	}
	if(word == "slots") {
		pl.modSupplyCapacity(+100);
		return true;
	}
	if(word == "loyal") {
		pl.modBaseLoyalty(+4);
		return true;
	}
	if(time < value)
		return false;
	vec3d pos = beside(pl);
	if(word == "deploy")
		pl.spawnDefenseShips(15.0);
	else if(word == "grid")
		return ground(g, "DefenseGrid");
	else if(word == "cannon")
		return ground(g, "PlanetaryCannon");
	else if(word == "outpost")
		pl.buildOrbital(getOrbitalModule("TradeOutpost").id, pos);
	else if(word == "platform")
		pl.buildStation(us.getDesign("Defense Platform"), pos);
	else if(word == "support") {
		Orbital@ orb = createOrbital(pos + vec3d(0, 0, 60), getOrbitalModule("SupportStation"), us);
		orb.addStatus(getStatusID("ConstructOrbital"));
	}
	return true;
}

bool siegeTest(double elapsed, uint part) {
	if(step == 0) {
		if(!ready(elapsed))
			return false;
		for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
			if(getEmpire(i).major && getEmpire(i) !is playerEmpire)
				@us = getEmpire(i);
		}
		us.setHostile(playerEmpire, true);
		playerEmpire.setHostile(us, true);
		for(uint f = 1; f <= 2; ++f) {
			if(part == 0) {
				addSiege("nothing", f);
				addSiege("sup", f);
				addSiege("deploy=40", f);
				addSiege("deploy=40 stream=20", f);
				addSiege("sup stream=20", f);
				addSiege("sup slots stream=60", f);
				addSiege("grid=-100", f);
				addSiege("grid=-100 sup", f);
				addSiege("grid=-100 sup stream=20", f);
				addSiege("grid=0 deploy=70 stream=20", f);
			}
			else {
				addSiege("outpost=0", f);
				addSiege("loyal outpost=0", f);
				addSiege("outpost=0 sup", f);
				addSiege("outpost=0 sup stream=20", f);
				addSiege("outpost=0 deploy=60 stream=20", f);
				addSiege("platform=0", f);
				addSiege("platform=0 sup stream=20", f);
				addSiege("platform=0 support=0 sup", f);
				addSiege("cannon=-100 sup stream=20", f);
				addSiege("grid=-100 outpost=0 sup stream=20", f);
			}
		}
		for(uint i = 0; i < sieges.length; ++i) {
			sieges[i].site.planet.modBaseLoyalty(8 - sieges[i].site.planet.baseLoyalty);
			sieges[i].site.planet.canBuildShips = true;
			sieges[i].site.planet.canBuildOrbitals = true;
			sieges[i].site.planet.modLaborIncome(100.0 / 60.0);
		}
		us.addBonusBudget(60000);
		step = 1;
		orderAt = gameTime + 110.0;
		return false;
	}
	double passed = gameTime - orderAt;
	if(step == 1 && passed >= 0) {
		for(uint i = 0; i < sieges.length; ++i) {
			auto@ site = sieges[i].site;
			for(uint n = 0; n < site.fleets; ++n) {
				Ship@ ship = spawn(playerEmpire, site.region, n * 0.3, 0.5);
				ship.addCaptureOrder(site.planet);
				site.attackers.insertLast(ship);
			}
		}
		step = 2;
	}
	for(uint i = 0; i < sieges.length; ++i) {
		auto@ g = sieges[i];
		Planet@ pl = g.site.planet;
		if(g.taken < 0 && pl.owner !is us)
			g.taken = passed;
		if(g.taken >= 0)
			continue;
		for(uint n = 0; n < g.words.length; ++n) {
			if(!g.given[n])
				g.given[n] = give(g, g.words[n], g.times[n], passed);
		}
		if(g.sieged < 0 && pl.isUnderSiege)
			g.sieged = passed;
		g.sups = pl.supportCount;
		//Somebody who does not fight, but captures, has to come back
		for(uint n = 0; n < g.site.attackers.length; ++n) {
			if(g.site.attackers[n].valid && !g.site.attackers[n].hasOrders)
				g.site.attackers[n].addCaptureOrder(pl);
		}
	}
	if(step == 2 && passed >= nextLog) {
		nextLog = passed + 60.0;
		for(uint i = 0; i < sieges.length; ++i) {
			auto@ g = sieges[i];
			double left = 0;
			uint alive = 0;
			for(uint n = 0; n < g.site.attackers.length; ++n) {
				left += str(g.site.attackers[n]);
				alive += g.site.attackers[n].valid ? 1 : 0;
			}
			testLog(time()+" SIEGE after="+int(passed)+" fleets="+g.site.fleets+" ["+g.site.name+"] sieged="+int(g.sieged)+" taken="+int(g.taken)
				+" loyalty="+(g.site.planet.owner is us ? g.site.planet.getLoyaltyFacing(playerEmpire) : 0)+"/"+g.site.planet.baseLoyalty+" sups="+g.sups+" slots="+int(g.site.planet.SupplyCapacity)
				+" attack="+int(left)+" alive="+alive+" protected="+g.site.planet.isProtected(playerEmpire));
		}
	}
	return passed > 365.0;
}

bool test_worth_siege(double elapsed) { return siegeTest(elapsed, 0); }
bool test_worth_siege_orbitals(double elapsed) { return siegeTest(elapsed, 1); }
