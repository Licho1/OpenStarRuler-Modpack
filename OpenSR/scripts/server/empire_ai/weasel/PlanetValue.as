// Planet value
// ------------
// What the loss of one of our planets costs us, in money. This is the income that we lose until we have a replacement,
// on the planet and on the planets that need its resource.
//

import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.ImportData;
import empire_ai.weasel.Planets;
import empire_ai.weasel.Resources;
import empire_ai.weasel.Construction;
import empire_ai.weasel.Colonization;
import empire_ai.weasel.Systems;

import planet_levels;

//Income per budget cycle at a level. A planet of level 0 costs money, so its own loss is not a loss of income.
double levelIncome(Planet& pl, int level) {
	double income = 0;
	for(int i = 1; i <= level; ++i)
		income = max(income, double(getPlanetLevel(pl, i).baseIncome + getPlanetLevel(pl, i).resourceIncome));
	return income;
}

final class PlanetValue {
	Planets@ planets;
	Resources@ resources;
	Construction@ construction;
	Colonization@ colonization;

	void create(AI& ai) {
		@planets = cast<Planets>(ai.planets);
		@resources = cast<Resources>(ai.resources);
		@construction = cast<Construction>(ai.construction);
		@colonization = cast<Colonization>(ai.colonization);
	}

	bool isHome(AI& ai, Planet& pl) {
		return pl is ai.empire.Homeworld;
	}

	double value(AI& ai, Planet& pl) {
		double cycles = ai.behavior.planetValueCycles;
		double total = levelIncome(pl, pl.level) * cycles;
		total += chainLoss(ai, pl, 0) * cycles;
		if(construction.primaryFactory !is null && construction.primaryFactory.obj is pl)
			total += ai.behavior.mainFactoryValue;
		return total;
	}

	//What the planets that we can lose in this system are worth
	double systemValue(AI& ai, SystemAI@ sys, bool& isHome) {
		double total = 0;
		for(uint i = 0, cnt = sys.planets.length; i < cnt; ++i) {
			Planet@ pl = sys.planets[i];
			if(pl.owner !is ai.empire)
				continue;
			if(this.isHome(ai, pl))
				isHome = true;
			total += max(value(ai, pl), ai.behavior.combat.minPlanetValue);
		}
		return total;
	}

	//Income per cycle that other planets lose without the resources of this planet
	double chainLoss(AI& ai, Planet& pl, uint depth) {
		if(depth > 3)
			return 0;
		auto@ plAI = planets.getAI(pl);
		if(plAI is null || plAI.resources is null)
			return 0;
		double loss = 0;
		for(uint i = 0, cnt = plAI.resources.length; i < cnt; ++i) {
			auto@ res = plAI.resources[i];
			if(res is null || res.request is null || !res.request.forLevel)
				continue;
			Planet@ user = cast<Planet>(res.request.obj);
			if(user is null || user is pl || user.owner !is ai.empire || user.level == 0)
				continue;
			if(hasReplacement(ai, res))
				continue;
			//Without one of its resources the planet drops at least one level, and then its own export can stop
			loss += levelIncome(user, user.level) - levelIncome(user, int(user.level) - 1);
			if(int(user.level) <= int(user.primaryResourceLevel))
				loss += chainLoss(ai, user, depth + 1);
		}
		return loss;
	}

	//Whether we own a spare one, or can colonize another one of level 0 nearby
	bool hasReplacement(AI& ai, ExportData@ res) {
		auto@ spec = res.request.spec;
		if(spec is null)
			return false;
		for(uint i = 0, cnt = resources.available.length; i < cnt; ++i) {
			auto@ other = resources.available[i];
			if(other is res || other.request !is null || other.localOnly || other.obj is null || other.obj.region is res.obj.region)
				continue;
			if(other.usable && spec.meets(other.resource, other.obj, res.request.obj))
				return true;
		}
		if(res.resource is null || res.resource.level > 0)
			return false;
		auto@ potentials = colonization.getPotentialColonize();
		for(uint i = 0, cnt = potentials.length; i < cnt; ++i) {
			auto@ other = potentials[i];
			if(other.resource is null || other.resource.level > 0 || other.pl.region is res.obj.region)
				continue;
			if(spec.meets(other.resource, other.pl, res.request.obj))
				return true;
		}
		return false;
	}
};
