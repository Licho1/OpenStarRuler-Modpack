// Defence builder
// ---------------
// Builds a few outposts and Defense Platforms at valuable planets before an enemy comes, with the normal orders of a player.
// DefencePlan.as decides where and what, this file collects the values. It counts what stands in our systems every time, so outposts
// that we built for our territory count too.
//

import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.Budget;
import empire_ai.weasel.Construction;
import empire_ai.weasel.Fleets;
import empire_ai.weasel.Orbitals;
import empire_ai.weasel.Systems;
import empire_ai.weasel.PlanetValue;
import empire_ai.weasel.DefencePlan;

import saving;
from orbital_limits import getReachedLimit;

const string PLATFORM_DESIGN = "Defense Platform";

//A place in the orbit of a planet. The planet moves until the work starts.
final class OrbitPlace {
	Planet@ planet;
	vec3d offset;
	double ordered = 0;

	OrbitPlace() {}
	OrbitPlace(Planet@ pl) {
		@planet = pl;
		//Close enough to shoot at everybody who takes the planet
		vec2d pos = random2d(pl.OrbitSize * 0.5, pl.OrbitSize * 0.8);
		offset = vec3d(pos.x, 0, pos.y);
		ordered = gameTime;
	}

	vec3d get_position() {
		return planet is null ? offset : planet.position + offset;
	}

	//The order waits too long for its money or a factory, or the planet is not ours any more
	bool isOver(AI& ai) {
		return planet is null || !planet.valid || planet.owner !is ai.empire || gameTime > ordered + ai.behavior.combat.defenceMaxWait;
	}

	void save(SaveFile& file) {
		file << planet << offset << ordered;
	}

	void load(SaveFile& file) {
		file >> planet >> offset >> ordered;
	}
};

double orbitalLabor(AI& ai, Object@ factory, Planet@ planet, double labor) {
	labor *= ai.empire.OrbitalLaborCostFactor;
	if(factory.region !is null && planet !is null && planet.region !is null) {
		int hops = cast<Systems>(ai.systems).tradeDistance(factory.region, planet.region);
		if(hops > 0)
			labor *= 1.0 + config::ORBITAL_LABOR_COST_STEP * double(hops);
	}
	return labor;
}

class BuildDefencePlatform : BuildStation {
	OrbitPlace place;

	BuildDefencePlatform() {}
	BuildDefencePlatform(const Design@ dsg, Planet@ pl) {
		place = OrbitPlace(pl);
		position = place.position;
		set(dsg);
	}

	void save(Construction& construction, SaveFile& file) override {
		BuildStation::save(construction, file);
		place.save(file);
	}

	void load(Construction& construction, SaveFile& file) override {
		BuildStation::load(construction, file);
		place.load(file);
	}

	double laborCost(AI& ai, Object@ obj) override {
		return orbitalLabor(ai, obj, place.planet, baseLabor);
	}

	bool tick(AI& ai, Construction& construction, double time) override {
		position = place.position;
		if(!started && place.isOver(ai)) {
			construction.drop(this);
			return false;
		}
		return BuildStation::tick(ai, construction, time);
	}

	void construct(AI& ai, Factory@ f) override {
		position = place.position;
		BuildStation::construct(ai, f);
	}
};

class BuildDefenceOutpost : BuildOrbital {
	OrbitPlace place;

	BuildDefenceOutpost() {}
	BuildDefenceOutpost(const OrbitalModule@ module, Planet@ pl) {
		place = OrbitPlace(pl);
		position = place.position;
		@_module = module;
		baseLabor = module.laborCost;
	}

	void save(Construction& construction, SaveFile& file) override {
		BuildOrbital::save(construction, file);
		place.save(file);
	}

	void load(Construction& construction, SaveFile& file) override {
		BuildOrbital::load(construction, file);
		place.load(file);
	}

	double laborCost(AI& ai, Object@ obj) override {
		return orbitalLabor(ai, obj, place.planet, baseLabor);
	}

	bool tick(AI& ai, Construction& construction, double time) override {
		position = place.position;
		if(!started && place.isOver(ai)) {
			construction.drop(this);
			return false;
		}
		return BuildOrbital::tick(ai, construction, time);
	}

	void construct(AI& ai, Factory@ f) override {
		position = place.position;
		BuildOrbital::construct(ai, f);
	}
};

OrbitPlace@ defencePlaceOf(AllocateConstruction@ build) {
	auto@ platform = cast<BuildDefencePlatform>(build);
	if(platform !is null)
		return platform.place;
	auto@ outpost = cast<BuildDefenceOutpost>(build);
	if(outpost !is null)
		return outpost.place;
	return null;
}

final class AttackedRegion {
	Region@ region;
	double time = 0;
};

final class DefenceBuilder {
	Budget@ budget;
	Construction@ construction;
	Fleets@ fleets;
	Orbitals@ orbitals;
	Systems@ systems;
	PlanetValue@ planetValue;
	bool log = false;

