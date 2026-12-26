import orders.Order;
import systems;
import regions.regions;
import ftl;
from empire import Creeps;

//A system is guarded when it has an armed hostile ship or a hostile station
//(creeps or enemy empires) that the empire sees now or has seen before.
//Seen before is what the galaxy map shows as the last known position (for
//example Remnant fleets), so the scout does not fly back blindly into them.
//Anomalies in a guarded system are not scanned.
//This runs inside the ship's order tick, so it must not call region
//methods that return data (Region::findEnemy throws there). It uses
//findInBox and safe object methods only.
bool isSystemGuarded(Region@ reg, Empire& emp) {
	return findGuard(reg, emp) !is null;
}

//The first guard found in the system, or null when the system is not guarded.
Object@ findGuard(Region@ reg, Empire& emp) {
	if(reg is null)
		return null;
	uint hostile = emp.hostileMask | Creeps.mask;
	array<Object@>@ objs = findInBox(reg.position - vec3d(reg.OuterRadius), reg.position + vec3d(reg.OuterRadius), hostile);
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		Object@ other = objs[i];
		if(!other.valid || other.region !is reg)
			continue;
		if(!other.isVisibleTo(emp) && !other.isKnownTo(emp))
			continue;
		if(isGuard(other, hostile))
			return other;
	}
	return null;
}

//Whether the object is dangerous for a scout: a station or an armed ship of an
//empire in the mask.
bool isGuard(Object& other, uint hostile) {
	Empire@ owner = other.owner;
	if(owner is null || owner.mask & hostile == 0)
		return false;
	if(other.isOrbital)
		return true;
	if(other.isShip) {
		//A fleet leader with real strength, or any armed ship. Support ships
		//have no leader AI, but they still guard after their flagship is gone.
		if(other.hasLeaderAI && other.getFleetStrength() >= 100.0)
			return true;
		if(cast<Ship>(other).MaxDPS > 0.0)
			return true;
	}
	return false;
}

//The engine looks for objects in sight range only about every two seconds. With the short
//sight range in a foggy system, Remnants can destroy the ship before that, and the
//empire would not know why. This does the same check at once for guards.
void spotGuards(Object& obj) {
	Empire@ emp = obj.owner;
	uint hostile = emp.hostileMask | Creeps.mask;
	double sight = obj.sightRange;
	array<Object@>@ objs = findInBox(obj.position - vec3d(sight), obj.position + vec3d(sight), hostile);
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		Object@ other = objs[i];
		if(!other.valid || other.isVisibleTo(emp))
			continue;
		double dist = obj.position.distanceTo(other.position) - other.radius;
		if(dist < sight && dist < other.seeableRange && isGuard(other, hostile))
			other.donatedVision |= emp.mask;
	}
}

//A foggy system (for example a nebula) gives no vision over the whole system to an
//empire that has ships there. Its objects are seen only from close by, so a scout has
//to fly through it. The map generator sets this with the NoRegionVision() hook.
bool isFoggySystem(Region& reg) {
	auto@ sys = getSystem(reg);
	return sys !is null && !sys.donateVision;
}

//Remnants shoot further than a scout sees in a foggy system. The player sees that a ship is
//hit or lost there, but not by whom. The system is dangerous from then on, and no scout
//searches it or scans there. This ends when the empire has seen a guard in the system:
//then the scouts stay away only as long as the empire knows a guard there.
bool isDangerous(Region& reg, Empire& emp) {
	bool marked = reg.FogDangerMask.value & emp.mask != 0;
	if(isSystemGuarded(reg, emp)) {
		if(marked)
			reg.FogDangerMask &= ~emp.mask;
		return true;
	}
	return marked;
}

//Anomalies in a system. Region::getAnomalies() is not reliable when it is called
//from a ship's order tick (tests saw an empty list while anomalyCount > 0),
//so this uses findInBox.
array<Anomaly@>@ regionAnomalies(Region& reg) {
	array<Anomaly@> result;
	array<Object@>@ objs = findInBox(reg.position - vec3d(reg.OuterRadius), reg.position + vec3d(reg.OuterRadius), 0);
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		Object@ obj = objs[i];
		if(obj.type != OT_Anomaly || !obj.valid || obj.region !is reg)
			continue;
		Anomaly@ anom = cast<Anomaly>(obj);
		if(anom !is null)
			result.insertLast(anom);
	}
	return result;
}

