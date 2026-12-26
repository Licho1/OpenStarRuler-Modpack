// Defence builder
// ---------------
// Builds defence stations at valuable systems of the AI: a few before an attack, and one when an enemy is on the way and it can still be
// finished in time. DefencePlan.as decides where and how large.
// It uses the ready-made station design of the game and scales it to some other sizes before a battle, like a player can do.
//

const string STATION_DESIGN = "Defense Platform";
const array<int> STATION_SIZES = {64, 96, 128, 192, 256, 384, 512, 768, 1024, 1536, 2048};

import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.Budget;
import empire_ai.weasel.Construction;
import empire_ai.weasel.Designs;
import empire_ai.weasel.Fleets;
import empire_ai.weasel.Intelligence;
import empire_ai.weasel.Relations;
import empire_ai.weasel.Systems;
import empire_ai.weasel.PlanetValue;
import empire_ai.weasel.DefencePlan;

final class StationOrder {
	Region@ region;
	BuildStation@ build;
	double strength = 0;
	double started = 0;
	double lastTry = INFINITY;
	bool battle = false;
	//We know that it is under construction
	bool seen = false;

	void save(Construction& construction, SaveFile& file) {
		file << region;
		construction.saveConstruction(file, build);
		file << strength << started << lastTry << battle << seen;
	}

	void load(Construction& construction, SaveFile& file) {
		file >> region;
		@build = cast<BuildStation>(construction.loadConstruction(file));
		file >> strength >> started >> lastTry >> battle >> seen;
	}
};

final class AttackedSystem {
	Region@ region;
	double time = 0;
	//Stations that we have started in the current battle
	uint stations = 0;
};

//A battle in which we defend a system
final class DefenceBattle {
	SystemAI@ system;
	double value = 0;
	double deadline = INFINITY;
	//Strength of the enemy and of our fleets that are here or on their way
	double attack = 0;
	double help = 0;
	//Seconds until they are here
	double enemyIn = 0;
	double helpIn = INFINITY;
};

final class DefenceBuilder {
	Budget@ budget;
	Construction@ construction;
	Fleets@ fleets;
	Intelligence@ intelligence;
	Relations@ relations;
	Systems@ systems;
	PlanetValue@ planetValue;
	bool log = false;

	array<StationOrder@> orders;
	array<AttackedSystem@> attacked;
	//The ready-made design in several sizes, and the design that they come from
	array<const Design@> sizes;
	const Design@ base;
	double nextPlan = 0;
	double nextDesign = 0;

	void create(AI& ai, PlanetValue@ value) {
		@budget = cast<Budget>(ai.budget);
		@construction = cast<Construction>(ai.construction);
		@fleets = cast<Fleets>(ai.fleets);
		@intelligence = cast<Intelligence>(ai.intelligence);
		@relations = cast<Relations>(ai.relations);
		@systems = cast<Systems>(ai.systems);
		@planetValue = value;
	}

	void save(SaveFile& file) {
		uint cnt = orders.length;
		file << cnt;
		for(uint i = 0; i < cnt; ++i)
			orders[i].save(construction, file);
		cnt = attacked.length;
		file << cnt;
		for(uint i = 0; i < cnt; ++i)
			file << attacked[i].region << attacked[i].time << attacked[i].stations;
		if(base !is null) {
			file.write1();
			file << base;
		}
		else {
			file.write0();
		}
		cnt = sizes.length;
		file << cnt;
		for(uint i = 0; i < cnt; ++i)
			file << sizes[i];
	}

	void load(SaveFile& file) {
		uint cnt = 0;
		file >> cnt;
		for(uint i = 0; i < cnt; ++i) {
			StationOrder order;
			order.load(construction, file);
			if(order.build !is null && order.region !is null)
				orders.insertLast(order);
		}
		file >> cnt;
		for(uint i = 0; i < cnt; ++i) {
			AttackedSystem sys;
			file >> sys.region >> sys.time >> sys.stations;
			if(sys.region !is null)
				attacked.insertLast(sys);
		}
		if(file.readBit())
			file >> base;
		file >> cnt;
		for(uint i = 0; i < cnt; ++i) {
			const Design@ dsg;
			file >> dsg;
			if(dsg !is null)
				sizes.insertLast(dsg);
		}
	}

