import orders.Order;
import systems;
import regions.regions;
import ftl;
from empire import Creeps;

//Anomalies with a visible armed hostile (creeps or enemy empires)
//in the same system are considered guarded and are not scanned.
bool isAnomalyGuarded(Anomaly& anom, Empire& emp) {
	Region@ reg = anom.region;
	if(reg is null)
		return false;
	return reg.findEnemy(emp, emp.hostileMask | Creeps.mask, fleets=true, stations=true, planets=false) !is null;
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
	int64 beam = 0;
	//Anomalies skipped because they were guarded when checked.
	set_int skipAnomalies;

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

	//Finds an anomaly in the region that the empire can scan and that is not guarded.
	Anomaly@ findScanTarget(Object& obj, Region@ reg) {
		if(reg is null || reg.anomalyCount == 0)
			return null;
		Empire@ owner = obj.owner;
		Anomaly@ best;
		double bestDist = INFINITY;
		bool guardChecked = false;
		auto@ list = reg.getAnomalies();
		Object@ cur;
		while(receive(list, cur)) {
			Anomaly@ anom = cast<Anomaly>(cur);
			if(anom is null || skipAnomalies.contains(anom.id))
				continue;
			if(!isAnomalyScannable(anom, owner))
				continue;
			if(!guardChecked) {
				guardChecked = true;
				if(isAnomalyGuarded(anom, owner)) {
					skipAnomalies.insert(anom.id);
					return null;
				}
			}
			double d = obj.position.distanceToSQ(anom.position);
			if(d < bestDist) {
				@best = anom;
				bestDist = d;
			}
		}
		return best;
	}

	//Returns true while the ship is busy scanning an anomaly.
	bool tickScan(Object& obj, double time) {
		if(scanTarget is null)
			@scanTarget = findScanTarget(obj, obj.region);
		while(scanTarget !is null) {
			Empire@ owner = obj.owner;
			if(!isAnomalyScannable(scanTarget, owner) || scanTarget.region !is obj.region) {
				removeBeam();
				@scanTarget = findScanTarget(obj, obj.region);
				continue;
			}
			if(isAnomalyGuarded(scanTarget, owner)) {
				removeBeam();
				skipAnomalies.insert(scanTarget.id);
				@scanTarget = null;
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
			obj.moveTo(scanTarget, scanMoveId, 15.0 + scanTarget.radius + obj.radius, enterOrbit=false);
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

	//Whether a system the empire has already seen contains an anomaly worth flying to.
	bool hasScanTarget(Object& obj, Region@ reg) {
		if(reg.anomalyCount == 0)
			return false;
		Empire@ owner = obj.owner;
		auto@ list = reg.getAnomalies();
		Object@ cur;
		bool found = false;
		while(receive(list, cur)) {
			Anomaly@ anom = cast<Anomaly>(cur);
			if(anom is null || skipAnomalies.contains(anom.id))
				continue;
			if(!isAnomalyScannable(anom, owner))
				continue;
			if(isAnomalyGuarded(anom, owner)) {
				skipAnomalies.insert(anom.id);
				continue;
			}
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
			
			//TODO: Notify the player that their auto-explore is done
			if(newEdge.length == 0)
				return OS_COMPLETED;
			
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