bool isAnomalyScannable(Anomaly& anom, Empire& emp) {
	if(!anom.valid)
		return false;
	if(anom.getEmpireProgress(emp) >= 1.f)
		return false;
	if(!anom.isVisibleTo(emp) && !anom.isKnownTo(emp))
		return false;
	return true;
}

//Game seconds an anomaly is skipped after it was found guarded the first time.
const double SKIP_TIME_MIN = 60.0;
//Longest skip after it was found guarded many times.
const double SKIP_TIME_MAX = 600.0;
//Game seconds between two searches for a new target while the ship has nothing to do
//or sweeps a foggy system.
const double SEARCH_INTERVAL = 10.0;
//A system that another scout has claimed for longer than this is no longer left to it.
const double CLAIM_TIMEOUT = 600.0;
//Game seconds a ship may stand still away from its destination (for example because an
//FTL jump was interrupted) before it chooses a destination again.
const double LOST_TIME = 5.0;
//How close to the system center the ship flies to look for unseen anomalies.
const double SWEEP_CENTER_DIST = 400.0;
//The engine looks for objects in sight range about every 1.5 to 2.2 game seconds.
const double SIGHT_CHECK_TIME = 2.35;
//Part of the sight range that a sweep counts on. The rest is for objects above or
//below the plane of the system.
const double SWEEP_RANGE_PCT = 0.85;
//The map generator puts no objects closer than this to the edge of a system.
const double SWEEP_EDGE = 250.0;