	AttackedSystem@ getAttacked(Region@ region, bool create) {
		for(uint i = 0, cnt = attacked.length; i < cnt; ++i) {
			if(attacked[i].region is region)
				return attacked[i];
		}
		if(!create)
			return null;
		AttackedSystem sys;
		@sys.region = region;
		attacked.insertLast(sys);
		return sys;
	}

	double designStrength(const Design@ dsg) {
		return sqrt((dsg.totalHP + dsg.total(SV_ShieldCapacity)) * dsg.total(SV_DPS));
	}

	//Makes one more size of the station design when our fleets are strong enough for it. Not in a battle.
	void prepareDesigns(AI& ai) {
		if(gameTime < nextDesign)
			return;
		nextDesign = gameTime + 10.0;
		const Design@ ready = ai.empire.getDesign(STATION_DESIGN);
		if(ready !is null)
			@ready = ready.newest();
		if(ready is null || ready.obsolete || !ready.hasTag(ST_Station) || ready.total(SV_DPS) <= 0) {
			@base = null;
			sizes.length = 0;
			return;
		}
		if(base !is ready) {
			@base = ready;
			sizes.length = 0;
			sizes.insertLast(base);
			return;
		}
		auto@ rules = ai.behavior.combat;
		double largest = averageFleet() * rules.stationMaxFleets * double(base.size) / max(designStrength(base.mostUpdated()), 1.0);
		for(uint i = 0, cnt = STATION_SIZES.length; i < cnt; ++i) {
			int size = STATION_SIZES[i];
			if(size > max(int(largest), rules.stationAheadSize))
				return;
			uint at = 0;
			bool have = false;
			for(uint n = 0, ncnt = sizes.length; n < ncnt; ++n) {
				if(int(sizes[n].size) < size)
					at = n + 1;
				have = have || int(sizes[n].size) == size;
			}
			if(have)
				continue;
			const Design@ dsg = scaleDesign(base, size);
			if(dsg is null || dsg.hasFatalErrors())
				continue;
			string name = STATION_DESIGN+" "+size;
			uint number = 1;
			while(ai.empire.getDesign(name) !is null)
				name = STATION_DESIGN+" "+size+"-"+(++number);
			dsg.rename(name);
			ai.empire.addDesign(ai.empire.getDesignClass("AI", true), dsg);
			sizes.insertAt(at, dsg);
			if(log)
				ai.print("STATION design: size "+size+" strength "+int(designStrength(dsg))+" cost "+dsg.total(HV_BuildCost)+" labor "+dsg.total(HV_LaborCost)+" upkeep "+dsg.total(HV_MaintainCost));
			return;
		}
	}

	const Design@ designOf(int size) {
		for(uint i = 0, cnt = sizes.length; i < cnt; ++i) {
			if(int(sizes[i].size) == size)
				return sizes[i].mostUpdated();
		}
		return null;
	}

	bool get_isDue() {
		return gameTime >= nextPlan;
	}

	void tick(AI& ai, const array<DefenceBattle@>& battles) {
		nextPlan = gameTime + 3.0;
		if(battles.length == 0)
			prepareDesigns(ai);
		for(uint i = 0, cnt = battles.length; i < cnt; ++i) {
			auto@ sys = getAttacked(battles[i].system.obj, true);
			//A new battle
			if(gameTime > sys.time + 60.0)
				sys.stations = 0;
			sys.time = gameTime;
		}

		for(int i = int(orders.length) - 1; i >= 0; --i) {
			auto@ build = orders[i].build;
			if(build.started && !orders[i].seen) {
				orders[i].seen = true;
				orders[i].started = gameTime;
				if(log)
					ai.print("STATION started: "+build.toString()+" cost "+build.cost+" upkeep "+build.maintenance, orders[i].region);
			}
			if(build.completed) {
				if(log)
					ai.print("STATION finished after "+int(gameTime - orders[i].started)+" s", orders[i].region);
				orders.removeAt(i);
			}
			else if(!build.started && gameTime > orders[i].lastTry) {
				if(log)
					ai.print("STATION given up: "+build.toString(), orders[i].region);
				construction.allocations.remove(build);
				budget.remove(build.alloc);
				orders.removeAt(i);
			}
			//Destroyed before it was finished
			else if(build.started && gameTime > orders[i].started + ai.behavior.constructionMaxTime * 1.5) {
				orders.removeAt(i);
			}
		}
		//One at a time
		for(uint i = 0, cnt = orders.length; i < cnt; ++i) {
			if(!orders[i].build.started)
				return;
		}
		if(!planBattles(ai, battles) && orders.length == 0)
			planAhead(ai, battles);
	}

