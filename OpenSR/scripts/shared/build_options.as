// What an object can build at a point or on a target right now.
//
// The right-click menus use these functions to leave out everything that the server
// would refuse, or would accept and remove from the queue later. The rules are the hooks
// of the module or design, the same ones that the server asks. The prices are calculated
// like in server/construction/Construction.as.
import orbitals;
import resources;
import cargo;
import constructible;
from orbital_effects import LimitOncePerSystem, LimitInOrbitStatus;
from requirement_effects import RequireAttributeLT;
#section server-side
from regions.regions import getRegion;
#section all

//Money the empire can spend now, including what it can borrow.
bool canAfford(Empire& emp, int amount) {
	return amount <= 0 || emp.canPay(amount);
}

//An order without labor stays in the queue forever. Stored labor also counts.
bool hasLaborFor(Object& builder, double labor) {
	return labor <= 0 || builder.laborIncome > 0 || builder.currentLaborStored >= labor;
}

// {{{ Orbital modules
int getOrbitalPrice(Object& builder, const OrbitalModule@ def) {
	int build = def.buildCost * builder.owner.OrbitalBuildCostFactor;
	build = ceil(double(build) * double(builder.orbitalBuildCost) / 100.0);
	build *= builder.constructionCostMod;
	return build;
}

double getOrbitalLabor(Object& builder, const OrbitalModule@ def) {
	return def.laborCost * builder.owner.OrbitalLaborCostFactor;
}

//Orbitals under construction do not run their hooks yet. So the limits "one per system",
//"one per planet" and "one per empire" do not see them, and the server accepts a second order.
//When the first orbital is finished, the server removes the second one. This function
//finds such orbitals of the same empire.
bool isLimitReachedByUnfinished(Object& builder, const OrbitalModule@ def, const vec3d& position) {
	Region@ region = getRegion(position);
	if(region is null)
		return false;
	Empire@ emp = builder.owner;

	for(uint i = 0, cnt = def.hooks.length; i < cnt; ++i) {
		auto@ perSystem = cast<const LimitOncePerSystem>(def.hooks[i]);
		auto@ perPlanet = cast<const LimitInOrbitStatus>(def.hooks[i]);
		auto@ perEmpire = cast<const RequireAttributeLT>(def.hooks[i]);
		if(perSystem is null && perPlanet is null && perEmpire is null)
			continue;

		Object@ planet;
		double used = 0, limit = 1;
		if(perPlanet !is null) {
			@planet = region.getOrbitObject(position);
			if(planet is null)
				continue;
			used = planet.getStatusStackCountAny(perPlanet.status.integer);
			limit = perPlanet.max_stacks.integer;
		}
		else if(perEmpire !is null) {
			used = emp.getAttribute(perEmpire.attribute.integer);
			limit = perEmpire.value.decimal;
		}

		DataList@ objs = emp.getOrbitals();
		Object@ obj;
		while(receive(objs, obj)) {
			Orbital@ orb = cast<Orbital>(obj);
			if(orb is null || !orb.valid || !orb.isDisabled)
				continue;
			auto@ other = getOrbitalModule(orb.coreModule);
			if(other is null)
				continue;

			if(perSystem !is null) {
				if(orb.region is region && hasSystemLimit(other, perSystem.flag.integer))
					used += 1;
			}
			else if(perPlanet !is null) {
				if(orb.region is region && hasPlanetLimit(other, perPlanet.status.integer)
						&& region.getOrbitObject(orb.position) is planet)
					used += 1;
			}
			else if(other is def)
				used += 1;
		}
		if(used >= limit)
			return true;
	}
	return false;
}

bool hasSystemLimit(const OrbitalModule@ def, int flag) {
	for(uint i = 0, cnt = def.hooks.length; i < cnt; ++i) {
		auto@ hook = cast<const LimitOncePerSystem>(def.hooks[i]);
		if(hook !is null && hook.flag.integer == flag)
			return true;
	}
	return false;
}

bool hasPlanetLimit(const OrbitalModule@ def, int status) {
	for(uint i = 0, cnt = def.hooks.length; i < cnt; ++i) {
		auto@ hook = cast<const LimitInOrbitStatus>(def.hooks[i]);
		if(hook !is null && hook.status.integer == status)
			return true;
	}
	return false;
}

//The builder can build the module at this point and the empire can pay for it now.
//The caller checks the position itself with canBuildOrbital().
bool canOfferOrbital(Object& builder, const OrbitalModule@ def, const vec3d& position) {
	if(!builder.canBuildOrbitals)
		return false;
	if(!def.canBuildBy(builder, ignoreCost=false))
		return false;
	if(!def.canBuildAt(builder, position))
		return false;
	if(!canAfford(builder.owner, getOrbitalPrice(builder, def)))
		return false;
	if(!hasLaborFor(builder, getOrbitalLabor(builder, def)))
		return false;
	return !isLimitReachedByUnfinished(builder, def, position);
}
// }}}

