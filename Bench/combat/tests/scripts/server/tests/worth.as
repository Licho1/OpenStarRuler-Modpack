// What static defences are worth against fleets, for the same money. First a table with price and strength of every defence,
// then a fight of every one against human fleets, each in its own system. Prints [SC] lines.
import object_creation;
import resources;
import ship_groups;
import systems;
import orbitals;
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
