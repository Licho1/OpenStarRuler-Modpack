// Records what AI empires do with their money, FTL, research, influence, energy and ships after the expansion ends.
// Prints [LATE] lines once per game minute, late.py reads them.
import artifacts;
import systems;
import resources;
import buildings;
import orbitals;
import research;
import ftl;
from empire import ai_full_speed;
from influence_global import getActiveInfluenceVotes_server;

const double END_TIME = 110.0 * 60.0;
const double SPEED = 10.0;
double nextSample = 0;
bool started = false;

string t(const string& what, Empire@ emp) { return "[LATE] t="+int(gameTime)+" "+what+" emp="+emp.index; }

void economy(Empire@ emp) {
	string l = t("ECO", emp);
	string wars = "";
	for(uint n = 0; n < getEmpireCount(); ++n) {
		Empire@ other = getEmpire(n);
		if(other.major && other !is emp && emp.isHostile(other))
			wars += ""+other.index;
	}
	l += " wars="+(wars.length == 0 ? "-" : wars)+" planets="+emp.planetCount+" points="+emp.points.value;
	l += " total="+emp.TotalBudget+" maint="+emp.MaintenanceBudget+" next="+emp.EstNextBudget+" rem="+emp.RemainingBudget
		+" bonus="+emp.BonusBudget+" cycle="+int(emp.BudgetTimer);
	for(uint m = 0; m < MoT_COUNT; ++m)
		l += " $"+m+"="+emp.getMoneyFromType(m);
	l += " ftl="+int(emp.FTLStored)+" ftlcap="+int(emp.FTLCapacity)+" ftlinc="+int(emp.FTLIncome*60.0)+" ftluse="+int(emp.FTLUse*60.0);
	//Labor per minute that makes free support ships: of the empire, of single planets, and the reserve
	l += " defrate="+int(emp.globalDefenseRate*60.0)+" defcap="+int(emp.globalDefenseStorage)+" defstored="+int(emp.globalDefenseStored);
	l += " energy="+int(emp.EnergyStored)+" eninc="+int(emp.EnergyIncome*60.0)+" enuse="+int(emp.EnergyUse*60.0);
	l += " inf="+emp.Influence+" infinc="+int(emp.InfluenceIncome*60.0*10.0)+" infcap="+int(emp.InfluenceCap)
		+" cards="+emp.getInfluenceCardCount()+" votes="+getActiveInfluenceVotes_server().length;
	l += " rp="+int(emp.ResearchPoints)+" rate="+int(emp.ResearchRate*60.0);
	testLog(l);
}

void technology(Empire@ emp) {
	array<uint> bought(16, 0), all(16, 0);
	uint reach = 0, afford = 0;
	double cheapest = 0;
	DataList@ data = emp.getTechnologyNodes();
	TechnologyNode@ node = TechnologyNode();
	while(receive(data, node)) {
		uint cls = min(node.type.cls, 15);
		all[cls] += 1;
		if(node.bought)
			bought[cls] += 1;
		else if(node.available) {
			double cost = node.getPointCost(emp);
			if(cost > 0) {
				reach += 1;
				if(cost <= emp.ResearchPoints)
					afford += 1;
				if(cheapest == 0 || cost < cheapest)
					cheapest = cost;
			}
		}
	}
	string l = t("TECH", emp)+" reach="+reach+" afford="+afford+" cheapest="+int(cheapest);
	for(uint i = 0; i < 16; ++i) {
		if(all[i] != 0)
			l += " c"+i+"="+bought[i]+"/"+all[i];
	}
	testLog(l);
}

