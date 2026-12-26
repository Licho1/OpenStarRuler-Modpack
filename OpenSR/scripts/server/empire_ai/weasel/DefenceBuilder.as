// Defence builder
// ---------------
// Builds defence stations at valuable systems of the AI: a few before an attack, and one when an enemy is on the way and it can still be
// finished in time. DefencePlan.as decides where and how large.
//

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
	Designs@ designs;
	Fleets@ fleets;
	Intelligence@ intelligence;
	Relations@ relations;
	Systems@ systems;
	PlanetValue@ planetValue;
	bool log = false;

	array<StationOrder@> orders;
	array<AttackedSystem@> attacked;
	double nextPlan = 0;

	void create(AI& ai, PlanetValue@ value) {
		@budget = cast<Budget>(ai.budget);
		@construction = cast<Construction>(ai.construction);
		@designs = cast<Designs>(ai.designs);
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

	bool get_isDue() {
		return gameTime >= nextPlan;
	}

	void tick(AI& ai, const array<DefenceBattle@>& battles) {
		nextPlan = gameTime + 5.0;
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

	//The best factory for a station in this system
	bool means(AI& ai, Region@ region, DefenceMeans& m, double& laborFactor) {
		double best = 0;
		for(uint i = 0, cnt = construction.factories.length; i < cnt; ++i) {
			auto@ f = construction.factories[i];
			if(f.busy || !f.valid || !f.obj.canBuildOrbitals || f.obj.region is null)
				continue;
			int hops = f.obj.region is region ? 0 : systems.tradeDistance(f.obj.region, region);
			if(hops < 0)
				continue;
			double factor = (1.0 + config::ORBITAL_LABOR_COST_STEP * double(hops)) * ai.empire.OrbitalLaborCostFactor;
			double income = f.obj.laborIncome;
			if(income / factor > best) {
				best = income / factor;
				m.laborIncome = income;
				m.laborStored = f.storedLabor;
				laborFactor = factor;
			}
		}
		return best > 0;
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

	void money(AI& ai, DefenceMeans& m) {
		auto@ rules = ai.behavior.combat;
		m.money = budget.spendable(BT_Military);
		double upkeep = upkeepNow();
		m.upkeep = min(double(budget.maintainable(BT_Military)), (double(budget.InitialUpcoming) + upkeep) * rules.stationIncomePart - upkeep);
		double total = 0;
		uint count = 0;
		for(uint i = 0, cnt = fleets.fleets.length; i < cnt; ++i) {
			if(fleets.fleets[i].fleetClass != FC_Combat)
				continue;
			total += sqrt(max(fleets.fleets[i].obj.getFleetMaxStrength(), 0.0));
			count += 1;
		}
		m.fleetStrength = count != 0 ? total / double(count) : 0.0;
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
			present(ai, battle.system.obj, site);
			if(site.attack <= 0 || !means(ai, battle.system.obj, m, site.laborFactor))
				continue;
			sites.insertLast(site);
			auto@ choice = planStation(rules, sites, m);
			if(log)
				ai.print("STATION for a battle: size "+choice.size+" score "+int(choice.score)+" time "+int(choice.buildTime)+" of "+int(min(site.deadline, 9999.0))
					+" value "+int(site.value)+" theirs "+int(site.attack)+" in "+int(site.enemyIn)+" help "+int(site.help)+" in "+int(min(site.helpIn, 9999.0))+" money "+int(m.money)+" upkeep "+int(m.upkeep)
					+" labor "+m.laborIncome, battle.system.obj);
			if(choice.site < 0)
				continue;
			getAttacked(battle.system.obj, true).stations += 1;
			build(ai, battle.system, choice, site.deadline, true);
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
			if(!means(ai, sys.obj, m, site.laborFactor))
				continue;
			sites.insertLast(site);
			places.insertLast(sys);
		}
		auto@ choice = planStationAhead(rules, sites, m);
		if(choice.site < 0)
			return;
		if(log)
			ai.print("STATION ahead"+(sites[choice.site].exposed ? " (exposed)" : "")+": size "+choice.size+" score "+int(choice.score)+" value "+int(sites[choice.site].value)+" danger "
				+int(sites[choice.site].danger * 100)+" % theirs "+int(sites[choice.site].attack)+" money "+int(m.money)+" upkeep "+int(m.upkeep), places[choice.site].obj);
		build(ai, places[choice.site], choice, ai.behavior.constructionMaxTime, false);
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

	void build(AI& ai, SystemAI@ sys, DefenceChoice@ choice, double maxTime, bool battle) {
		auto@ rules = ai.behavior.combat;
		Planet@ place;
		double best = -1;
		for(uint i = 0, cnt = sys.planets.length; i < cnt; ++i) {
			Planet@ pl = sys.planets[i];
			if(pl.owner !is ai.empire)
				continue;
			double value = planetValue.value(ai, pl) + (planetValue.isHome(ai, pl) ? 1000.0 : 0.0);
			if(value > best) {
				best = value;
				@place = pl;
			}
		}
		if(place is null)
			return;
		vec3d pos = place.position;
		vec2d offset = random2d(place.OrbitSize * 0.5, place.OrbitSize * 0.9);
		pos.x += offset.x;
		pos.z += offset.y;
		//The limits are higher than what we expect, so that the AI finds the finished design again and does not make a new one every time
		auto@ design = designs.design(DP_Defense, choice.size, int(stationCost(rules, choice.size) * 1.3), int(stationUpkeep(rules, choice.size) * 1.3));
		StationOrder order;
		@order.region = sys.obj;
		@order.build = construction.buildStation(design, pos, priority = battle ? 2.0 : 1.0);
		order.build.maxTime = maxTime;
		order.strength = stationStrength(rules, choice.size);
		order.started = gameTime;
		order.lastTry = gameTime + (battle ? 40.0 : 90.0);
		order.battle = battle;
		orders.insertLast(order);
	}
};
