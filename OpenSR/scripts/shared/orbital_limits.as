// Limits "one per system", "one per planet" and "one per empire" of orbital modules.
//
// The hooks of a module see only finished orbitals, because an orbital sets its limit when
// it starts to work. These functions also count the orbitals of the same empire that are
// still under construction. The build menus, the placement of the construction tab, the
// server and the AI all use them, so they agree on what can be ordered.
import orbitals;
from orbitals import IOrbitalEffect;
from orbital_effects import LimitOncePerSystem, LimitInOrbitStatus;
from requirement_effects import RequireAttributeLT;
from empire_effects import ModEmpireAttribute;
#section server-side
from regions.regions import getRegion;
#section all

//The builder can order the module at this point: the rules of its hooks, and the limits
//with everything that is under construction.
//The caller checks vision and trade borders itself with canBuildOrbital().
bool canOrderOrbital(Object& builder, const OrbitalModule@ def, const vec3d& position, bool ignoreCost = true) {
	return def.canBuildBy(builder, ignoreCost=ignoreCost)
		&& def.canBuildAt(builder, position)
		&& getReachedLimit(builder.owner, def, position) == -1;
}

//Why the builder cannot order the module at this point. Empty when no hook gives a reason.
string getOrderError(Object& builder, const OrbitalModule@ def, const vec3d& position) {
	for(uint i = 0, cnt = def.hooks.length; i < cnt; ++i) {
		if(!def.hooks[i].canBuildBy(builder) || !def.hooks[i].canBuildAt(builder, position))
			return def.hooks[i].getBuildError(builder, position);
	}
	int limit = getReachedLimit(builder.owner, def, position);
	if(limit != -1)
		return def.hooks[limit].getBuildError(builder, position);
	return "";
}

//Index of the hook of the module whose limit is reached at this point, -1 when there is room.
int getReachedLimit(Empire& emp, const OrbitalModule@ def, const vec3d& position) {
	Region@ region = getRegion(position);
	for(uint i = 0, cnt = def.hooks.length; i < cnt; ++i) {
		auto@ perSystem = cast<const LimitOncePerSystem>(def.hooks[i]);
		if(perSystem !is null && region !is null) {
			if(perSystem.any_empire.boolean ? region.getSystemFlagAny(perSystem.flag.integer)
					: region.getSystemFlag(emp, perSystem.flag.integer))
				return i;
			if(countUnfinished(emp, def, i, region, null) != 0)
				return i;
			continue;
		}

		auto@ perPlanet = cast<const LimitInOrbitStatus>(def.hooks[i]);
		if(perPlanet !is null && region !is null) {
			Object@ planet = region.getOrbitObject(position);
			if(planet !is null && planet.getStatusStackCountAny(perPlanet.status.integer)
					+ countUnfinished(emp, def, i, region, planet) >= perPlanet.max_stacks.integer)
				return i;
			continue;
		}

		if(isEmpireLimitReached(emp, def, i))
			return i;
	}
	return -1;
}

//The empire has as many of this module as it may have, wherever they are.
bool isEmpireLimitReached(Empire& emp, const OrbitalModule@ def) {
	for(uint i = 0, cnt = def.hooks.length; i < cnt; ++i) {
		if(isEmpireLimitReached(emp, def, i))
			return true;
	}
	return false;
}

bool isEmpireLimitReached(Empire& emp, const OrbitalModule@ def, uint index) {
	auto@ limit = cast<const RequireAttributeLT>(def.hooks[index]);
	if(limit is null)
		return false;
	double used = emp.getAttribute(limit.attribute.integer);
	double perOrbital = getAttributePerOrbital(def, index);
	if(perOrbital > 0)
		used += perOrbital * countUnfinished(emp, def, index, null, null);
	return used >= limit.value.decimal;
}

//How much one orbital raises the attribute that this hook limits. More than 0 only when the
//hook is a limit on the number of orbitals.
double getAttributePerOrbital(const OrbitalModule@ def, uint index) {
	auto@ limit = cast<const RequireAttributeLT>(def.hooks[index]);
	if(limit is null)
		return 0.0;
	for(uint i = 0, cnt = def.hooks.length; i < cnt; ++i) {
		auto@ mod = cast<const ModEmpireAttribute>(def.hooks[i]);
		if(mod !is null && mod.attribute.integer == limit.attribute.integer)
			return mod.value.decimal;
	}
	return 0.0;
}

//Orbitals of the empire that will use up the limit of this hook, but do not work yet.
//An orbital that is already finished also counts until its first tick.
int countUnfinished(Empire& emp, const OrbitalModule@ def, uint index, Region@ region, Object@ planet) {
	int count = 0;
	DataList@ objs = emp.getOrbitals();
	Object@ obj;
	while(receive(objs, obj)) {
		Orbital@ orb = cast<Orbital>(obj);
		if(orb is null || !orb.valid || !orb.isDisabled)
			continue;
		if(region !is null) {
			//An orbital that travels through the system does not use its limit
			if(orb.inFTL || getRegion(orb.position) !is region)
				continue;
			if(planet !is null && region.getOrbitObject(orb.position) !is planet)
				continue;
		}
		auto@ other = getOrbitalModule(orb.coreModule);
		if(other is def || (other !is null && hasSameLimit(other, def.hooks[index])))
			++count;
	}
	return count;
}

//Different modules can share one limit.
bool hasSameLimit(const OrbitalModule@ def, const IOrbitalEffect@ limit) {
	auto@ perSystem = cast<const LimitOncePerSystem>(limit);
	auto@ perPlanet = cast<const LimitInOrbitStatus>(limit);
	for(uint i = 0, cnt = def.hooks.length; i < cnt; ++i) {
		if(perSystem !is null) {
			auto@ hook = cast<const LimitOncePerSystem>(def.hooks[i]);
			if(hook !is null && hook.flag.integer == perSystem.flag.integer)
				return true;
		}
		if(perPlanet !is null) {
			auto@ hook = cast<const LimitInOrbitStatus>(def.hooks[i]);
			if(hook !is null && hook.status.integer == perPlanet.status.integer)
				return true;
		}
	}
	return false;
}