	//The factory that finishes a station in this system first, with its income and its stored labor
	Factory@ means(AI& ai, Region@ region, DefenceMeans& m, double& laborFactor) {
		Factory@ best;
		double bestTime = INFINITY;
		if(m.kinds.length == 0)
			return null;
		DefenceMeans check;
		for(uint i = 0, cnt = construction.factories.length; i < cnt; ++i) {
			auto@ f = construction.factories[i];
			if(f.busy || !f.valid || !f.obj.canBuildOrbitals || f.obj.region is null)
				continue;
			int hops = f.obj.region is region ? 0 : systems.tradeDistance(f.obj.region, region);
			if(hops < 0)
				continue;
			double factor = (1.0 + config::ORBITAL_LABOR_COST_STEP * double(hops)) * ai.empire.OrbitalLaborCostFactor;
			check.laborIncome = f.obj.laborIncome;
			check.laborStored = f.obj.currentLaborStored;
			check.laborStorage = f.obj.laborStorageCapacity;
			if(check.laborIncome <= 0)
				continue;
			double time = laborTime(ai.behavior.combat, check, m.kinds[0].labor * factor);
			if(time < bestTime) {
				bestTime = time;
				@best = f;
				m.laborIncome = check.laborIncome;
				m.laborStored = check.laborStored;
				m.laborStorage = check.laborStorage;
				laborFactor = factor;
			}
		}
		return best;
	}

	//What defends a system without the help of our fleets
	void present(AI& ai, Region@ region, DefenceSite& site) {
		for(uint i = 0, cnt = fleets.fleets.length; i < cnt; ++i) {
			auto@ fleet = fleets.fleets[i];
			if(fleet.fleetClass != FC_Defense || fleet.obj.region !is region || fleet.strength < 100.0)
				continue;
			site.stations += 1;
			site.defence += sqrt(fleet.strength);
		}
		for(uint i = 0, cnt = region.planetCount; i < cnt; ++i) {
			Planet@ pl = region.planets[i];
			if(pl !is null && pl.owner is ai.empire)
				site.defence += sqrt(max(pl.getFleetStrength(), 0.0));
		}
		for(uint i = 0, cnt = orders.length; i < cnt; ++i) {
			if(orders[i].region is region) {
				site.stations += 1;
				site.defence += orders[i].strength;
			}
		}
	}

	double upkeepNow() {
		double upkeep = 0;
		for(uint i = 0, cnt = fleets.fleets.length; i < cnt; ++i) {
			auto@ fleet = fleets.fleets[i];
			Ship@ ship = cast<Ship>(fleet.obj);
			if(fleet.fleetClass == FC_Defense && ship !is null && fleet.strength >= 100.0)
				upkeep += ship.blueprint.design.total(HV_MaintainCost);
		}
		for(uint i = 0, cnt = orders.length; i < cnt; ++i)
			upkeep += orders[i].build.maintenance;
		return upkeep;
	}

	double averageFleet() {
		double total = 0;
		uint count = 0;
		for(uint i = 0, cnt = fleets.fleets.length; i < cnt; ++i) {
			if(fleets.fleets[i].fleetClass != FC_Combat)
				continue;
			total += sqrt(max(fleets.fleets[i].obj.getFleetMaxStrength(), 0.0));
			count += 1;
		}
		return count != 0 ? total / double(count) : 0.0;
	}

