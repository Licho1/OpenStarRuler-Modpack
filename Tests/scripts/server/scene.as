// A controlled place for one test. The map, the guards of the systems and the orbits are different
// in every game, so a test that puts objects somewhere first makes sure that nothing is in the way.
import systems;

//Destroys all ships and stations in and around the system that the player does not own, for example
//Remnants. They would shoot at the objects of the test. Returns how many there were.
uint removeForeignForces(Region@ reg) {
	array<Object@>@ objs = findInBox(reg.position - vec3d(reg.radius * 1.5), reg.position + vec3d(reg.radius * 1.5));
	uint count = 0;
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		Object@ obj = objs[i];
		if((obj.isShip || obj.isOrbital) && obj.valid && obj.owner !is playerEmpire) {
			obj.destroy();
			++count;
		}
	}
	return count;
}

//Whether an object other than the given ones is at most this far from the point
bool isOccupied(const vec3d& point, double room, Object@ ignore = null, Object@ ignoreToo = null) {
	vec3d bound(room + 500.0);
	array<Object@>@ objs = findInBox(point - bound, point + bound);
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		Object@ obj = objs[i];
		if(obj is ignore || obj is ignoreToo || !obj.valid)
			continue;
		if(!obj.isPlanet && !obj.isStar && !obj.isAsteroid && !obj.isOrbital && !obj.isArtifact && !obj.isAnomaly && !obj.isPickup && !obj.isShip)
			continue;
		if(obj.position.distanceTo(point) < room + obj.radius)
			return true;
	}
	return false;
}

//A point in the plane of the system with nothing closer than 'room', if possible 'distance' from the
//star, otherwise further out or further in. The search starts on the other side of the star than
//'awayFrom'.
vec3d findFreePlace(Region@ reg, const vec3d& awayFrom, double distance, double room = 300.0) {
	vec3d dir = reg.position - awayFrom;
	dir.y = 0;
	dir = dir.length < 1.0 ? vec3d(1, 0, 0) : dir.normalized();
	double limit = reg.radius * 0.9;
	distance = min(distance, limit);
	array<double> distances;
	for(double d = distance; d <= limit; d += 100.0)
		distances.insertLast(d);
	for(double d = distance - 100.0; d > 300.0; d -= 100.0)
		distances.insertLast(d);
	for(uint n = 0; n < distances.length; ++n) {
		for(uint i = 0; i < 36; ++i) {
			double angle = double((i + 1) / 2) * (i % 2 == 0 ? twopi : -twopi) / 36.0;
			vec3d point = reg.position + quaterniond_fromAxisAngle(vec3d_up(), angle) * dir * distances[n];
			if(!isOccupied(point, room))
				return point;
		}
	}
	testFail("no place in " + reg.name + " with " + int(room) + " free around it, system radius " + int(reg.radius));
	return reg.position + dir * distance;
}