	double nextPlan = 0;
	//Not before this time we order the next defence
	double nextOrder = 0;
	//Where enemies attacked us, and where our defences stood when we looked for the last time
	array<AttackedRegion@> attacks;
	array<Region@> defended;
	//Our last order, until it is started or given up, and the pause that it set. Not saved.
	AllocateConstruction@ ordered;
	double orderPause = 0;

	void create(AI& ai, PlanetValue@ value) {
		@budget = cast<Budget>(ai.budget);
		@construction = cast<Construction>(ai.construction);
		@fleets = cast<Fleets>(ai.fleets);
		@orbitals = cast<Orbitals>(ai.orbitals);
		@systems = cast<Systems>(ai.systems);
		@planetValue = value;
	}

	void save(SaveFile& file) {
		file << nextOrder;
		uint cnt = attacks.length;
		file << cnt;
		for(uint i = 0; i < cnt; ++i)
			file << attacks[i].region << attacks[i].time;
		cnt = defended.length;
		file << cnt;
		for(uint i = 0; i < cnt; ++i)
			file << defended[i];
	}

	void load(SaveFile& file) {
		file >> nextOrder;
		uint cnt = 0;
		file >> cnt;
		for(uint i = 0; i < cnt; ++i) {
			AttackedRegion att;
			file >> att.region >> att.time;
			if(att.region !is null)
				attacks.insertLast(att);
		}
		file >> cnt;
		for(uint i = 0; i < cnt; ++i) {
			Region@ reg;
			file >> reg;
			if(reg !is null)
				defended.insertLast(reg);
		}
	}

	void attacked(Region@ region) {
		for(uint i = 0, cnt = attacks.length; i < cnt; ++i) {
			if(attacks[i].region is region) {
				attacks[i].time = gameTime;
				return;
			}
		}
		AttackedRegion att;
		@att.region = region;
		att.time = gameTime;
		attacks.insertLast(att);
	}

	bool wasAttacked(AI& ai, Region@ region) {
		bool found = false;
		for(int i = int(attacks.length) - 1; i >= 0; --i) {
			if(gameTime > attacks[i].time + ai.behavior.combat.defenceAttackMemory)
				attacks.removeAt(i);
			else if(attacks[i].region is region)
				found = true;
		}
		return found;
	}

	//Armed stations of ours. Gates and other stations without weapons do not count.
	uint platformsIn(Region@ region) {
		uint count = 0;
		for(uint i = 0, cnt = fleets.fleets.length; i < cnt; ++i) {
			Ship@ ship = cast<Ship>(fleets.fleets[i].obj);
			if(ship !is null && ship.valid && ship.isStation && ship.region is region && ship.blueprint.design.total(SV_DPS) > 0)
				count += 1;
		}
		return count;
	}

	//The defence that we have ordered, also while it is under construction
	AllocateConstruction@ get_current() {
		for(uint i = 0, cnt = construction.allocations.length; i < cnt; ++i) {
			if(defencePlaceOf(construction.allocations[i]) !is null)
				return construction.allocations[i];
		}
		for(uint i = 0, cnt = construction.factories.length; i < cnt; ++i) {
			if(construction.factories[i].active !is null && defencePlaceOf(construction.factories[i].active) !is null)
				return construction.factories[i].active;
		}
		return null;
	}

	//A flagship or a colony ship waits for its money
	bool get_othersWait() {
		if(budget.parts[BT_Colonization].allocations.length != 0)
			return true;
		for(uint i = 0, cnt = construction.allocations.length; i < cnt; ++i) {
			if(cast<BuildFlagship>(construction.allocations[i]) !is null)
				return true;
		}
		return false;
	}

	double fleetUpkeep() {
		double upkeep = 0;
		for(uint i = 0, cnt = fleets.fleets.length; i < cnt; ++i) {
			Ship@ ship = cast<Ship>(fleets.fleets[i].obj);
			if(ship !is null && fleets.fleets[i].fleetClass == FC_Combat && !ship.isFree)
				upkeep += ship.blueprint.design.total(HV_MaintainCost);
		}
		return upkeep;
	}

	//Looks for other empires in the systems around, where we have seen them
	void border(AI& ai, SystemAI@ sys, DefencePlace& place) {
		uint others = ai.enemyMask | ai.neutralMask;
		for(uint i = 0, cnt = sys.desc.adjacent.length; i < cnt; ++i) {
			auto@ near = systems.getAI(sys.desc.adjacent[i]);
			if(near is null)
				continue;
			if(near.seenPresent & others != 0)
				place.border = 1;
			place.war = place.war || near.seenPresent & ai.enemyMask != 0;
			for(uint n = 0, ncnt = near.desc.adjacent.length; n < ncnt; ++n) {
				auto@ far = systems.getAI(near.desc.adjacent[n]);
				if(far is null || far is sys || far.seenPresent & others == 0)
					continue;
				if(place.border == 0)
					place.border = 2;
				place.war = place.war || far.seenPresent & ai.enemyMask != 0;
			}
		}
	}

