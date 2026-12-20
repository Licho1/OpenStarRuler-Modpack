// Helpers for towing objects with the Tractor Beam ability.
// Used by the server tow order and by the client GUI that picks a tractor ship.
import abilities;
import artifacts;

//A ship only counts as able to tow an object if its acceleration
//with the object attached stays at least this high.
const double TOW_MIN_ACCEL = 0.1;

//Name of the ability type the tow order uses.
const string TOW_ABILITY = "TractorBeam";

//Distance from the destination object that the drop point has. Near a planet the tow order
//then picks a free spot outside the planet's gravity well.
const double TOW_DROP_MARGIN = 80.0;

int getTractorAbilityId(Object@ obj) {
	if(obj is null || !obj.hasAbilities)
		return -1;
	auto@ type = getAbilityType(TOW_ABILITY);
	if(type is null)
		return -1;
	return obj.findAbilityOfType(type.id);
}

bool hasTractorBeam(Object@ obj) {
	return getTractorAbilityId(obj) != -1;
}

//Returns the object the tractor beam currently holds, or null.
//Also returns null if the ability is disabled.
Object@ getTractorHeld(Object@ obj, int ablId, bool&out disabled) {
	disabled = false;
	if(obj is null || ablId < 0)
		return null;
	array<Ability> abls;
	abls.syncFrom(obj.getAbilities());
	for(uint i = 0, cnt = abls.length; i < cnt; ++i) {
		Ability@ abl = abls[i];
		if(abl.id != ablId)
			continue;
		disabled = abl.disabled;
		for(uint n = 0, ncnt = abl.targets.length; n < ncnt; ++n) {
			if(abl.targets[n].type == TT_Object)
				return abl.targets[n].obj;
		}
		return null;
	}
	return null;
}

//Objects the tow features handle: free floating asteroids and artifacts.
bool isTowCargo(Object@ obj) {
	if(obj is null || !obj.valid)
		return false;
	if(obj.isArtifact)
		return true;
	if(obj.isAsteroid)
		return !obj.owner.valid;
	return false;
}

//Objects a player can order to be towed: any asteroid (also one with a
//mining base, which loses its owner outside that owner's space) and artifacts.
bool isTowable(Object@ obj) {
	if(obj is null || !obj.valid)
		return false;
	return obj.isAsteroid || obj.isArtifact;
}

double getTowCargoMass(Object@ obj) {
	if(obj is null)
		return 0;
	if(obj.isAsteroid)
		return config::ASTEROID_MASS;
	if(obj.isArtifact) {
		auto@ type = getArtifactType(cast<Artifact>(obj).ArtifactType);
		if(type !is null)
			return type.mass;
	}
	return 20.0 * obj.radius * obj.radius;
}

double getTowShipMass(Object@ obj) {
	Ship@ ship = cast<Ship>(obj);
	if(ship !is null) {
		const Design@ dsg = ship.blueprint.design;
		if(dsg !is null)
			return max(dsg.total(HV_Mass), 0.01);
	}
	return max(20.0 * obj.radius * obj.radius, 0.01);
}

//Acceleration of the ship while it tows an object of the given mass.
//Valid for a ship that does not tow anything at the moment.
double getTowAccel(Object@ obj, double cargoMass) {
	if(obj is null || !obj.hasMover)
		return 0;
	double mass = getTowShipMass(obj);
	return obj.maxAcceleration * mass / (mass + cargoMass);
}

//Rough travel time over a distance: accelerate half way, brake half way.
double getTowTravelTime(double dist, double accel) {
	if(accel <= 0)
		return INFINITY;
	return 2.0 * sqrt(max(dist, 0.0) / accel);
}

//Point where a towed object is dropped when it is towed to the destination object.
vec3d getTowDropPoint(Object@ dest, const vec3d& from) {
	if(dest is null)
		return from;
	Region@ reg = cast<Region>(dest);
	if(reg is null && dest.isStar)
		@reg = dest.region;
	vec3d center = reg !is null ? reg.position : dest.position;
	vec3d dir = from - center;
	dir.y = 0;
	if(dir.lengthSQ < 0.001)
		dir = vec3d(1, 0, 0);
	if(reg !is null) {
		//On the orbit of a planet, so no planet runs into the object later
		double dist = reg.radius * 0.5;
		double bestDiff = INFINITY;
		for(uint i = 0, cnt = reg.planetCount; i < cnt; ++i) {
			Planet@ pl = reg.planets[i];
			if(pl is null)
				continue;
			double orbit = pl.position.distanceTo(center);
			double diff = abs(orbit - reg.radius * 0.5);
			if(diff < bestDiff) {
				bestDiff = diff;
				dist = orbit;
			}
		}
		return center + dir.normalized(dist);
	}
	return center + dir.normalized(dest.radius + TOW_DROP_MARGIN);
}
