import orders.Order;
import systems;
import regions.regions;
import tractor_tow;
import tow_territory;
import artifacts;
import orders.tow_spots;
import saving;

//Number of system jumps the tow order searches for cargo and for a destination.
const uint TOW_SEARCH_JUMPS = 6;
//Seconds between searches for new cargo in auto-collect mode.
const double TOW_SEARCH_INTERVAL = 10.0;
//Seconds between checks whether the cargo is still wanted and the destination is still right,
//in auto-collect mode.
const double TOW_RECHECK_INTERVAL = 3.0;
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
//If the cargo stops further than this from the drop spot (plus the ship's stopping distance),
//the ship goes back, at most this many times.
const double TOW_SETTLE_GAP = 10.0;
const uint TOW_SETTLE_TRIES = 3;
//Seconds after which a released object is stopped a second time.
const double TOW_DROP_RECHECK = 2.0;
//Auto-collect leaves an asteroid in an own system alone when it is this close to the
//surface of an own planet that can build mining bases.
const double TOW_PARKED_DIST = 300.0;
//While carrying, the ship gets a new move order when the drop spot has moved this far with its planet.
const double TOW_REAIM_DIST = 5.0;

//Order in which Auto-collect takes cargo: parts of the Revenant, other artifacts,
//asteroids without ore (they have resources), asteroids with ore.
const int TOW_PRIORITY_COUNT = 4;

int getTowPriority(Object@ obj) {
	if(obj.isArtifact) {
		auto@ type = getArtifactType(cast<Artifact>(obj).ArtifactType);
		if(type !is null && type.ident.startswith("Revenant"))
			return 0;
		return 1;
	}
	if(obj.cargoTypes == 0)
		return 2;
	return 3;
}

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

//Whether the asteroid is parked next to an own planet that can build mining bases,
//or on the orbit of that planet, where tow orders drop objects.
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
		if(abs(flatDistance(pl.position, reg.position) - flatDistance(obj.position, reg.position)) < 1.0)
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

//Highest labor income of the own planets that can build mining bases, or -1 without such a planet.
double getBestLabor(Empire@ owner) {
	double best = -1;
	for(uint i = 0, cnt = owner.planetCount; i < cnt; ++i) {
		Planet@ pl = owner.planetList[i];
		if(pl !is null && pl.valid && pl.owner is owner && pl.canBuildAsteroids)
			best = max(best, pl.laborIncome);
	}
	return best;
}

//Whether the region has an own planet that can build mining bases and has the given labor income.
bool hasLaborPlanet(Empire@ owner, Region@ reg, double labor) {
	for(uint i = 0, cnt = reg.planetCount; i < cnt; ++i) {
		Planet@ pl = reg.planets[i];
		if(pl !is null && pl.valid && pl.owner is owner && pl.canBuildAsteroids && pl.laborIncome >= labor - 0.001)
			return true;
	}
	return false;
}

//Whether Auto-collect takes cargo from the system. bestLabor is the result of getBestLabor;
//it only matters for asteroids in own systems.
bool isCollectRegion(Empire@ owner, Region@ reg, double bestLabor) {
	if(reg.ExploredMask & owner.mask == 0)
		return false;
	//Artifacts in our own systems are home already. Asteroids there are moved to the planet with
	//the most labor, unless they are already in that planet's system.
	if(reg.PlanetsMask & owner.mask != 0 && (bestLabor < 0 || hasLaborPlanet(owner, reg, bestLabor)))
		return false;
	//Leave systems of other empires alone, in peace and in war. In a war, manual towing works there.
	//In a system that we share with an enemy, the ship would be shot at.
	return getTerritoryOwner(owner, reg, false) is null && !hasHostilePlanets(owner, reg);
}

//Whether Auto-collect takes the object from the system, if isCollectRegion allows the system.
//Reservations and the strength of the ship are not checked here.
bool isCollectCargo(Empire@ owner, Object@ cand, Region@ reg) {
	if(!isTowCargo(cand) || cand.region !is reg)
		return false;
	if(reg.PlanetsMask & owner.mask != 0) {
		//The target is chosen once, when the asteroid is collected. Do not move
		//asteroids again that we delivered or that are parked at a builder planet.
		if(!cand.isAsteroid || isParkedAtBuilder(cand, owner))
			return false;
	}
	//Also leave objects where a tow order of the player has put them
	if(isDeliveredBy(cand, owner) || isDeliveredByOther(cand, owner))
		return false;
	if(!cand.isVisibleTo(owner) && !cand.isKnownTo(owner))
		return false;
	if(cand.isAsteroid && cast<Asteroid>(cand).getAvailableCount() == 0 && cand.cargoTypes == 0)
		return false;
	return true;
}

