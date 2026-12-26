// Defence supply
// --------------
// Sends the free support ships of the empire to planets that an enemy attacks or flies to. Without an attack it changes nothing.
// SupplyPlan.as decides, this file collects the values and gives the orders of a player:
// "defend this planet" and "deploy the reserve here".
//

import empire_ai.weasel.WeaselAI;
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
	Systems@ systems;
	PlanetValue@ planetValue;
	bool log = false;
	double nextPlan = 0;
	//Whether planets can still get the support ships before others. True after loading, so that we look once.
	bool redirected = true;

	void create(AI& ai, PlanetValue@ value) {
		@systems = cast<Systems>(ai.systems);
		@planetValue = value;
	}

	void tick(AI& ai, const array<AttackedPlace@>& attacked) {
		if(gameTime < nextPlan)
			return;
		auto@ rules = ai.behavior.combat;
		nextPlan = gameTime + rules.supplyInterval;
		if(attacked.length == 0) {
			//Without an attack the game shares out the support ships, and fleets at the capital can take them
			if(redirected)
				redirect(ai, array<SuppliedPlanet@>(), array<Planet@>(), array<uint>(), 0);
			redirected = false;
			return;
		}
		redirected = true;
		double income = ai.empire.globalDefenseRate * 60.0;
		bool full = ai.empire.globalDefenseStorage > 0 && ai.empire.globalDefenseStored >= ai.empire.globalDefenseStorage * 0.9999;

		array<SuppliedPlanet@> planets;
		array<Planet@> objects;
		for(uint i = 0, cnt = systems.owned.length; i < cnt; ++i) {
			auto@ sys = systems.owned[i];
			AttackedPlace@ place;
			for(uint n = 0, ncnt = attacked.length; n < ncnt; ++n) {
				if(attacked[n].system is sys)
					@place = attacked[n];
			}
			if(place is null)
				continue;
			for(uint n = 0, ncnt = sys.planets.length; n < ncnt; ++n) {
				Planet@ pl = sys.planets[n];
				if(!pl.valid || pl.owner !is ai.empire)
					continue;
				SuppliedPlanet planet;
				planet.value = max(planetValue.value(ai, pl), rules.minPlanetValue);
				planet.home = planetValue.isHome(ai, pl);
				planet.room = int(pl.SupplyCapacity) - int(pl.SupplyUsed);
				planet.supports = pl.supportCount;
				planet.open = pl.canGainSupports;
				planet.attacked = true;
				planet.theirs = place.theirs;
				planet.enemyIn = place.enemyIn;
				planet.help = place.help;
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

		redirect(ai, planets, objects, planSupply(rules, planets, income), income);
	}

	//Only the chosen planets get the new support ships. Without one the game shares them out.
	void redirect(AI& ai, const array<SuppliedPlanet@>& planets, const array<Planet@>& objects, const array<uint>& chosen, double income) {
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
				ai.print("SUPPLY: no more to "+before[i].name+(planets.length == 0 ? ", nobody attacks" : ""), before[i].region);
		}
		for(uint i = 0, cnt = now.length; i < cnt; ++i) {
			if(before.find(now[i]) >= 0)
				continue;
			ai.empire.setDefending(now[i], true);
			if(log) {
				auto@ planet = planets[chosen[i]];
				ai.print("SUPPLY: "+now[i].name+", value "+int(planet.value)+" theirs "+int(planet.theirs)+" in "+int(planet.enemyIn)
					+" supports "+planet.supports+" room "+planet.room+" income "+int(income), now[i].region);
			}
		}
	}
};
