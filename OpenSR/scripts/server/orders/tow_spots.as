// Drop spots for towed objects (TowOrder).
//
// An object that is dropped near a planet or on a planet's orbit gets a spot on that same
// orbit around the star, next to the planet. Objects on one orbit move at the same speed,
// so the distance to the planet and between the dropped objects stays the same, and the
// other planets never cross the spot. Any other drop point is used as it is, or the nearest
// free point if something is in the way.
import systems;
import regions.regions;

//Free space between dropped objects, and between them and other objects.
const double TOW_SPACING = 100.0;
//Free space between a dropped object and the edge of a planet's gravity well.
const double TOW_WELL_GAP = 40.0;
//A drop point that is closer than this to the surface line of a planet's orbit is moved onto the orbit.
const double TOW_ORBIT_GAP = 40.0;
//Distance between the points that the search checks.
const double TOW_SPOT_STEP = 20.0;
//How far from the wanted point the search goes in open space.
const double TOW_SPOT_RANGE = 600.0;

double flatDistance(const vec3d& a, const vec3d& b) {
	double x = a.x - b.x, z = a.z - b.z;
	return sqrt(x * x + z * z);
}

//Angle from one flat direction to another, between -pi and pi.
double flatAngle(const vec3d& from, const vec3d& to) {
	double angle = atan2(to.z, to.x) - atan2(from.z, from.x);
	if(angle > pi)
		angle -= twopi;
	else if(angle < -pi)
		angle += twopi;
	return angle;
}

//Where a tow order drops its cargo.
class TowSpot {
	//The drop point was in the gravity well of the planet, so any free spot next to the planet is good.
	bool atPlanet = false;
	//Planet whose orbit the spot is on, or null for a fixed point.
	Planet@ planet;
	//Center of that orbit, and the angle between the planet and the spot.
	vec3d center;
	double angle = 0;
	vec3d point;

	//The spot moves along the orbit together with the planet.
	vec3d get_position() const {
		if(planet is null)
			return point;
		vec3d off = planet.position - center;
		double c = cos(angle), s = sin(angle);
		return center + vec3d(off.x * c - off.z * s, 0, off.x * s + off.z * c);
	}

	double get_orbitRadius() const {
		return flatDistance(planet.position, center);
	}
};

//Spots of all tow orders that carry something now, so two ships do not pick the same one.
array<TowSpot@> towSpots;
Mutex towSpotMutex;

void freeTowSpot(TowSpot@ spot) {
	if(spot is null)
		return;
	Lock lock(towSpotMutex);
	int index = towSpots.find(spot);
	if(index >= 0)
		towSpots.removeAt(index);
}

//Objects near the drop point and the distance to keep from each of them.
class TowObstacles {
	array<vec3d> positions;
	array<double> distances;

	void add(const vec3d& pos, double distance) {
		positions.insertLast(pos);
		distances.insertLast(distance);
	}

	void find(Object@ cargo, const vec3d& center, double range) {
		vec3d bound(range, 400.0, range);
		array<Object@>@ objs = findInBox(center - bound, center + bound);
		for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
			Object@ obj = objs[i];
			if(obj is null || obj is cargo || !obj.valid)
				continue;
			if(obj.isPlanet)
				add(obj.position, cast<Planet>(obj).OrbitSize + TOW_WELL_GAP);
			else if(obj.isStar || obj.isAsteroid || obj.isArtifact || obj.isOrbital || obj.isAnomaly || obj.isPickup)
				add(obj.position, obj.radius + TOW_SPACING);
		}
	}

	bool isFree(const vec3d& pos, double scale) {
		for(uint i = 0, cnt = positions.length; i < cnt; ++i) {
			if(flatDistance(pos, positions[i]) < distances[i] * scale - 0.01)
				return false;
		}
		return true;
	}
};

//Whether the point is on the path of a planet of the region.
Planet@ getPlanetOrbitAt(Region@ reg, const vec3d& pos) {
	double dist = flatDistance(pos, reg.position);
	Planet@ best;
	double bestGap = INFINITY;
	for(uint i = 0, cnt = reg.planetCount; i < cnt; ++i) {
		Planet@ pl = reg.planets[i];
		if(pl is null || !pl.valid)
			continue;
		double gap = abs(flatDistance(pl.position, reg.position) - dist) - pl.radius;
		if(gap < TOW_ORBIT_GAP && gap < bestGap) {
			bestGap = gap;
			@best = pl;
		}
	}
	return best;
}