void planets(Empire@ emp) {
	array<uint> lv(6, 0);
	double labor = 0, pop = 0, stored = 0, store = 0, sups = 0, guarded = 0, loyal = 0, big = 0, bigLoyal = 0, bigSlots = 0, bigUsed = 0, most = 0, best = 0;
	uint unmet = 0, decaying = 0, idle = 0, factories = 0;
	array<int> cnts(getBuildingTypeCount(), 0);
	bool full = int(gameTime / 60.0 + 0.5) % 15 == 0;
	for(uint n = 0, ncnt = emp.planetCount; n < ncnt; ++n) {
		Planet@ pl = emp.planetList[n];
		if(pl is null)
			continue;
		lv[min(pl.level, 5)] += 1;
		if(pl.resourceLevel > pl.level) unmet += 1;
		if(pl.decayTime > 0) decaying += 1;
		double li = pl.laborIncome * 60.0;
		labor += li;
		best = max(best, li);
		store += pl.laborStorageCapacity;
		stored += pl.currentLaborStored;
		most = max(most, pl.currentLaborStored);
		pop += pl.population;
		sups += pl.supportCount;
		guarded += pl.supportCount > 0 ? 1 : 0;
		loyal += pl.currentLoyalty;
		if(pl.level >= 2) {
			big += 1;
			bigLoyal += pl.currentLoyalty;
			bigSlots += pl.SupplyCapacity;
			bigUsed += pl.SupplyUsed;
		}
		if(li >= 3.0) {
			factories += 1;
			if(pl.constructionCount == 0)
				idle += 1;
		}
		if(full) {
			for(uint b = 0, bcnt = getBuildingTypeCount(); b < bcnt; ++b)
				cnts[b] += pl.getBuildingCount(b);
		}
	}
	string l = t("PLN", emp);
	for(uint i = 0; i < 6; ++i)
		l += " l"+i+"="+lv[i];
	testLog(l+" unmet="+unmet+" decaying="+decaying+" labor="+int(labor)+" pop="+int(pop)+" yards="+factories+" idleyards="+idle
		+" best="+int(best)+" store="+int(store)+" stored="+int(stored)+" most="+int(most)
		+" sups="+int(sups)+" guarded="+int(guarded)+" loyal="+int(10.0 * loyal / max(double(emp.planetCount), 1.0))
		+" bigloyal="+int(10.0 * bigLoyal / max(big, 1.0))+" bigslots="+int(bigSlots / max(big, 1.0))+" bigused="+int(bigUsed / max(big, 1.0)));
	if(!full)
		return;
	l = t("BLD", emp);
	for(uint b = 0; b < cnts.length; ++b) {
		if(cnts[b] != 0 && !getBuildingType(b).civilian)
			l += " "+getBuildingType(b).ident+"="+cnts[b];
	}
	testLog(l);
}

//Outposts and armed stations, and at how many planets of level 2 or more (or the home planet) one of them is in the orbit
void defences(Empire@ emp) {
	const OrbitalModule@ outpost = getOrbitalModule("TradeOutpost");
	array<Object@> list;
	uint outposts = 0, platforms = 0;
	DataList@ objs = emp.getOrbitals();
	Object@ obj;
	while(receive(objs, obj)) {
		Orbital@ orb = cast<Orbital>(obj);
		if(orb !is null && orb.valid && orb.coreModule == outpost.id) {
			outposts += 1;
			list.insertLast(orb);
		}
	}
	for(uint n = 0, ncnt = emp.fleetCount; n < ncnt; ++n) {
		Ship@ ship = cast<Ship>(emp.fleets[n]);
		if(ship !is null && ship.valid && ship.isStation && ship.blueprint.design.total(SV_DPS) > 0) {
			platforms += 1;
			list.insertLast(ship);
		}
	}
	uint valuable = 0, guarded = 0;
	for(uint n = 0, ncnt = emp.planetCount; n < ncnt; ++n) {
		Planet@ pl = emp.planetList[n];
		if(pl is null || (pl.level < 2 && pl !is emp.Homeworld))
			continue;
		valuable += 1;
		for(uint i = 0, cnt = list.length; i < cnt; ++i) {
			if(list[i].position.distanceTo(pl.position) < pl.OrbitSize) {
				guarded += 1;
				break;
			}
		}
	}
	//Where they stand: level of the nearest own planet, and the distance in percent of the size of its orbit
	uint inOrbit = 0;
	string where = "";
	for(uint i = 0, cnt = list.length; i < cnt; ++i) {
		Planet@ best;
		for(uint n = 0, ncnt = emp.planetCount; n < ncnt; ++n) {
			Planet@ pl = emp.planetList[n];
			if(pl !is null && (best is null || pl.position.distanceTo(list[i].position) < best.position.distanceTo(list[i].position)))
				@best = pl;
		}
		if(best is null)
			continue;
		int part = int(100.0 * best.position.distanceTo(list[i].position) / best.OrbitSize);
		if(part < 100)
			inOrbit += 1;
		where += (list[i].isShip ? "p" : "o")+best.level+":"+part+",";
	}
	testLog(t("DEF", emp)+" outposts="+outposts+" platforms="+platforms+" valuable="+valuable+" guardedplanets="+guarded+" inorbit="+inOrbit+" where="+where);
}

