// Defence supply
// --------------
// Sends the free support ships of the empire to the planets that need them: to attacked planets first, and to valuable planets
// at the border when nobody attacks. SupplyPlan.as decides, this file collects the values and gives the orders of a player:
// "defend this planet" and "deploy the reserve here".
//

import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.Intelligence;
import empire_ai.weasel.Relations;
import empire_ai.weasel.Systems;
import empire_ai.weasel.PlanetValue;
import empire_ai.weasel.SupplyPlan;

//A system that is under attack, or that an enemy flies to
final class AttackedPlace {
	SystemAI@ system;
	double theirs = 0;
	double enemyIn = 0;
	double help = 0;
};

final class DefenceSupply {
	Intelligence@ intelligence;
	Relations@ relations;
	Systems@ systems;
	PlanetValue@ planetValue;
	bool log = false;
	double nextPlan = 0;
	double nextPeacePlan = 0;

	void create(AI& ai, PlanetValue@ value) {
		@intelligence = cast<Intelligence>(ai.intelligence);
		@relations = cast<Relations>(ai.relations);
		@systems = cast<Systems>(ai.systems);
		@planetValue = value;
	}

	//How likely an attack on the system is, from the empires that we have seen next to it
	double danger(AI& ai, SystemAI@ sys) {
		double most = 0;
		for(uint i = 0, cnt = intelligence.intel.length; i < cnt; ++i) {
			auto@ intel = intelligence.intel[i];
			if(intel is null || relations.get(intel.empire).isAllied(ai))
				continue;
			double chance = ai.empire.isHostile(intel.empire) ? 1.0 : ai.behavior.combat.supplyPeaceDanger;
			if(chance <= most)
				continue;
			if(sys.seenPresent & intel.empire.mask != 0) {
				most = chance;
				continue;
			}
			for(uint n = 0, ncnt = sys.desc.adjacent.length; n < ncnt; ++n) {
				auto@ near = systems.getAI(sys.desc.adjacent[n]);
				if(near !is null && near.seenPresent & intel.empire.mask != 0) {
					most = chance;
					break;
				}
			}
		}
		return most;
	}

	void tick(AI& ai, const array<AttackedPlace@>& attacked, bool fleetsWait) {
		if(gameTime < nextPlan)
			return;
		auto@ rules = ai.behavior.combat;
		nextPlan = gameTime + rules.supplyInterval;
		if(attacked.length == 0) {
			if(gameTime < nextPeacePlan)
				return;
			nextPeacePlan = gameTime + rules.supplyPeaceInterval;
		}
		else {
			//Look at once when it is over
			nextPeacePlan = 0;
		}
		double income = ai.empire.globalDefenseRate * 60.0;
		bool full = ai.empire.globalDefenseStorage > 0 && ai.empire.globalDefenseStored >= ai.empire.globalDefenseStorage * 0.9999;
		if(income <= 0 && !full)
			return;

		array<SuppliedPlanet@> planets;
		array<Planet@> objects;
		for(uint i = 0, cnt = systems.owned.length; i < cnt; ++i) {
			auto@ sys = systems.owned[i];
			AttackedPlace@ place;
			for(uint n = 0, ncnt = attacked.length; n < ncnt; ++n) {
				if(attacked[n].system is sys)
					@place = attacked[n];
			}
			//The values of all planets are needed only when nobody attacks
			if(place is null && attacked.length != 0)
				continue;
			double chance = place is null ? danger(ai, sys) : 1.0;
			if(chance <= 0)
				continue;
			for(uint n = 0, ncnt = sys.planets.length; n < ncnt; ++n) {
				Planet@ pl = sys.planets[n];
				if(!pl.valid || pl.owner !is ai.empire)
					continue;
				SuppliedPlanet planet;
				planet.value = max(planetValue.value(ai, pl), rules.minPlanetValue);
				planet.home = planetValue.isHome(ai, pl);
				planet.danger = chance;
				planet.room = int(pl.SupplyCapacity) - int(pl.SupplyUsed);
				planet.supports = pl.supportCount;
				planet.open = pl.canGainSupports;
				if(place !is null) {
					planet.attacked = true;
					planet.theirs = place.theirs;
					planet.enemyIn = place.enemyIn;
					planet.help = place.help;
				}
				planets.insertLast(planet);
				objects.insertLast(pl);
			}
		}

		if(full) {
			int at = planReserve(rules, planets, income);
			if(at >= 0) {
				if(log)
					ai.print("SUPPLY: reserve of "+int(ai.empire.globalDefenseStored)+" to "+objects[at].name+", value "+int(planets[at].value)+" theirs "+int(planets[at].theirs)
						+" supports "+planets[at].supports+" income "+int(income), objects[at].region);
				ai.empire.deployDefense(objects[at]);
				planets[at].open = true;
			}
		}

		auto@ chosen = planSupply(rules, planets, income, fleetsWait);
		array<Object@> now;
		for(uint i = 0, cnt = chosen.length; i < cnt; ++i)
			now.insertLast(objects[chosen[i]]);
		array<Object@> before;
		DataList@ marked = ai.empire.getDefending();
		Object@ obj;
		while(receive(marked, obj)) {
			//Other parts of the AI mark systems and orbitals
			if(obj !is null && obj.isPlanet)
				before.insertLast(obj);
		}
		for(uint i = 0, cnt = before.length; i < cnt; ++i) {
			if(now.find(before[i]) >= 0)
				continue;
			ai.empire.setDefending(before[i], false);
			if(log)
				ai.print("SUPPLY: no more to "+before[i].name+(attacked.length == 0 ? (fleetsWait ? ", the fleets need them" : ", nobody attacks") : ""), before[i].region);
		}
		for(uint i = 0, cnt = now.length; i < cnt; ++i) {
			if(before.find(now[i]) >= 0)
				continue;
			ai.empire.setDefending(now[i], true);
			if(log) {
				auto@ planet = planets[chosen[i]];
				ai.print("SUPPLY: "+(planet.attacked ? "attacked " : "")+now[i].name+", value "+int(planet.value)+" theirs "+int(planet.theirs)+" in "+int(planet.enemyIn)
					+" supports "+planet.supports+" room "+planet.room+" income "+int(income), now[i].region);
			}
		}
	}
};