//Planet whose gravity well contains the point.
Planet@ getPlanetWellAt(Region@ reg, const vec3d& pos) {
	Planet@ best;
	double bestDist = INFINITY;
	for(uint i = 0, cnt = reg.planetCount; i < cnt; ++i) {
		Planet@ pl = reg.planets[i];
		if(pl is null || !pl.valid)
			continue;
		double d = flatDistance(pl.position, pos);
		if(d < pl.OrbitSize + TOW_WELL_GAP && d < bestDist) {
			bestDist = d;
			@best = pl;
		}
	}
	return best;
}

//Find the free spot nearest to the planet (atPlanet) or nearest to the start angle on the planet's orbit.
bool findOrbitSpot(TowSpot@ spot, TowObstacles& obstacles, double start, double scale) {
	double radius = spot.orbitRadius;
	double own = spot.planet.OrbitSize + TOW_WELL_GAP;
	double first = 2.0 * asin(min(own / (2.0 * radius), 1.0));
	double side = start < 0 ? -1.0 : 1.0;
	double step = TOW_SPOT_STEP / radius;

	for(uint i = 0, cnt = uint(pi / step) + 1; i < cnt; ++i) {
		for(uint n = 0; n < 2; ++n) {
			double angle = spot.atPlanet ? side * (first + step * double(i)) : start + step * double(i);
			if(n == 1)
				angle = spot.atPlanet ? -angle : start - step * double(i);
			if(angle > pi)
				angle -= twopi;
			else if(angle < -pi)
				angle += twopi;
			//Small tolerance, because the first spot is exactly at this angle
			if(abs(angle) < first - 0.0001)
				continue;
			spot.angle = angle;
			if(obstacles.isFree(spot.position, scale))
				return true;
		}
	}
	spot.angle = side * first;
	return false;
}

//Find the free point nearest to dest in open space.
bool findOpenSpot(TowSpot@ spot, TowObstacles& obstacles, Region@ reg, const vec3d& dest) {
	for(double dist = 0; dist <= TOW_SPOT_RANGE; dist += TOW_SPOT_STEP) {
		uint cnt = max(uint(twopi * dist / TOW_SPOT_STEP), uint(1));
		for(uint i = 0; i < cnt; ++i) {
			double angle = twopi * double(i) / double(cnt);
			spot.point = dest + vec3d(cos(angle) * dist, 0, sin(angle) * dist);
			if(!obstacles.isFree(spot.point, 1.0))
				continue;
			if(reg !is null && getPlanetOrbitAt(reg, spot.point) !is null)
				continue;
			return true;
		}
	}
	spot.point = dest;
	return false;
}

//The drop point a player or an order asked for. If it is at a planet or on a planet's orbit,
//it moves with that planet, also while the order waits or the ship is on its way.
TowSpot@ makeTowAim(const vec3d& dest) {
	TowSpot aim;
	aim.point = dest;
	Region@ reg = getRegion(dest);
	if(reg is null)
		return aim;
	//Objects in a system orbit in its plane. A point above or below it would make the object
	//jump to the plane, and sideways, when the beam lets it go.
	aim.point.y = reg.position.y;
	@aim.planet = getPlanetWellAt(reg, dest);
	aim.atPlanet = aim.planet !is null;
	if(aim.planet is null)
		@aim.planet = getPlanetOrbitAt(reg, dest);
	if(aim.planet is null)
		return aim;
	aim.center = reg.position;
	//Too close to the center there is no orbit to use
	if(aim.orbitRadius < aim.planet.OrbitSize) {
		@aim.planet = null;
		aim.atPlanet = false;
		return aim;
	}
	aim.angle = flatAngle(aim.planet.position - aim.center, dest - aim.center);
	return aim;
}

//Choose and reserve the free spot for a cargo, as near as possible to the asked drop point.
TowSpot@ reserveTowSpot(Object@ cargo, const TowSpot@ aim) {
	TowSpot spot;
	spot = aim;

	TowObstacles obstacles;
	if(spot.planet !is null)
		obstacles.find(cargo, spot.center, spot.orbitRadius + 2.0 * TOW_SPACING);
	else
		obstacles.find(cargo, aim.point, TOW_SPOT_RANGE + 2.0 * TOW_SPACING);

	Lock lock(towSpotMutex);
	for(uint i = 0, cnt = towSpots.length; i < cnt; ++i)
		obstacles.add(towSpots[i].position, TOW_SPACING);
	if(spot.planet !is null) {
		//On a full orbit the objects are placed closer together
		if(!findOrbitSpot(spot, obstacles, aim.angle, 1.0) && !findOrbitSpot(spot, obstacles, aim.angle, 0.6))
			findOrbitSpot(spot, obstacles, aim.angle, 0.3);
	}
	else {
		findOpenSpot(spot, obstacles, getRegion(aim.point), aim.point);
	}
	towSpots.insertLast(spot);
	return spot;
}