tidy class AutoExploreOrder : Order {
	Region@ dest;
	bool ftl = false;
	set_int inner;
	array<int> edge;
	uint scoutMask = 0;

	//Anomaly currently being scanned. Not saved: after a load the
	//order finds it again in the current system.
	Anomaly@ scanTarget;
	int scanMoveId = -1;
	uint scanRetries = 0;
	int64 beam = 0;
	//Anomalies skipped because they were guarded (or could not be reached) when
	//checked. A skip lasts for a time only, so the ship comes back when the guard
	//is gone. Each new skip of the same anomaly doubles the time, up to a limit,
	//so a ship that cannot see the guard does not fly back too often.
	array<Anomaly@> skipped;
	array<double> skippedUntil;
	array<double> skippedFor;
	//System the ship has already flown through toward the center on this visit.
	Region@ sweptRegion;
	int sweepMoveId = -1;
	//The ship found no target. It keeps the order and searches again at this game time.
	double waitUntil = 0.0;
	//Since when unexplored systems are left that other scouts have claimed, or -1.
	double claimsSince = -1.0;
	bool ignoreClaims = false;
	bool foundClaim = false;
	double lostTime = 0.0;

	//Foggy system that the ship sweeps or flies to for a sweep. The ship holds the
	//scouting claim on it, so no other scout of the empire sweeps it.
	Region@ foggy;
	//Best foggy system found by the current search
	Region@ foggyFound;
	double foggyFoundDist = INFINITY;
	//Progress of the sweep. The ship flies in rings from the edge to the center, because
	//Remnants of a nebula are near its center: the ship finds them last. The progress is
	//kept when the ship leaves for another target. It is not saved: after a load the
	//ship starts the sweep again.
	Region@ ringRegion;
	double ringRadius = 0.0;
	double ringAngle = 0.0;
	double ringTurned = 0.0;
	double enteredFogAt = -1.0;
	double nextLegAt = 0.0;
	vec3d legDest;
	bool hasLeg = false;
	int legMoveId = -1;

	AutoExploreOrder(bool useFTL) {
		ftl = useFTL;
	}

	AutoExploreOrder(SaveFile& msg) {
		Order::load(msg);
		msg >> dest;
		msg >> ftl;
	}
	
	~AutoExploreOrder() {
		releaseClaims();
		removeBeam();
	}

	void releaseClaims() {
		if(dest !is null) {
			dest.ScoutingMask &= ~scoutMask;
			@dest = null;
		}
		if(foggy !is null) {
			foggy.ScoutingMask &= ~scoutMask;
			@foggy = null;
		}
	}

	//The claim on the destination is saved with the region, but the mask is not saved
	//with the order. Without this the claim of a loaded ship would never end.
	void restoreClaimMask(Object& obj) {
		if(scoutMask == 0 && dest !is null && obj.owner !is null)
			scoutMask = obj.owner.mask;
	}

	bool cancel(Object& obj) override {
		restoreClaimMask(obj);
		//Also when the ship is shot down: one salvo can destroy it before the next tick
		if(underFire(obj))
			markDanger(obj);
		return true;
	}
	
	void destroy() override {
		releaseClaims();
		removeBeam();
		@scanTarget = null;
	}

	void removeBeam() {
		if(beam != 0) {
			removeGfxEffect(ALL_PLAYERS, beam);
			beam = 0;
		}
	}

	bool underFire(Object& obj) {
		return obj.engaged || obj.inCombat;
	}

	void markDanger(Object& obj) {
		Region@ reg = obj.region;
		Empire@ owner = obj.owner;
		if(reg is null || owner is null || !isFoggySystem(reg))
			return;
		if(!isSystemGuarded(reg, owner))
			reg.FogDangerMask |= owner.mask;
	}

	int skipIndex(Anomaly& anom) {
		for(uint i = 0, cnt = skipped.length; i < cnt; ++i) {
			if(skipped[i] is anom)
				return int(i);
		}
		return -1;
	}

	void skip(Anomaly& anom) {
		int index = skipIndex(anom);
		if(index < 0) {
			skipped.insertLast(anom);
			skippedFor.insertLast(SKIP_TIME_MIN);
			skippedUntil.insertLast(gameTime + SKIP_TIME_MIN);
			return;
		}
		//Skipped again: the earlier skip has ended, so wait longer this time
		if(gameTime >= skippedUntil[index])
			skippedFor[index] = min(skippedFor[index] * 2.0, SKIP_TIME_MAX);
		skippedUntil[index] = gameTime + skippedFor[index];
	}

	//Skips all anomalies of a guarded system. Skipping only one of them made the
	//ship come back again and again for the others.
	void skipSystem(Region@ reg, Empire& emp) {
		if(reg is null)
			return;
		array<Anomaly@>@ list = regionAnomalies(reg);
		for(uint i = 0, cnt = list.length; i < cnt; ++i) {
			if(isAnomalyScannable(list[i], emp))
				skip(list[i]);
		}
	}

	bool isSkipped(Anomaly& anom) {
		int index = skipIndex(anom);
		return index >= 0 && gameTime < skippedUntil[index];
	}

	//Forgets skipped anomalies that are gone or already scanned.
	void pruneSkipped(Empire& emp) {
		for(int i = int(skipped.length) - 1; i >= 0; --i) {
			Anomaly@ anom = skipped[i];
			if(anom is null || !anom.valid || anom.getEmpireProgress(emp) >= 1.f) {
				skipped.removeAt(i);
				skippedUntil.removeAt(i);
				skippedFor.removeAt(i);
			}
		}
	}

	//Finds an anomaly in the region that the empire can scan and that is not guarded.
	Anomaly@ findScanTarget(Object& obj, Region@ reg) {
		if(reg is null || reg.anomalyCount == 0)
			return null;
		Empire@ owner = obj.owner;
		Anomaly@ best;
		double bestDist = INFINITY;
		array<Anomaly@>@ list = regionAnomalies(reg);
		for(uint i = 0, cnt = list.length; i < cnt; ++i) {
			Anomaly@ anom = list[i];
			if(isSkipped(anom))
				continue;
			if(!isAnomalyScannable(anom, owner))
				continue;
			double d = obj.position.distanceToSQ(anom.position);
			if(d < bestDist) {
				@best = anom;
				bestDist = d;
			}
		}
		if(best !is null && isDangerous(reg, owner)) {
			skipSystem(reg, owner);
			return null;
		}
		return best;
	}

	//The move id belongs to the move toward one anomaly. Reusing it for another
	//anomaly makes moveTo report the old move as finished, and the ship stops.
	void setScanTarget(Anomaly@ target) {
		if(target is scanTarget)
			return;
		@scanTarget = target;
		scanMoveId = -1;
		scanRetries = 0;
	}

	//Returns true while the ship is busy scanning an anomaly.
	bool tickScan(Object& obj, double time) {
		if(scanTarget is null)
			setScanTarget(findScanTarget(obj, obj.region));
		for(uint tries = 0; scanTarget !is null; ++tries) {
			if(tries >= 8) {
				setScanTarget(null);
				break;
			}
			Empire@ owner = obj.owner;
			if(!isAnomalyScannable(scanTarget, owner) || scanTarget.region !is obj.region) {
				removeBeam();
				setScanTarget(findScanTarget(obj, obj.region));
				continue;
			}
			if(isDangerous(scanTarget.region, owner)) {
				removeBeam();
				skipSystem(scanTarget.region, owner);
				setScanTarget(null);
				obj.stopMoving(enterOrbit = false);
				return false;
			}
			break;
		}
		if(scanTarget is null)
			return false;

		if(obj.position.distanceTo(scanTarget.position) < 30.0 + scanTarget.radius + obj.radius) {
			scanTarget.addProgress(obj.owner, time);
			if(beam == 0) {
				beam = (obj.id << 32) | (0x2 << 24);
				makeBeamEffect(ALL_PLAYERS, beam, obj, scanTarget, 0xffffffff, obj.radius, "Tractor", -1.0);
			}
		}
		else {
			//moveTo returns true when the mover has stopped. That can happen before the
			//ship is in scan range, so give a new move order then. Give up on the
			//anomaly after a few tries, so the ship cannot get stuck on it.
			if(obj.moveTo(scanTarget, scanMoveId, 15.0 + scanTarget.radius + obj.radius, enterOrbit=false)) {
				scanMoveId = -1;
				if(++scanRetries > 5) {
					skip(scanTarget);
					setScanTarget(null);
					return false;
				}
			}
			removeBeam();
		}
		return true;
	}

	void save(SaveFile& msg) {
		Order::save(msg);
		//A loaded ship flies to a foggy system again and starts a new sweep there
		msg << (dest !is null ? dest : foggy);
		msg << ftl;
	}

	OrderType get_type() {
		return OT_AutoExplore;
	}

	string get_name() {
		if(scanTarget !is null)
			return "Automatically Exploring: Scan " + scanTarget.name;
		if(foggy !is null)
			return "Automatically Exploring: Search " + foggy.name;
		return "Automatically Exploring";
	}

	bool get_hasMovement() {
		return scanTarget !is null;
	}

	vec3d getMoveDestination(const Object& obj) override {
		if(scanTarget !is null)
			return scanTarget.position;
		return obj.position;
	}
	
	void doMoveTo(Object& obj, Region@ to) {
		if(to !is null) {
			scoutMask = obj.owner.mask;
			uint prevMask = (to.ScoutingMask |= scoutMask);
			if(prevMask & scoutMask != 0 && !ignoreClaims) {
				doMoveTo(obj, null);
				return;
			}
		
			vec3d pt = to.position + (obj.position - to.position).normalize(to.OuterRadius - 100.0);
			
			bool moved = false;
			if(ftl && obj.isShip) {
				Empire@ owner = obj.owner;
				if(canHyperdrive(obj)) {
					double cost = hyperdriveCost(obj, pt);
					//Hyperdrive if at least half the empire's ftl capacity will be left
					if((owner.FTLStored - cost) / owner.FTLCapacity >= 0.5) {
						obj.insertHyperdriveOrder(pt, getIndex());
						moved = true;
					}
				}

				if(!moved && canJumpdrive(obj)) {
					double cost = jumpdriveCost(obj, pt);
					double range = jumpdriveRange(obj);
					double dist = obj.position.distanceTo(pt);

					//Jumpdrive if at least half the empire's ftl capacity will be left
					if((owner.FTLStored - cost) / owner.FTLCapacity >= 0.5 && range >= dist) {
						obj.insertJumpdriveOrder(pt, getIndex());
						moved = true;
					}
				}
				
				if(!moved && owner.hasFlingBeacons) {
					double cost = flingCost(obj, pt);
					//Fling if at least half the empire's ftl capacity will be left
					if((owner.FTLStored - cost) / owner.FTLCapacity >= 0.5) {
						Object@ fling = owner.getFlingBeacon(obj.position);
						if(fling !is null) {
							obj.insertFlingOrder(fling, pt, getIndex());
							moved = true;
						}
					}
				}
			}
			
			if(!moved)
				obj.insertMoveOrder(pt, getIndex());
		}
		else
			obj.stopMoving(enterOrbit = false);
		@dest = to;
	}

	//The ship arrives at the edge of a system and does not see its far side.
	//When the system has anomalies the empire has not seen yet, the ship flies
	//toward the center once, so it sees them. This uses the system's anomaly
	//count, which the player does not see; it only decides where the ship looks.
	//Returns true while the ship is flying in.
	bool tickSweep(Object& obj) {
		Region@ reg = obj.region;
		if(reg is null || reg.anomalyCount == 0 || sweptRegion is reg)
			return false;
		//From the center of a foggy system the ship sees no more than from the edge
		if(isFoggySystem(reg))
			return false;
		Empire@ owner = obj.owner;
		bool done = obj.position.distanceTo(reg.position) < SWEEP_CENTER_DIST;
		if(!done && isSystemGuarded(reg, owner)) {
			obj.stopMoving(enterOrbit = false);
			done = true;
		}
		if(!done) {
			uint unseen = 0;
			array<Anomaly@>@ list = regionAnomalies(reg);
			for(uint i = 0, cnt = list.length; i < cnt; ++i) {
				if(!list[i].isVisibleTo(owner) && !list[i].isKnownTo(owner))
					++unseen;
			}
			done = unseen == 0;
		}
		if(!done) {
			vec3d pt = reg.position + (obj.position - reg.position).normalize(SWEEP_CENTER_DIST * 0.5);
			//moveTo returns true when the ship has stopped
			if(obj.moveTo(pt, sweepMoveId, enterOrbit=false))
				done = true;
		}
		if(done) {
			@sweptRegion = reg;
			sweepMoveId = -1;
			return false;
		}
		return true;
	}

	//Whether a system the empire has already seen contains an anomaly worth flying to.
	bool hasScanTarget(Object& obj, Region@ reg) {
		if(reg.anomalyCount == 0)
			return false;
		Empire@ owner = obj.owner;
		array<Anomaly@>@ list = regionAnomalies(reg);
		bool found = false;
		for(uint i = 0, cnt = list.length; i < cnt; ++i) {
			Anomaly@ anom = list[i];
			if(isSkipped(anom))
				continue;
			if(!isAnomalyScannable(anom, owner))
				continue;
			found = true;
			break;
		}
		if(found && isDangerous(reg, owner)) {
			skipSystem(reg, owner);
			return false;
		}
		return found;
	}

	//Remembers the nearest foggy system that a sweep can start in.
	void checkFoggy(Object& obj, Region@ reg, double dist) {
		Empire@ owner = obj.owner;
		if(dist >= foggyFoundDist || !isFoggySystem(reg))
			return;
		if(reg.SeenMask & owner.mask == 0 || reg.SweptMask.value & owner.mask != 0)
			return;
		if(isDangerous(reg, owner))
			return;
		@foggyFound = reg;
		foggyFoundDist = dist;
	}

	void startSweep(Object& obj, Region@ reg) {
		enteredFogAt = -1.0;
		if(obj.region is reg) {
			scoutMask = obj.owner.mask;
			uint prevMask = (reg.ScoutingMask |= scoutMask);
			if(prevMask & scoutMask == 0)
				@foggy = reg;
		}
		else {
			doMoveTo(obj, reg);
			@foggy = dest;
		}
	}

	void leaveSweep() {
		if(foggy !is null) {
			foggy.ScoutingMask &= ~scoutMask;
			@foggy = null;
		}
		hasLeg = false;
	}

	//Flies straight away from the guard until the ship is out of the system. Without a known
	//guard it flies away from the center.
	void retreat(Object& obj, Region@ reg, Object@ guard) {
		vec3d offset = obj.position - reg.position;
		vec3d dir = guard !is null ? obj.position - guard.position : offset;
		offset.y = 0.0;
		dir.y = 0.0;
		if(dir.lengthSQ < 1.0)
			dir = offset;
		if(dir.lengthSQ < 1.0)
			dir = vec3d(1.0, 0.0, 0.0);
		dir.normalize();
		//Where the line leaves a circle a bit larger than the system
		double r = reg.OuterRadius + 200.0;
		double b = offset.dot(dir);
		double away = -b + sqrt(max(b * b - offset.lengthSQ + r * r, 0.0));
		obj.insertMoveOrder(obj.position + dir * away, getIndex());
	}

	//Moves the point that the ship follows forward along the ring, or to the next ring.
	//Returns false when the whole system is done. The point stays so close ahead that the
	//ship does not get too fast to see everything along the way.
	bool nextLeg(Object& obj, double range, double speed) {
		double gap = range * 1.3;
		double innermost = range * 0.5;
		if(ringRegion !is foggy) {
			@ringRegion = foggy;
			ringRadius = max(foggy.OuterRadius - SWEEP_EDGE - gap * 0.5, innermost);
			vec3d offset = obj.position - foggy.position;
			ringAngle = atan2(offset.z, offset.x);
			ringTurned = 0.0;
		}

		//Distance in which the ship can stop from this speed. On a small ring it is
		//shorter, so the ship stays close to the ring.
		double lead = speed * speed / (2.0 * max(obj.maxAcceleration, 0.1));
		lead = min(max(lead, range * 0.5), sqrt(0.8 * range * ringRadius));
		if(hasLeg) {
			if(!obj.moveTo(legDest, legMoveId, doPathing=false, enterOrbit=false)
					&& obj.position.distanceTo(legDest) > lead)
				return true;
			if(gameTime < nextLegAt)
				return true;

			//The ship follows behind the point, so the ring is a bit longer than one turn
			if(ringTurned >= twopi + lead / ringRadius) {
				if(ringRadius <= range * 0.6)
					return false;
				ringRadius = max(ringRadius - gap, innermost);
				ringTurned = 0.0;
			}
			else {
				double step = lead * 0.5;
				ringAngle += step / ringRadius;
				ringTurned += step / ringRadius;
				nextLegAt = gameTime + step / speed;
			}
		}
		legDest = foggy.position + vec3d(cos(ringAngle) * ringRadius, 0.0, sin(ringAngle) * ringRadius);
		legMoveId = -1;
		hasLeg = true;
		obj.moveTo(legDest, legMoveId, doPathing=false, enterOrbit=false);
		return true;
	}

	//Flies through the foggy system. Returns false when the ship no longer sweeps.
	bool tickFoggy(Object& obj) {
		if(obj.region !is foggy) {
			leaveSweep();
			return false;
		}
		Empire@ owner = obj.owner;
		Object@ guard = findGuard(foggy, owner);
		if(guard !is null) {
			Region@ reg = foggy;
			leaveSweep();
			retreat(obj, reg, guard);
			return false;
		}
		//The system limits the sight range of the ship shortly after it arrives
		if(enteredFogAt < 0.0)
			enteredFogAt = gameTime;
		if(gameTime < enteredFogAt + 1.0)
			return true;

		double range = max(obj.sightRange * SWEEP_RANGE_PCT, 20.0);
		double speed = range * 1.5 / SIGHT_CHECK_TIME;
		if(!nextLeg(obj, range, speed)) {
			foggy.SweptMask |= owner.mask;
			@ringRegion = null;
			leaveSweep();
			waitUntil = 0.0;
			return false;
		}
		return true;
	}

	//The search has looked at all systems and found no system to explore or anomaly to scan.
	OrderStatus noTargetFound(Object& obj) {
		//Orders that the player has queued after this one get their turn
		if(next !is null) {
			leaveSweep();
			return OS_COMPLETED;
		}

		Empire@ owner = obj.owner;
		pruneSkipped(owner);

		//A claim ends when its ship arrives or dies. Do not wait forever for one that did not end.
		if(!foundClaim)
			claimsSince = -1.0;
		else if(claimsSince < 0.0)
			claimsSince = gameTime;
		ignoreClaims = foundClaim && gameTime > claimsSince + CLAIM_TIMEOUT;

		//The spread makes sure that waiting ships do not all search in the same tick
		waitUntil = gameTime + SEARCH_INTERVAL + double(obj.id % 32) / 16.0;
		if(foggy !is null)
			return OS_BLOCKING;
		if(foggyFound !is null) {
			startSweep(obj, foggyFound);
			return OS_BLOCKING;
		}

		//Do not wait next to an enemy
		Object@ guard = findGuard(obj.region, owner);
		if(guard !is null)
			retreat(obj, obj.region, guard);
		return OS_BLOCKING;
	}

	OrderStatus tick(Object& obj, double time) {
		if(!obj.hasMover) {
			removeBeam();
			return OS_COMPLETED;
		}
		
		if(dest !is null) {
			restoreClaimMask(obj);
			if(obj.region is dest) {
				if(dest !is foggy)
					dest.ScoutingMask &= ~scoutMask;
				@dest = null;
				lostTime = 0.0;
			}
			else {
				//The move or FTL order is done, but the ship is somewhere else
				if(!obj.isMoving && !obj.inFTL)
					lostTime += time;
				if(lostTime < LOST_TIME)
					return OS_BLOCKING;
				lostTime = 0.0;
				releaseClaims();
			}
		}

		if(obj.region !is null && isFoggySystem(obj.region)) {
			spotGuards(obj);
			if(underFire(obj)) {
				Region@ reg = obj.region;
				markDanger(obj);
				removeBeam();
				setScanTarget(null);
				skipSystem(reg, obj.owner);
				leaveSweep();
				retreat(obj, reg, findGuard(reg, obj.owner));
				return OS_BLOCKING;
			}
		}

		//Nothing to do: wait for the next search. With a queued order there is no reason to wait.
		if(scanTarget is null && foggy is null && next is null && edge.length == 0 && gameTime < waitUntil)
			return OS_BLOCKING;
		
		//Scan unguarded anomalies in the current system before moving on
		if(tickScan(obj, time))
			return OS_BLOCKING;
		if(tickSweep(obj))
			return OS_BLOCKING;

		//Fly on through a foggy system, and look for a better target from time to time
		if(foggy !is null) {
			if(!tickFoggy(obj))
				return OS_BLOCKING;
			if(edge.length == 0 && gameTime < waitUntil)
				return OS_BLOCKING;
		}

		//Search for nearby systems, by number of jumps. Each tick looks at the systems
		//that are one jump further away.
		array<int> newEdge;
		if(edge.length == 0) {
			uint sysIndex = obj.region !is null ? obj.region.SystemId : findNearestRegion(obj.position).SystemId;
			inner.clear();
			inner.insert(sysIndex);
			newEdge.insertLast(sysIndex);
			@foggyFound = null;
			foggyFoundDist = INFINITY;
			foundClaim = false;
		}
		else {
			newEdge.reserve(edge.length * 2);
			for(uint i = 0, cnt = edge.length; i < cnt; ++i) {
				auto@ sys = getSystem(edge[i]);
				for(uint j = 0, jcnt = sys.adjacent.length; j < jcnt; ++j) {
					int sysIndex = sys.adjacent[j];
					if(inner.contains(sysIndex))
						continue;
					inner.insert(sysIndex);
					newEdge.insertLast(sysIndex);
				}
			}
		}

		if(newEdge.length == 0) {
			edge.length = 0;
			inner.clear();
			return noTargetFound(obj);
		}

		Empire@ owner = obj.owner;
		uint mask = owner.mask;
		Region@ nearest;
		double dist = 1.0e35;
		for(uint i = 0, cnt = newEdge.length; i < cnt; ++i) {
			auto@ reg = getSystem(newEdge[i]).object;
			bool unseen = reg.SeenMask & mask == 0;
			if(reg.ScoutingMask.value & mask != 0) {
				if(unseen)
					foundClaim = true;
				if(!unseen || !ignoreClaims)
					continue;
			}
			double d = obj.position.distanceTo(reg.position);
			if(d < dist && reg !is obj.region) {
				if(unseen ? !isDangerous(reg, owner) : hasScanTarget(obj, reg)) {
					@nearest = reg;
					dist = d;
				}
			}
			checkFoggy(obj, reg, d);
		}

		if(nearest !is null) {
			leaveSweep();
			doMoveTo(obj, nearest);
			waitUntil = 0.0;
			claimsSince = -1.0;
			ignoreClaims = false;
			edge.length = 0;
			inner.clear();
		}
		else {
			edge = newEdge;
		}

		return OS_BLOCKING;
	}
};