// {{{ Station designs
int getStationPrice(Object& builder, const Design@ dsg) {
	int build = getBuildCost(dsg);
	build *= builder.owner.OrbitalBuildCostFactor;
	build *= builder.constructionCostMod;
	return build;
}

double getStationLabor(Object& builder, const Design@ dsg) {
	return getLaborCost(dsg) * builder.owner.OrbitalLaborCostFactor;
}

//Costs of special subsystems that payDesignCosts() takes: energy, influence, FTL and cargo.
bool canPayDesignCosts(Object& builder, const Design@ dsg) {
	Empire@ emp = builder.owner;
	double energy = dsg.total(SV_EnergyBuildCost);
	if(energy > 0 && emp.EnergyStored < energy)
		return false;
	int influence = dsg.total(SV_InfluenceBuildCost);
	if(influence > 0 && emp.Influence < influence)
		return false;
	double ftl = dsg.total(SV_FTLBuildCost);
	if(ftl > 0 && emp.FTLStored < ftl)
		return false;
	for(uint i = 0, cnt = getCargoTypeCount(); i < cnt; ++i) {
		auto@ type = getCargoType(i);
		if(int(type.variable) == -1)
			continue;
		double amount = dsg.total(type.variable);
		if(amount > 0 && (!builder.hasCargo || builder.getCargoStored(type.id) < amount))
			return false;
	}
	return true;
}

bool canOfferStation(Object& builder, const Design@ dsg) {
	if(!builder.canBuildOrbitals)
		return false;
	if(dsg.obsolete || !dsg.hasTag(ST_Station) || dsg.hasTag(ST_Satellite))
		return false;
	return canAfford(builder.owner, getStationPrice(builder, dsg))
		&& canPayDesignCosts(builder, dsg)
		&& hasLaborFor(builder, getStationLabor(builder, dsg));
}
// }}}

// {{{ Retrofit, asteroids and terraforming
//Price of a retrofit of the whole fleet at this builder, -1 when there is nothing to retrofit.
int getRetrofitPrice(Object& builder, Object& leader) {
	int cost = leader.getRetrofitCost();
	if(cost >= 0)
		cost *= builder.constructionCostMod;
	return cost;
}

bool canOfferRetrofit(Object& builder, Object& leader) {
	int price = getRetrofitPrice(builder, leader);
	if(price < 0 || !canAfford(builder.owner, price) || !hasLaborFor(builder, leader.getRetrofitLabor()))
		return false;
	//The special costs of the flagship. The server also takes them for each support ship.
	Ship@ ship = cast<Ship>(leader);
	return ship is null || canPayDesignCosts(builder, ship.blueprint.design.mostUpdated().newest().mostUpdated());
}

bool isBaseQueuedAt(Object@ builder, Asteroid& asteroid) {
	if(builder is null || !builder.valid || !builder.hasConstruction || builder.constructionCount == 0)
		return false;
	DataList@ queue = builder.getConstructionQueue();
	Constructible cons;
	while(receive(queue, cons)) {
		if(cons.type == CT_Asteroid && cons.obj is asteroid)
			return true;
	}
	return false;
}

//An asteroid has room for one mining base. When one is already in a queue, the server
//accepts a second order and removes it when the first base is finished.
bool isMiningBaseQueued(Empire& emp, Asteroid& asteroid) {
	for(uint i = 0, cnt = emp.planetCount; i < cnt; ++i) {
		if(isBaseQueuedAt(emp.planetList[i], asteroid))
			return true;
	}
	DataList@ objs = emp.getOrbitals();
	Object@ obj;
	while(receive(objs, obj)) {
		if(isBaseQueuedAt(obj, asteroid))
			return true;
	}
	return false;
}

int getTerraformPrice(Object& builder, const ResourceType@ type, double pathFactor) {
	return double(type.terraformCost) * builder.terraformCostMod * builder.constructionCostMod * pathFactor;
}

//At least one resource is possible for this planet and can be paid now.
bool canOfferTerraform(Object& builder, Object& planet, double pathFactor) {
	for(uint i = 0, cnt = getResourceCount(); i < cnt; ++i) {
		const ResourceType@ type = getResource(i);
		if(type.terraformLabor <= 0 || !type.canTerraform(builder, planet))
			continue;
		if(canAfford(builder.owner, getTerraformPrice(builder, type, pathFactor))
				&& hasLaborFor(builder, type.terraformLabor * pathFactor))
			return true;
	}
	return false;
}
// }}}
