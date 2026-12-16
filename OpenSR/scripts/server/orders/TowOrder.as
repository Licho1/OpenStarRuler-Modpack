import orders.Order;
import systems;
import regions.regions;
import tractor_tow;
import saving;

//Number of system jumps the tow order searches for cargo and for a destination.
const uint TOW_SEARCH_JUMPS = 6;
//Seconds between searches for new cargo in auto-collect mode.
const double TOW_SEARCH_INTERVAL = 10.0;
//Seconds to wait after a tractor beam activation before the order checks the beam again.
//The activation is asynchronous; activating twice on the same object would release it.
const double TOW_ACTIVATE_DELAY = 1.0;
//The beam is engaged only when the ship moves slower than this relative to the cargo.
const double TOW_ENGAGE_SPEED = 1.0;
//While carrying, the ship waits when the cargo is further away than this.
//The tractor beam itself drops objects further than 200.
const double TOW_MAX_LAG = 160.0;
//Longest time the ship waits at the destination for the cargo to stop before it releases it.
const double TOW_SETTLE_TIME = 20.0;
//Auto-collect leaves an asteroid in an own system alone when it is this close to the
//surface of an own planet that can build mining bases.
const double TOW_PARKED_DIST = 300.0;

//IDs of objects that a tow order currently works on.
//Auto-collect skips them, so two ships do not go for the same object.
set_int towReserved;

void reserveTow(Object@ obj) {
	if(obj !is null)
		towReserved.insert(obj.id);
}

void unreserveTow(Object@ obj) {
	if(obj !is null)
		towReserved.erase(obj.id);
}

bool isTowReserved(Object@ obj) {
	return obj !is null && towReserved.contains(obj.id);
}

//Empire index that last delivered an object with a tow order, by object id (not saved).
//Auto-collect does not take an object that another empire delivered into its own system,
//so two empires do not take the same object from each other again and again.
//Manual towing can still take it.
dictionary towDelivered;

void markTowDelivered(Object@ obj, Empire@ emp) {
	if(obj !is null && emp !is null)
		towDelivered.set(toString(obj.id), int(emp.index));
}

bool isDeliveredBy(Object@ obj, Empire@ emp) {
	int index = -1;
	return obj !is null && towDelivered.get(toString(obj.id), index) && index == int(emp.index);
}

//Whether the asteroid is parked next to an own planet that can build mining bases.
bool isParkedAtBuilder(Object@ obj, Empire@ owner) {
	Region@ reg = obj.region;
	if(reg is null)
		return false;
	for(uint n = 0, cnt = reg.planetCount; n < cnt; ++n) {
		Planet@ pl = reg.planets[n];
		if(pl is null || pl.owner !is owner || !pl.canBuildAsteroids)
			continue;
		if(pl.position.distanceTo(obj.position) < pl.radius + TOW_PARKED_DIST)
			return true;
	}
	return false;
}

bool isDeliveredByOther(Object@ obj, Empire@ emp) {
	int index = -1;
	if(obj is null || !towDelivered.get(toString(obj.id), index))
		return false;
	if(index == int(emp.index))
		return false;
	Empire@ other = getEmpire(uint(index));
	Region@ reg = obj.region;
	if(other is null || reg is null)
		return false;
	return reg.PlanetsMask & other.mask != 0;
}

//Whether an empire that is hostile to the owner has planets in the region.
bool hasHostilePlanets(Empire@ owner, Region@ reg) {
	uint others = reg.PlanetsMask & ~owner.mask;
	if(others == 0)
		return false;
	for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
		Empire@ other = getEmpire(i);
		if(other is owner || other.mask & others == 0)
			continue;
		if(owner.isHostile(other))
			return true;
	}
	return false;
}