	void money(AI& ai, DefenceMeans& m) {
		auto@ rules = ai.behavior.combat;
		for(uint i = 0, cnt = sizes.length; i < cnt; ++i) {
			const Design@ dsg = sizes[i].mostUpdated();
			StationKind kind;
			kind.size = int(dsg.size);
			kind.strength = designStrength(dsg);
			kind.cost = dsg.total(HV_BuildCost) * ai.empire.OrbitalBuildCostFactor;
			kind.labor = dsg.total(HV_LaborCost);
			kind.upkeep = dsg.total(HV_MaintainCost);
			m.kinds.insertLast(kind);
		}
		m.money = budget.spendable(BT_Military);
		double upkeep = upkeepNow();
		m.upkeep = min(double(budget.maintainable(BT_Military)), (double(budget.InitialUpcoming) + upkeep) * rules.stationIncomePart - upkeep);
		m.fleetStrength = averageFleet();
	}

	bool planBattles(AI& ai, const array<DefenceBattle@>& battles) {
		auto@ rules = ai.behavior.combat;
		if(rules.stationsPerBattle == 0)
			return false;
		DefenceMeans m;
		money(ai, m);
		for(uint i = 0, cnt = battles.length; i < cnt; ++i) {
			auto@ battle = battles[i];
			if(getAttacked(battle.system.obj, true).stations >= rules.stationsPerBattle)
				continue;
			array<DefenceSite@> sites;
			DefenceSite site;
			site.danger = 1;
			site.value = battle.value;
			site.deadline = battle.deadline;
			site.enemyIn = battle.enemyIn;
			site.helpIn = battle.helpIn;
			site.attack = battle.attack;
			site.help = battle.help;
			if(battle.deadline != INFINITY)
				site.fall = max(battle.deadline - battle.enemyIn, 0.0);
			present(ai, battle.system.obj, site);
			auto@ factory = means(ai, battle.system.obj, m, site.laborFactor);
			if(site.attack <= 0 || factory is null)
				continue;
			sites.insertLast(site);
			auto@ choice = planStation(rules, sites, m);
			if(log)
				ai.print("STATION for a battle: size "+(choice.kind is null ? 0 : choice.kind.size)+" score "+int(choice.score)+" time "+int(choice.buildTime)+" of "+int(min(site.deadline, 9999.0))
					+" value "+int(site.value)+" theirs "+int(site.attack)+" in "+int(site.enemyIn)+" help "+int(site.help)+" in "+int(min(site.helpIn, 9999.0))+" money "+int(m.money)+" upkeep "+int(m.upkeep)
					+" labor "+m.laborIncome+" stored "+int(m.laborStored)+" factor "+site.laborFactor, battle.system.obj);
			if(choice.site < 0)
				continue;
			getAttacked(battle.system.obj, true).stations += 1;
			build(ai, battle.system, factory, choice, site.deadline, true);
			return true;
		}
		return false;
	}

	void planAhead(AI& ai, const array<DefenceBattle@>& battles) {
		auto@ rules = ai.behavior.combat;
		//The military has the first choice
		if(!budget.checkedMilitarySpending || budget.Progress < 0.33)
			return;
		DefenceMeans m;
		money(ai, m);
		double ours = 0;
		for(uint i = 0, cnt = fleets.fleets.length; i < cnt; ++i) {
			if(fleets.fleets[i].fleetClass == FC_Combat)
				ours += sqrt(max(fleets.fleets[i].strength, 0.0));
		}
		array<DefenceSite@> sites;
		array<SystemAI@> places;
		array<Factory@> yards;
		for(uint i = 0, cnt = systems.owned.length; i < cnt; ++i) {
			auto@ sys = systems.owned[i];
			DefenceSite site;
			danger(ai, sys, site);
			if(site.danger <= 0)
				continue;
			bool fighting = false;
			for(uint n = 0, ncnt = battles.length; n < ncnt; ++n)
				fighting = fighting || battles[n].system is sys;
			if(fighting)
				continue;
			bool isHome = false;
			site.value = planetValue.systemValue(ai, sys, isHome);
			site.help = ours * 0.5;
			site.helpIn = rules.stationHelpTime;
			present(ai, sys.obj, site);
			//The plan uses the labor of the last factory for all systems. That is good enough, because there is no hurry.
			auto@ factory = means(ai, sys.obj, m, site.laborFactor);
			if(factory is null)
				continue;
			Planet@ place = bestPlanet(ai, sys);
			if(place !is null && site.value > 0)
				site.cover = clamp(planetValue.value(ai, place) / site.value, 0.0, 1.0);
			yards.insertLast(factory);
			sites.insertLast(site);
			places.insertLast(sys);
		}
		auto@ choice = planStationAhead(rules, sites, m);
		if(choice.site < 0)
			return;
		if(log)
			ai.print("STATION ahead"+(sites[choice.site].exposed ? " (exposed)" : "")+": size "+choice.kind.size+" score "+int(choice.score)+" value "+int(sites[choice.site].value)+" danger "
				+int(sites[choice.site].danger * 100)+" % theirs "+int(sites[choice.site].attack)+" money "+int(m.money)+" upkeep "+int(m.upkeep), places[choice.site].obj);
		build(ai, places[choice.site], yards[choice.site], choice, ai.behavior.constructionMaxTime, false);
	}