//Tows an object with the ship's tractor beam.
// - Tow: cargo and destination are given.
// - Collect: cargo is given, the destination is the nearest system with own planets.
// - Auto-collect: the order finds cargo and destination itself, again and again. On the way it
//   checks both again, because planets can get a new owner and other ships can take the cargo.
tidy class TowOrder : Order {
	Object@ cargo;
	vec3d dest;
	bool hasDest = false;
	bool autoMode = false;
	int moveId = -1;
	double nextActivate = 0;
	double nextSearch = 0;
	//Set when the cargo or the drop point changes, so clients get the new order data.
	bool descDelta = false;
	//Game time until which the ship waits at the destination for the cargo to stop (not saved).
	double settleUntil = 0;
	//How often the ship has gone back because the cargo stopped too far from the drop spot (not saved).
	uint settleTries = 0;
	//Object released at the destination that still has to be stopped, and when (not saved).
	Object@ dropped;
	double dropTime = 0;
	//Whether the released object was stopped once already.
	bool dropStopped = false;
	//The asked drop point; it moves with the planet it is at (not saved, set again after load).
	TowSpot@ aim;
	//Where the held cargo will be dropped, and the spot of the released object (not saved,
	//chosen again after load).
	TowSpot@ spot;
	TowSpot@ droppedSpot;
	//Offset of the held cargo from the ship (not saved, measured again after load).
	vec3d cargoOffset;
	bool hasCargoOffset = false;
	//Auto-collect: planet the destination was chosen for (not saved, chosen again after load).
	Planet@ destPlanet;
	//Auto-collect: when the cargo and the destination are checked again (not saved).
	double nextCheck = 0;
	//Whether the beam has held the cargo already (not saved).
	bool taken = false;

	TowOrder(Object@ cargo, vec3d dest, bool hasDest, bool autoMode) {
		@this.cargo = cargo;
		this.dest = dest;
		this.hasDest = hasDest;
		this.autoMode = autoMode;
		reserveTow(cargo);
		updateAim();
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
		//Both order types are saved as OT_Tow; autoMode tells them apart
		uint8 tp = OT_Tow;
		msg << tp;
		msg << cargo;
		msg << currentDest;
		msg << hasDest;
		msg << autoMode;
	}

	void destroy() override {
		unreserveTow(cargo);
		freeTowSpot(spot);
		freeTowSpot(droppedSpot);
	}

	//Find the planet that the drop point belongs to. Called again when all objects are loaded.
	void updateAim() {
		@aim = hasDest ? makeTowAim(dest) : null;
		descDelta = true;
	}

	//The drop point now. Planets move while the order waits or the ship is on its way.
	vec3d get_currentDest() {
		if(spot !is null)
			return spot.position;
		if(aim !is null)
			return aim.position;
		return dest;
	}

	OrderType get_type() {
		return autoMode ? OT_AutoCollect : OT_Tow;
	}

	void writeDesc(const Object& obj, Message& msg) override {
		Order::writeDesc(obj, msg);
		writeOrderTarget(msg, cargo);
	}

	//Change the drop point of an order that is waiting or running.
	void setDest(const vec3d& point) {
		freeTowSpot(spot);
		@spot = null;
		dest = point;
		hasDest = true;
		settleUntil = 0;
		moveId = -1;
		updateAim();
	}

	//Stop the current work of an auto-collect order, because the player gave the ship a tow order
	//for nextCargo. Returns an order that finishes the delivery of the object the ship holds, if any.
	TowOrder@ interrupt(Object& obj, Object@ nextCargo) {
		TowOrder@ delivery;
		Object@ current = cargo;
		vec3d point = currentDest;
		bool disabled = false;
		bool holds = prev is null && current !is null && hasDest
			&& getTractorHeld(obj, getTractorAbilityId(obj), disabled) is current;

		freeTowSpot(spot);
		@spot = null;
		setCargo(null);
		hasDest = false;
		settleUntil = 0;
		hasCargoOffset = false;
		updateAim();
		stopMove(obj);

		if(holds && current !is nextCargo)
			@delivery = TowOrder(current, point, true, false);
		return delivery;
	}

	//The next order has to stop an object this order has just released, and must not use the beam too early.
	void passRelease(TowOrder@ other) {
		@other.dropped = dropped;
		@other.droppedSpot = droppedSpot;
		other.dropTime = dropTime;
		other.dropStopped = dropStopped;
		other.nextActivate = nextActivate;
		@dropped = null;
		@droppedSpot = null;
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
			return currentDest;
		return cargo.position;
	}

	void setCargo(Object@ obj) {
		if(obj is cargo)
			return;
		unreserveTow(cargo);
		@cargo = obj;
		reserveTow(cargo);
		descDelta = true;
		taken = false;
		nextCheck = gameTime + TOW_RECHECK_INTERVAL;
	}

	//After release the tractor beam puts the object back on its standard orbit around the star.
	//An object next to a planet gets exactly the orbit of that planet, so both keep their distance.
	//In open space artifacts like comets would fly away from the drop point, so they are taken off the orbit.
	void settleDropped() {
		if(dropped !is null && dropped.valid) {
			bool onOrbit = droppedSpot !is null && droppedSpot.planet !is null && dropped.hasOrbit;
			if(onOrbit && droppedSpot.planet.inOrbit) {
				dropped.orbitAround(droppedSpot.center, droppedSpot.orbitRadius);
			}
			else {
				if((dropped.isArtifact || onOrbit) && dropped.hasOrbit && dropped.inOrbit)
					dropped.stopOrbit();
				stopCargo(dropped);
			}
		}
		//The beam puts the object on its standard orbit with a delayed call, which can come later than this.
		//Do it once more after a moment.
		if(!dropStopped) {
			dropStopped = true;
			dropTime = gameTime + TOW_DROP_RECHECK;
			return;
		}
		@dropped = null;
		freeTowSpot(droppedSpot);
		@droppedSpot = null;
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
		if(held !is null)
			nextActivate = gameTime + TOW_ACTIVATE_DELAY;
		settleUntil = 0;
		settleTries = 0;
		hasCargoOffset = false;
		freeTowSpot(spot);
		@spot = null;
		setCargo(null);
		if(autoMode)
			hasDest = false;
		stopMove(obj);
	}

	//Drop the cargo that the beam holds, and stop it when the beam has let it go.
	void dropCargo(Object& obj, int ablId, Object@ held) {
		Object@ released = cargo;
		release(obj, ablId, held);
		stopCargo(released);
		@dropped = released;
		dropStopped = false;
		dropTime = gameTime + TOW_ACTIVATE_DELAY;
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
			if(dropped !is null)
				return OS_BLOCKING;
			if(!autoMode && cargo is null)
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
			if(!chooseDestination(obj)) {
				release(obj, ablId, held);
				if(!autoMode)
					return OS_COMPLETED;
				return OS_BLOCKING;
			}
		}

		if(gameTime < nextActivate)
			return OS_BLOCKING;

		if(held is cargo)
			taken = true;
		//After a load, first wait until the empire sees its surroundings again
		if(nextCheck <= 0)
			nextCheck = gameTime + TOW_RECHECK_INTERVAL;
		if(autoMode && gameTime >= nextCheck && !recheckWork(obj, ablId, held))
			return OS_BLOCKING;
		//In peace the ship cannot take objects of another empire. The system or the asteroid can get
		//a new owner, or a war can end, while the ship is on its way.
		if(!autoMode && held !is cargo && getTowBlocker(obj.owner, cargo) !is null) {
			release(obj, ablId, held);
			return OS_COMPLETED;
		}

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
			//The drop spot is chosen when the cargo is on the beam. A spot near a planet moves with it.
			if(spot is null) {
				if(aim is null)
					updateAim();
				@spot = reserveTowSpot(cargo, aim);
				dest = spot.position;
				descDelta = true;
				moveId = -1;
			}
			else if(settleUntil <= 0 && spot.position.distanceToSQ(dest) > TOW_REAIM_DIST * TOW_REAIM_DIST) {
				dest = spot.position;
				moveId = -1;
				descDelta = true;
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
				if(settleTries < TOW_SETTLE_TRIES && cargo.position.distanceTo(dest) > arriveDist + TOW_SETTLE_GAP) {
					//A fast ship can slide past the spot while it brakes, and the cargo can hang at
					//another offset than measured when the beam took it. Measure again and go back.
					settleTries += 1;
					settleUntil = 0;
					moveId = -1;
					hasCargoOffset = false;
					return OS_BLOCKING;
				}
				markTowDelivered(cargo, obj.owner);
				//Keep the spot reserved until the released object is on its orbit
				@droppedSpot = spot;
				@spot = null;
				dropCargo(obj, ablId, held);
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
		if(autoMode && !recheckWork(obj, ablId, held))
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
		int startSys = getSystemIndex(obj.position, obj.region);
		if(startSys < 0)
			return false;

		array<array<int>> rings;
		visitRings(startSys, rings);

		double bestLabor = getBestLabor(owner);

		//The most wanted kind of cargo wins, then the nearer ring of systems, then the nearer object
		Object@ best;
		int bestPriority = TOW_PRIORITY_COUNT;
		double bestDist = INFINITY;
		for(uint r = 0, rcnt = rings.length; r < rcnt; ++r) {
			for(uint i = 0, cnt = rings[r].length; i < cnt; ++i) {
				auto@ sys = getSystem(rings[r][i]);
				if(sys is null)
					continue;
				Region@ reg = sys.object;
				if(!isCollectRegion(owner, reg, bestLabor))
					continue;

				array<Object@>@ objs = findInBox(reg.position - vec3d(reg.radius), reg.position + vec3d(reg.radius));
				for(uint n = 0, ncnt = objs.length; n < ncnt; ++n) {
					Object@ cand = objs[n];
					if(isTowReserved(cand) || !isCollectCargo(owner, cand, reg))
						continue;
					if(getTowAccel(obj, getTowCargoMass(cand)) < TOW_MIN_ACCEL)
						continue;
					int priority = getTowPriority(cand);
					if(priority > bestPriority)
						continue;
					double d = cand.position.distanceToSQ(obj.position);
					if(priority < bestPriority || d < bestDist) {
						bestPriority = priority;
						bestDist = d;
						@best = cand;
					}
				}
			}
			//Nothing in a further ring can be better than the best kind
			if(best !is null && bestPriority == 0)
				break;
			//Within one kind, a nearer ring wins: only a better kind is taken from further rings
			bestDist = best !is null ? -1.0 : INFINITY;
		}
		if(best is null)
			return false;
		setCargo(best);
		hasDest = false;
		return true;
	}

	//Whether the cargo that the beam does not hold is still worth the way.
	bool isStillWanted(Empire@ owner) {
		Region@ reg = cargo.region;
		if(taken) {
			//The beam has lost the cargo on the way to the destination, so it can be anywhere,
			//also between two systems. Go back for it, unless someone else has brought it home
			//or it lies in a system of another empire.
			return !isDeliveredBy(cargo, owner) && !isDeliveredByOther(cargo, owner)
				&& getTerritoryOwner(owner, reg, false) is null && (reg is null || !hasHostilePlanets(owner, reg));
		}
		if(reg is null)
			return false;
		return isCollectRegion(owner, reg, cargo.isAsteroid ? getBestLabor(owner) : -1.0)
			&& isCollectCargo(owner, cargo, reg);
	}

	//Whether cargo that was already picked up has to go somewhere else: the destination system has
	//no own planet any more, or an artifact is in another system that has one now.
	bool needsNewDestination(Empire@ owner) {
		Region@ destReg = getRegion(currentDest);
		if(destReg is null || destReg.PlanetsMask & owner.mask == 0)
			return true;
		Region@ reg = cargo.region;
		return cargo.isArtifact && reg !is null && reg !is destReg && reg.PlanetsMask & owner.mask != 0;
	}

	//Auto-collect: check the cargo and the destination again.
	//Returns false if the order has let the cargo go.
	bool recheckWork(Object& obj, int ablId, Object@ held) {
		nextCheck = gameTime + TOW_RECHECK_INTERVAL;
		if(held !is cargo && !isStillWanted(obj.owner)) {
			release(obj, ablId, held);
			nextSearch = 0;
			return false;
		}
		//The destination of an asteroid stays the same after it was picked up, also when another
		//planet gets more labor.
		if(taken && !needsNewDestination(obj.owner))
			return true;
		if(chooseDestination(obj))
			return true;
		if(held is cargo)
			dropCargo(obj, ablId, held);
		else
			release(obj, ablId, held);
		return false;
	}

	//Set the drop point for the cargo. An order that already goes to the right planet keeps its drop point.
	bool chooseDestination(Object& obj) {
		Planet@ pl = findDestination(obj);
		if(pl is null)
			return false;
		if(hasDest && pl is destPlanet)
			return true;
		@destPlanet = pl;
		settleTries = 0;
		setDest(getTowDropPoint(pl, cargo.position));
		return true;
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

	//Find the own planet that the cargo is brought to.
	//Asteroids go to the own planet with the highest labor income that can build mining
	//bases, because labor (and the ore it uses) is collected there.
	//Artifacts, and asteroids when no planet can build, go to the nearest own planet.
	Planet@ findDestination(Object& obj) {
		if(cargo is null)
			return null;
		uint mask = obj.owner.mask;
		int startSys = getSystemIndex(cargo.position, cargo.region);
		if(startSys < 0)
			return null;

		array<array<int>> rings;
		visitRings(startSys, rings);

		if(cargo.isAsteroid) {
			Planet@ labor = findLaborPlanet(obj.owner, cargo.position);
			if(labor !is null)
				return labor;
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

		return bestBuild !is null ? bestBuild : bestAny;
	}
};
