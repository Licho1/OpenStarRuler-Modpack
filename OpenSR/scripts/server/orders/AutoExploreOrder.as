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
	if(reg is null)
		return false;
	uint hostile = emp.hostileMask | Creeps.mask;
	array<Object@>@ objs = findInBox(reg.position - vec3d(reg.OuterRadius), reg.position + vec3d(reg.OuterRadius), hostile);
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		Object@ other = objs[i];
		if(!other.valid || other.region !is reg)
			continue;
		Empire@ owner = other.owner;
		if(owner is null || owner.mask & hostile == 0)
			continue;
		if(!other.isVisibleTo(emp) && !other.isKnownTo(emp))
			continue;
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
	}
	return false;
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
//Shortest wait before searching again when everything is explored.
const double SKIP_WAIT_MIN = 10.0;
//How close to the system center the ship flies to look for unseen anomalies.
const double SWEEP_CENTER_DIST = 400.0;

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
	//When everything is explored but skipped anomalies are left, the ship
	//waits until this game time and then searches again.
	double waitUntil = 0.0;

	AutoExploreOrder(bool useFTL) {
		ftl = useFTL;
	}

	AutoExploreOrder(SaveFile& msg) {
		Order::load(msg);
		msg >> dest;
		msg >> ftl;
	}
	
	~AutoExploreOrder() {
		if(dest !is null)
			dest.ScoutingMask &= ~scoutMask;
		removeBeam();
	}
	
	void destroy() override {
		if(dest !is null) {
			dest.ScoutingMask &= ~scoutMask;
			@dest = null;
		}
		removeBeam();
		@scanTarget = null;
	}

	void removeBeam() {
		if(beam != 0) {
			removeGfxEffect(ALL_PLAYERS, beam);
			beam = 0;
		}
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

	//Skipped anomalies that the empire still has to scan. Returns the
	//earliest game time at which one of them can be checked again, or -1.
	double nextSkippedCheck(Empire& emp) {
		double next = -1.0;
		for(int i = int(skipped.length) - 1; i >= 0; --i) {
			Anomaly@ anom = skipped[i];
			if(anom is null || !anom.valid || anom.getEmpireProgress(emp) >= 1.f) {
				skipped.removeAt(i);
				skippedUntil.removeAt(i);
				skippedFor.removeAt(i);
				continue;
			}
			if(next < 0.0 || skippedUntil[i] < next)
				next = skippedUntil[i];
		}
		return next;
	}

	//Finds an anomaly in the region that the empire can scan and that is not guarded.
	Anomaly@ findScanTarget(Object& obj, Region@ reg) {
		if(reg is null || reg.anomalyCount == 0)
			return null;
		Empire@ owner = obj.owner;
		if(isSystemGuarded(reg, owner)) {
			skipSystem(reg, owner);
			return null;
		}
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
			if(isSystemGuarded(scanTarget.region, owner)) {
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
		msg << dest;
		msg << ftl;
	}

	OrderType get_type() {
		return OT_AutoExplore;
	}

	string get_name() {
		if(scanTarget !is null)
			return "Automatically Exploring: Scan " + scanTarget.name;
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
			if(prevMask & scoutMask != 0) {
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
		if(isSystemGuarded(reg, owner)) {
			skipSystem(reg, owner);
			return false;
		}
		array<Anomaly@>@ list = regionAnomalies(reg);
		bool found = false;
		for(uint i = 0, cnt = list.length; i < cnt; ++i) {
			Anomaly@ anom = list[i];
			if(isSkipped(anom))
				continue;
			if(!isAnomalyScannable(anom, owner))
				continue;
			found = true;
		}
		return found;
	}

	OrderStatus tick(Object& obj, double time) {
		if(!obj.hasMover) {
			removeBeam();
			return OS_COMPLETED;
		}
		
		//Search for nearby systems, by number of jumps
		if(dest !is null) {
			if(obj.region is dest) {
				dest.ScoutingMask &= ~scoutMask;
				@dest = null;
			}
		}
		
		//Scan unguarded anomalies in the current system before moving on
		if(dest is null && tickScan(obj, time))
			return OS_BLOCKING;
		if(dest is null && tickSweep(obj))
			return OS_BLOCKING;
		
		if(dest is null && gameTime < waitUntil)
			return OS_BLOCKING;

		if(dest is null) {
			if(edge.length == 0) {
				uint sysIndex = obj.region !is null ? obj.region.SystemId : findNearestRegion(obj.position).SystemId;
				edge.insertLast(sysIndex);
				inner.insert(sysIndex);
			}
		
			array<int> newEdge;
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
			
			if(newEdge.length == 0) {
				//Everything is explored. If guarded anomalies are left, wait and
				//check them again later, so they are scanned once the guard is gone.
				edge.length = 0;
				inner.clear();
				double next = nextSkippedCheck(obj.owner);
				if(next < 0.0)
					return OS_COMPLETED;
				waitUntil = max(next, gameTime + SKIP_WAIT_MIN);
				return OS_BLOCKING;
			}
			
			uint mask = obj.owner.mask;
			Region@ nearest;
			double dist = 1.0e35;
			for(uint i = 0, cnt = newEdge.length; i < cnt; ++i) {
				auto@ reg = getSystem(newEdge[i]).object;
				if(reg.ScoutingMask.value & mask != 0)
					continue;
				if(reg.SeenMask & mask == 0 || hasScanTarget(obj, reg)) {
					double d = obj.position.distanceTo(reg.position);
					if(d < dist) {
						@nearest = reg;
						dist = d;
					}
				}
			}
			
			if(nearest !is null) {
				doMoveTo(obj, nearest);
				edge.length = 0;
				inner.clear();
			}
			else {
				edge = newEdge;
			}
		}

		return OS_BLOCKING;
	}
};