	//How likely and how strong an attack is. Uses only who we have seen in the systems around.
	void danger(AI& ai, SystemAI@ sys, DefenceSite& site) {
		auto@ rules = ai.behavior.combat;
		for(uint i = 0, cnt = intelligence.intel.length; i < cnt; ++i) {
			auto@ intel = intelligence.intel[i];
			if(intel is null || relations.get(intel.empire).isAllied(ai))
				continue;
			double part = 0;
			for(uint n = 0, ncnt = sys.desc.adjacent.length; n < ncnt; ++n) {
				auto@ near = systems.getAI(sys.desc.adjacent[n]);
				if(near is null)
					continue;
				if(near.seenPresent & intel.empire.mask != 0) {
					part = 1;
					break;
				}
				for(uint k = 0, kcnt = near.desc.adjacent.length; k < kcnt && part == 0; ++k) {
					auto@ far = systems.getAI(near.desc.adjacent[k]);
					if(far !is null && far !is sys && far.seenPresent & intel.empire.mask != 0)
						part = rules.dangerFar;
				}
			}
			if(part == 0)
				continue;
			site.exposed = site.exposed || part == 1;
			double chance = part * (ai.empire.isHostile(intel.empire) ? rules.dangerWar : rules.dangerPeace);
			site.danger = max(site.danger, chance);
			//Nobody sends all fleets to one place
			site.attack = max(site.attack, intel.getMilitary(ai) * 0.5);
		}
		auto@ before = getAttacked(sys.obj, false);
		if(site.danger > 0 && before !is null && gameTime < before.time + 900.0) {
			site.danger = min(site.danger + rules.dangerAttacked, 1.0);
			site.exposed = true;
		}
	}

	//The planet that the enemy attacks, or the most valuable one
	Planet@ bestPlanet(AI& ai, SystemAI@ sys) {
		Planet@ place;
		double best = -1;
		for(uint i = 0, cnt = sys.planets.length; i < cnt; ++i) {
			Planet@ pl = sys.planets[i];
			if(pl.owner !is ai.empire)
				continue;
			double value = planetValue.value(ai, pl) + (planetValue.isHome(ai, pl) ? 1000.0 : 0.0) + (pl.isUnderSiege ? 100000.0 : 0.0);
			if(value > best) {
				best = value;
				@place = pl;
			}
		}
		return place;
	}

	void build(AI& ai, SystemAI@ sys, Factory@ factory, DefenceChoice@ choice, double maxTime, bool battle) {
		Planet@ place = bestPlanet(ai, sys);
		const Design@ design = designOf(choice.kind.size);
		if(place is null || design is null)
			return;
		//Close to the planet, because a station does not reach enemies that are 500 away
		vec2d offset = random2d(place.OrbitSize * 0.5, place.OrbitSize * 0.8);
		StationOrder order;
		@order.region = sys.obj;
		@order.build = construction.buildStation(design, place.position, priority = battle ? 2.0 : 1.0);
		order.build.stayAt(place, vec3d(offset.x, 0, offset.y));
		@order.build.onlyAt = factory.obj;
		order.build.maxTime = maxTime;
		order.strength = choice.kind.strength;
		order.started = gameTime;
		order.lastTry = gameTime + (battle ? 40.0 : 90.0);
		order.battle = battle;
		orders.insertLast(order);
	}
};