void ships(Empire@ emp) {
	uint flags = 0, idle = 0, stations = 0;
	double size = 0, most = 0, str = 0, full = 0, sup = 0, sfill = 0;
	int maint = 0;
	string list = "";
	for(uint n = 0, ncnt = emp.fleetCount; n < ncnt; ++n) {
		Ship@ ship = cast<Ship>(emp.fleets[n]);
		if(ship is null || !ship.valid)
			continue;
		if(ship.isStation) {
			stations += 1;
			continue;
		}
		if(ship.getFleetMaxStrength() < 1000.0)
			continue;
		const Design@ dsg = ship.blueprint.design;
		flags += 1;
		size += dsg.size;
		most = max(most, double(dsg.size));
		str += sqrt(max(ship.getFleetStrength(), 0.0));
		full += sqrt(max(ship.getFleetMaxStrength(), 0.0));
		if(ship.MaxSupply > 0) sup += ship.Supply / ship.MaxSupply;
		if(ship.SupplyCapacity > 0) sfill += double(ship.SupplyUsed) / double(ship.SupplyCapacity);
		if(!ship.isFree) maint += dsg.total(HV_MaintainCost);
		if(!ship.hasOrders) idle += 1;
		list += int(dsg.size)+",";
		//What decides if the AI regards the fleet as ready for a battle
		if(int(gameTime / 60.0) % 3 == 0)
			testLog(t("FLT", emp)+" id="+ship.id+" size="+int(dsg.size)+" str="+int(sqrt(max(ship.getFleetStrength(), 0.0)))+" accel="+int(ship.maxAcceleration * 100.0)+" jump="+(canHyperdrive(ship) ? hyperdriveCost(ship, ship.position + vec3d(0, 0, 50000)) : -1)+" jumpspeed="+int(hyperdriveMaxSpeed(ship))+" supply="+int(ship.MaxSupply > 0 ? 100.0 * ship.Supply / ship.MaxSupply : 100.0)
				+" hp="+int(100.0 * ship.blueprint.currentHP / dsg.totalHP)+" slots="+ship.SupplyCapacity+" used="+ship.SupplyUsed+" ghost="+ship.SupplyGhost+" ordered="+ship.SupplyOrdered
				+" waiting="+(ship.hasOrderedSupports ? 1 : 0)+" moving="+(ship.isMoving ? 1 : 0)+" orders="+ship.orderCount+" fight="+(ship.inCombat ? 1 : 0)
				+" where="+(ship.region is null ? "space" : (ship.region.PlanetsMask & emp.mask != 0 ? "own" : (ship.region.PlanetsMask & emp.hostileMask != 0 ? "enemy" : "other"))));
	}
	testLog(t("MIL", emp)+" fleets="+flags+" idle="+idle+" str="+int(str)+" max="+int(full)+" size="+int(size)+" biggest="+int(most)
		+" supply="+int(100.0 * sup / max(double(flags), 1.0))+" supports="+int(100.0 * sfill / max(double(flags), 1.0))
		+" built="+emp.TotalFlagshipsBuilt.value+" fmaint="+maint+" stations="+stations+" orbitals="+emp.orbitalCount+" sizes="+list);
}

void galaxy() {
	uint free = 0, systems = 0, freePlanets = 0;
	array<uint> artifacts(getEmpireCount(), 0);
	uint freeArtifacts = 0;
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		Region@ reg = getSystem(i).object;
		systems += 1;
		if(reg.PlanetsMask == 0)
			free += 1;
		for(uint n = 0, ncnt = reg.planetCount; n < ncnt; ++n) {
			Planet@ pl = reg.planets[n];
			if(pl !is null && (pl.owner is null || !pl.owner.major))
				freePlanets += 1;
		}
		uint here = 0;
		DataList@ data = reg.getArtifacts();
		Object@ obj;
		while(receive(data, obj)) {
			here += 1;
			Artifact@ art = cast<Artifact>(obj);
			if(art is null || int(gameTime / 60.0 + 0.5) % 15 != 0)
				continue;
			string owners = "";
			for(uint e = 0; e < artifacts.length; ++e) {
				if(getEmpire(e).major && reg.PlanetsMask & getEmpire(e).mask != 0)
					owners += getEmpire(e).index+",";
			}
			testLog("[LATE] t="+int(gameTime)+" ART "+getArtifactType(art.ArtifactType).ident+" at="+(owners.length == 0 ? "free" : owners));
		}
		if(here == 0)
			continue;
		bool owned = false;
		for(uint e = 0; e < artifacts.length; ++e) {
			if(getEmpire(e).major && reg.PlanetsMask & getEmpire(e).mask != 0) {
				artifacts[e] += here;
				owned = true;
			}
		}
		if(!owned)
			freeArtifacts += here;
	}
	string l = "[LATE] t="+int(gameTime)+" MAP freesys="+free+" systems="+systems+" freeplanets="+freePlanets+" freeart="+freeArtifacts+" art=";
	for(uint e = 0; e < artifacts.length; ++e) {
		if(getEmpire(e).major)
			l += getEmpire(e).index+":"+artifacts[e]+",";
	}
	testLog(l);
}

bool test_late_game(double elapsed) {
	if(!started) {
		started = true;
		ai_full_speed.value = 1.0;
		playerEmpire.initBasicAI();
		gameSpeed = SPEED;
	}
	if(gameTime < nextSample)
		return false;
	nextSample = gameTime + 60.0;
	galaxy();
	for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
		Empire@ emp = getEmpire(i);
		if(!emp.major)
			continue;
		economy(emp);
		technology(emp);
		planets(emp);
		ships(emp);
		defences(emp);
	}
	return gameTime >= END_TIME;
}