//Tows an object with the ship's tractor beam.
// - Tow: cargo and destination are given.
// - Collect: cargo is given, the destination is the nearest system with own planets.
// - Auto-collect: the order finds cargo and destination itself, again and again.
tidy class TowOrder : Order {
	Object@ cargo;
	vec3d dest;
	bool hasDest = false;
	bool autoMode = false;
	int moveId = -1;
	double nextActivate = 0;
	double nextSearch = 0;
	//Game time until which the ship waits at the destination for the cargo to stop (not saved).
	double settleUntil = 0;
	//Object released at the destination that still has to be stopped, and when (not saved).
	Object@ dropped;
	double dropTime = 0;
	//Offset of the held cargo from the ship (not saved, measured again after load).
	vec3d cargoOffset;
	bool hasCargoOffset = false;

	TowOrder(Object@ cargo, vec3d dest, bool hasDest, bool autoMode) {
		@this.cargo = cargo;
		this.dest = dest;
		this.hasDest = hasDest;
		this.autoMode = autoMode;
		reserveTow(cargo);
	}

	TowOrder(SaveFile& msg) {
		Order::load(msg);
		msg >> cargo;
		msg >> dest;
		msg >> hasDest;
		msg >> autoMode;
		reserveTow(cargo);
	}

	void save(SaveFile& msg) {
		Order::save(msg);
		msg << cargo;
		msg << dest;
		msg << hasDest;
		msg << autoMode;
	}

	void destroy() override {
		unreserveTow(cargo);
	}

	OrderType get_type() {
		return OT_Tow;
	}

	string get_name() {
		if(autoMode)
			return "Auto-collecting";
		if(cargo !is null)
			return "Towing " + cargo.name;
		return "Towing";
	}

	bool get_hasMovement() {
		return cargo !is null;
	}

	vec3d getMoveDestination(const Object& obj) {
		if(cargo is null)
			return obj.position;
		if(hasDest)
			return dest;
		return cargo.position;
	}

	void setCargo(Object@ obj) {
		if(obj is cargo)
			return;
		unreserveTow(cargo);
		@cargo = obj;
		reserveTow(cargo);
	}

	//After release the tractor beam puts the object back on its standard orbit around the star.
	//Artifacts like comets then fly away from the drop point, so take them off the orbit.
	void settleDropped() {
		if(dropped !is null && dropped.valid) {
			if(dropped.isArtifact && dropped.hasOrbit && dropped.inOrbit)
				dropped.stopOrbit();
			stopCargo(dropped);
		}
		@dropped = null;
	}

	//Remove the momentum of a released object, so it stays where it was dropped.
	void stopCargo(Object@ dropped) {
		if(dropped is null || !dropped.valid)
			return;
		dropped.velocity = vec3d();
		dropped.acceleration = vec3d();
	}

	void stopMove(Object& obj) {
		if(moveId != -1) {
			moveId = -1;
			obj.stopMoving(false, false);
		}
	}

	//Drop the cargo if the beam holds it, and forget it.
	void release(Object& obj, int ablId, Object@ held) {
		if(cargo !is null && cargo.valid && held is cargo && ablId != -1)
			obj.activateAbilityFor(obj.owner, ablId, cargo);
		nextActivate = gameTime + TOW_ACTIVATE_DELAY;
		settleUntil = 0;
		hasCargoOffset = false;
		setCargo(null);
		if(autoMode)
			hasDest = false;
		stopMove(obj);
	}

	bool cargoStillValid(Object& obj) {
		if(cargo is null || !cargo.valid)
			return false;
		if(autoMode)
			return isTowCargo(cargo);
		return true;
	}

	OrderStatus tick(Object& obj, double time) {
		if(!obj.hasMover || !obj.hasAbilities || obj.owner is null || !obj.owner.valid)
			return OS_COMPLETED;

		int ablId = getTractorAbilityId(obj);
		if(ablId == -1)
			return OS_COMPLETED;

		bool disabled = false;
		Object@ held = getTractorHeld(obj, ablId, disabled);
		if(disabled)
			return OS_BLOCKING;

		if(dropped !is null) {
			//Wait until the beam has let the dropped object go, then stop it
			if(gameTime < dropTime || (held is dropped && gameTime < dropTime + TOW_SETTLE_TIME))
				return OS_BLOCKING;
			settleDropped();
			if(!autoMode)
				return OS_COMPLETED;
		}

		if(cargo !is null && !cargoStillValid(obj)) {
			release(obj, ablId, held);
			if(!autoMode)
				return OS_COMPLETED;
		}

		if(cargo is null) {
			if(!autoMode)
				return OS_COMPLETED;
			if(gameTime < nextSearch || gameTime < nextActivate)
				return OS_BLOCKING;
			nextSearch = gameTime + TOW_SEARCH_INTERVAL;
			if(!findWork(obj))
				return OS_BLOCKING;
		}

		if(!hasDest) {
			if(!findDestination(obj)) {
				release(obj, ablId, held);
				if(!autoMode)
					return OS_COMPLETED;
				return OS_BLOCKING;
			}
		}

		if(gameTime < nextActivate)
			return OS_BLOCKING;

		if(held is cargo) {
			//Carry the cargo to the destination
			if(cargo.position.distanceTo(obj.position) > TOW_MAX_LAG) {
				//The cargo falls behind; wait so the beam does not lose it
				stopMove(obj);
				return OS_BLOCKING;
			}
			//The beam keeps the cargo at a fixed offset from the ship.
			//Move the ship so that the cargo, not the ship, ends at the destination.
			if(!hasCargoOffset) {
				cargoOffset = cargo.position - obj.position;
				hasCargoOffset = true;
			}
			vec3d shipDest = dest - cargoOffset;
			double arriveDist = obj.radius + 10.0;
			bool arrived = settleUntil > 0 || obj.position.distanceToSQ(shipDest) <= arriveDist * arriveDist;
			if(!arrived)
				arrived = obj.moveTo(shipDest, moveId, enterOrbit=false);
			if(arrived) {
				//Stop the ship and wait until the cargo stops too, so it does not drift on after release
				stopMove(obj);
				if(settleUntil <= 0)
					settleUntil = gameTime + TOW_SETTLE_TIME;
				if(gameTime < settleUntil
						&& (obj.velocity.length > TOW_ENGAGE_SPEED || cargo.velocity.length > TOW_ENGAGE_SPEED))
					return OS_BLOCKING;
				Object@ released = cargo;
				markTowDelivered(released, obj.owner);
				release(obj, ablId, held);
				stopCargo(released);
				//Stop the cargo again once the beam has let it go
				@dropped = released;
				dropTime = gameTime + TOW_ACTIVATE_DELAY;
			}
			return OS_BLOCKING;
		}

		//Drop anything else the beam holds before going for the cargo
		if(held !is null) {
			stopMove(obj);
			obj.activateAbilityFor(obj.owner, ablId, held);
			nextActivate = gameTime + TOW_ACTIVATE_DELAY;
			return OS_BLOCKING;
		}

		//Go to the cargo, stop next to it, then take it
		double range = obj.getAbilityRange(ablId, cargo);
		if(range == INFINITY || range <= 0)
			range = 100.0;
		range += obj.radius + cargo.radius;
		double distSQ = obj.position.distanceToSQ(cargo.position);
		bool arrived = false;
		if(distSQ > range * range * 0.8 * 0.8)
			arrived = obj.moveTo(cargo, moveId, range * 0.6, enterOrbit=false);
		if(distSQ > range * range)
			return OS_BLOCKING;
		//Do not engage while moving, or the beam pushes the cargo away
		double relSpeed = (obj.velocity - cargo.velocity).length;
		if(!arrived && relSpeed > TOW_ENGAGE_SPEED) {
			if(distSQ <= range * range * 0.8 * 0.8)
				stopMove(obj);
			return OS_BLOCKING;
		}
		if(obj.inFTL || obj.isAbilityOnCooldown(ablId))
			return OS_BLOCKING;
		stopMove(obj);
		if(relSpeed > TOW_ENGAGE_SPEED)
			return OS_BLOCKING;
		obj.activateAbilityFor(obj.owner, ablId, cargo);
		nextActivate = gameTime + TOW_ACTIVATE_DELAY;
		return OS_BLOCKING;
	}

	//Systems in rings of jumps around a start system, nearest ring first.
	void visitRings(uint startSys, array<array<int>>& rings) {
		set_int seen;
		array<int> edge;
		edge.insertLast(startSys);
		seen.insert(startSys);
		rings.insertLast(edge);
		for(uint jump = 0; jump < TOW_SEARCH_JUMPS; ++jump) {
			array<int> next;
			for(uint i = 0, cnt = edge.length; i < cnt; ++i) {
				auto@ sys = getSystem(edge[i]);
				if(sys is null)
					continue;
				for(uint j = 0, jcnt = sys.adjacent.length; j < jcnt; ++j) {
					int other = sys.adjacent[j];
					if(seen.contains(other))
						continue;
					seen.insert(other);
					next.insertLast(other);
				}
			}
			if(next.length == 0)
				break;
			rings.insertLast(next);
			edge = next;
		}
	}

	int getSystemIndex(const vec3d& pos, Region@ reg) {
		if(reg is null)
			@reg = findNearestRegion(pos);
		if(reg is null)
			return -1;
		return reg.SystemId;
	}

	//Auto-collect: find the nearest free asteroid or artifact outside our systems.
	bool findWork(Object& obj) {
		Empire@ owner = obj.owner;
		uint mask = owner.mask;
		int startSys = getSystemIndex(obj.position, obj.region);
		if(startSys < 0)
			return false;

		array<array<int>> rings;
		visitRings(startSys, rings);

		//Asteroids in our own systems are also moved, to the planet with the most labor,
		//unless they are already in that planet's system.
		Planet@ labor = findLaborPlanet(owner, obj.position);
		Region@ laborRegion = labor !is null ? labor.region : null;

		for(uint r = 0, rcnt = rings.length; r < rcnt; ++r) {
			Object@ best;
			double bestDist = INFINITY;
			for(uint i = 0, cnt = rings[r].length; i < cnt; ++i) {
				auto@ sys = getSystem(rings[r][i]);
				if(sys is null)
					continue;
				Region@ reg = sys.object;
				if(reg.ExploredMask & mask == 0)
					continue;
				//Artifacts in our own systems are home already; asteroids only in the labor planet's system.
				bool ownSystem = reg.PlanetsMask & mask != 0;
				if(ownSystem && (laborRegion is null || reg is laborRegion))
					continue;
				//Do not go into systems of empires we are at war with.
				//Manual towing still works there.
				if(hasHostilePlanets(owner, reg))
					continue;

				array<Object@>@ objs = findInBox(reg.position - vec3d(reg.radius), reg.position + vec3d(reg.radius));
				for(uint n = 0, ncnt = objs.length; n < ncnt; ++n) {
					Object@ cand = objs[n];
					if(!isTowCargo(cand))
						continue;
					if(ownSystem) {
						//The target is chosen once, when the asteroid is collected. Do not move
						//asteroids again that we delivered or that are parked at a builder planet.
						if(!cand.isAsteroid || isDeliveredBy(cand, owner) || isParkedAtBuilder(cand, owner))
							continue;
					}
					if(cand.region !is reg)
						continue;
					if(isTowReserved(cand))
						continue;
					if(isDeliveredByOther(cand, owner))
						continue;
					if(!cand.isVisibleTo(owner) && !cand.isKnownTo(owner))
						continue;
					if(cand.isAsteroid && cast<Asteroid>(cand).getAvailableCount() == 0 && cand.cargoTypes == 0)
						continue;
					if(getTowAccel(obj, getTowCargoMass(cand)) < TOW_MIN_ACCEL)
						continue;
					double d = cand.position.distanceToSQ(obj.position);
					if(d < bestDist) {
						bestDist = d;
						@best = cand;
					}
				}
			}
			if(best !is null) {
				setCargo(best);
				hasDest = false;
				return true;
			}
		}
		return false;
	}

	//Own planet with the highest labor income that can build mining bases.
	//With equal labor the planet nearer to the given point wins.
	Planet@ findLaborPlanet(Empire@ owner, const vec3d& near) {
		Planet@ best;
		double bestLabor = -1, bestDist = INFINITY;
		for(uint i = 0, cnt = owner.planetCount; i < cnt; ++i) {
			Planet@ pl = owner.planetList[i];
			if(pl is null || !pl.valid || pl.owner !is owner || !pl.canBuildAsteroids)
				continue;
			double labor = pl.laborIncome;
			double d = pl.position.distanceToSQ(near);
			if(labor > bestLabor + 0.001 || (abs(labor - bestLabor) <= 0.001 && d < bestDist)) {
				bestLabor = labor;
				bestDist = d;
				@best = pl;
			}
		}
		return best;
	}

	//Find the drop point for the cargo.
	//Asteroids go to the own planet with the highest labor income that can build mining
	//bases, because labor (and the ore it uses) is collected there.
	//Artifacts, and asteroids when no planet can build, go to the nearest own planet.
	bool findDestination(Object& obj) {
		if(cargo is null)
			return false;
		uint mask = obj.owner.mask;
		int startSys = getSystemIndex(cargo.position, cargo.region);
		if(startSys < 0)
			return false;

		array<array<int>> rings;
		visitRings(startSys, rings);

		if(cargo.isAsteroid) {
			Planet@ labor = findLaborPlanet(obj.owner, cargo.position);
			if(labor !is null) {
				dest = getTowDropPoint(labor, cargo.position);
				hasDest = true;
				return true;
			}
		}
		bool wantConstruction = false;
		Planet@ bestAny;
		Planet@ bestBuild;
		for(uint r = 0, rcnt = rings.length; r < rcnt; ++r) {
			Planet@ ringAny;
			Planet@ ringBuild;
			double anyDist = INFINITY, buildDist = INFINITY;
			for(uint i = 0, cnt = rings[r].length; i < cnt; ++i) {
				auto@ sys = getSystem(rings[r][i]);
				if(sys is null)
					continue;
				Region@ reg = sys.object;
				if(reg.PlanetsMask & mask == 0)
					continue;
				for(uint n = 0, ncnt = reg.planetCount; n < ncnt; ++n) {
					Planet@ pl = reg.planets[n];
					if(pl is null || !pl.valid || pl.owner !is obj.owner)
						continue;
					double d = pl.position.distanceToSQ(cargo.position);
					if(d < anyDist) {
						anyDist = d;
						@ringAny = pl;
					}
					if(wantConstruction && pl.canBuildAsteroids && d < buildDist) {
						buildDist = d;
						@ringBuild = pl;
					}
				}
			}
			if(bestAny is null)
				@bestAny = ringAny;
			if(ringBuild !is null) {
				@bestBuild = ringBuild;
				break;
			}
			if(!wantConstruction && bestAny !is null)
				break;
		}

		Planet@ best = bestBuild !is null ? bestBuild : bestAny;
		if(best is null)
			return false;
		dest = getTowDropPoint(best, cargo.position);
		hasDest = true;
		return true;
	}
};