	//busy: enemies are in one of our systems or fly to it. Then the fleets need the money.
	void tick(AI& ai, bool busy) {
		if(gameTime < nextPlan)
			return;
		auto@ rules = ai.behavior.combat;
		nextPlan = gameTime + rules.defenceInterval;

		array<Region@> now;
		for(uint i = 0, cnt = systems.owned.length; i < cnt; ++i) {
			Region@ reg = systems.owned[i].obj;
			if(platformsIn(reg) != 0 || orbitals.haveInSystem(ai.defs.TradeOutpost, reg))
				now.insertLast(reg);
		}
		for(uint i = 0, cnt = defended.length; i < cnt; ++i) {
			if(now.find(defended[i]) < 0) {
				nextOrder = max(nextOrder, gameTime + rules.defenceLossPause);
				if(log)
					ai.print("DEFENCE lost, no new one for "+int(rules.defenceLossPause)+" s", defended[i]);
			}
		}
		defended = now;

		if(ordered !is null && (ordered.started || ordered.completed)) {
			auto@ place = defencePlaceOf(ordered);
			if(log)
				ai.print("DEFENCE "+(ordered.started ? "started: " : "given up: ")+ordered.toString(), place.planet);
			//We did not pay for it, so we look for another place soon. The pause after a loss stays.
			if(!ordered.started && nextOrder == orderPause)
				nextOrder = min(nextOrder, gameTime + rules.defenceRetryPause);
			@ordered = null;
		}
		if(current !is null || busy || gameTime < nextOrder || rules.defenceMost == 0)
			return;
		//Flagships and colonies come first. From Hard on the support ships would take all that is left, so there we do not wait longer
		if(budget.Progress < rules.defenceCyclePart || (!budget.checkedMilitarySpending && budget.Progress < 0.33) || othersWait || ai.empire.EstNextBudget < budget.lowThreshold)
			return;

		DefenceMeans means;
		means.money = budget.spendable(BT_Infrastructure);
		means.fleetUpkeep = fleetUpkeep();
		const Design@ design = ai.empire.getDesign(PLATFORM_DESIGN);
		if(design !is null)
			@design = design.mostUpdated();
		if(design !is null && !design.obsolete && design.total(SV_DPS) > 0) {
			means.platformCost = design.total(HV_BuildCost) * ai.empire.OrbitalBuildCostFactor;
			means.platformUpkeep = design.total(HV_MaintainCost);
		}
		auto@ module = ai.defs.TradeOutpost;
		if(module !is null) {
			means.outpostCost = double(module.buildCost) * ai.empire.OrbitalBuildCostFactor;
			means.outpostUpkeep = module.maintenance;
		}
		//Too poor for any of them. The values of all planets take time.
		if(means.fleetUpkeep * rules.defenceFirstPart < min(means.platformUpkeep, means.outpostUpkeep))
			return;

		array<DefencePlace@> places;
		array<Planet@> planets;
		for(uint i = 0, cnt = systems.owned.length; i < cnt; ++i) {
			auto@ sys = systems.owned[i];
			DefencePlace place;
			Planet@ best;
			for(uint n = 0, ncnt = sys.planets.length; n < ncnt; ++n) {
				Planet@ pl = sys.planets[n];
				if(!pl.valid || pl.owner !is ai.empire)
					continue;
				double value = planetValue.value(ai, pl);
				bool home = planetValue.isHome(ai, pl);
				if(best is null || (home && !place.home) || (value > place.value && !place.home)) {
					@best = pl;
					place.value = value;
					place.home = home;
				}
			}
			if(best is null)
				continue;
			border(ai, sys, place);
			place.attacked = wasAttacked(ai, sys.obj);
			place.platforms = platformsIn(sys.obj);
			//Only one outpost is allowed in a system, also while it is under construction
			place.outposts = module !is null && (orbitals.haveInSystem(module, sys.obj) || getReachedLimit(ai.empire, module, best.position) != -1) ? 1 : 0;
			places.insertLast(place);
			planets.insertLast(best);
		}

		auto@ choice = planDefence(rules, places, means, randomd());
		if(choice.place < 0)
			return;
		Planet@ pl = planets[choice.place];
		AllocateConstruction@ order;
		if(choice.kind == DK_Platform)
			@order = BuildDefencePlatform(design, pl);
		else
			@order = BuildDefenceOutpost(module, pl);
		//Another factory than the one for the flagships builds it when we have one
		order.moneyType = BT_Infrastructure;
		construction.build(order);
		@ordered = order;
		nextOrder = gameTime + rules.defencePause;
		orderPause = nextOrder;
		if(log)
			ai.print("DEFENCE ordered: "+order.toString()+" value "+int(places[choice.place].value)+" border "+places[choice.place].border+(places[choice.place].war ? " war" : "")
				+(places[choice.place].attacked ? " attacked" : "")+" money "+int(means.money)+" fleet upkeep "+int(means.fleetUpkeep), pl);
	}
};
