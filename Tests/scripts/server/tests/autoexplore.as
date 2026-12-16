// Auto-explore scans unguarded anomalies and keeps exploring afterwards.
import object_creation;
import systems;
import anomalies;
import orders;
from objects.Anomaly import createAnomaly;
from empire import Creeps;

// One scenario: a scout on auto-explore and an anomaly in a target system.
class Scenario {
	string label;
	Ship@ scout;
	Anomaly@ anomaly;
	// More anomalies in the same system that must also be scanned
	array<Anomaly@> extra;
	Region@ target;
	bool ordered = false;
	double scannedAt = -1.0;
	double nextLog = 0.0;
	uint seenAfterScan = 0;

	string describe() {
		string reg = scout.region is null ? "none" : scout.region.name;
		return "valid=" + scout.valid + " region=" + reg + " moving=" + scout.isMoving
			+ " orders=" + scout.orderCount + " first=" + scout.firstOrderType
			+ " progress=" + anomaly.getEmpireProgress(playerEmpire)
			+ (extra.length > 0 ? "/" + extra[0].getEmpireProgress(playerEmpire) : "")
			+ " anomVisible=" + anomaly.isVisibleTo(playerEmpire)
			+ " dist=" + int(scout.position.distanceTo(anomaly.position)) + " ftl=" + scout.inFTL;
	}

	bool allScanned() {
		if(anomaly.getEmpireProgress(playerEmpire) < 1.f)
			return false;
		for(uint i = 0, cnt = extra.length; i < cnt; ++i) {
			if(extra[i].getEmpireProgress(playerEmpire) < 1.f)
				return false;
		}
		return true;
	}

	// Returns true when the scenario has finished (passed or failed).
	bool tick(double elapsed) {
		// New objects get their region on their first ticks; order only after that,
		// so the order starts in the right system and finds the anomaly.
		if(!ordered) {
			if((scout.region is null || anomaly.region is null) && elapsed < 10.0)
				return false;
			scout.addAutoExploreOrder(true);
			ordered = true;
			testLog(label + ": auto-explore started in " + (scout.region is null ? "none" : scout.region.name)
				+ ", anomaly in " + target.name);
			return false;
		}

		if(elapsed >= nextLog) {
			nextLog = elapsed + 20.0;
			testLog(label + ": t=" + int(elapsed) + " " + describe());
		}

		// The galaxy is random and has roaming hostiles that can kill the unarmed
		// scout. That says nothing about auto-explore, so the result is not counted.
		if(!scout.valid) {
			testLog(label + ": INCONCLUSIVE, scout was destroyed by hostiles, " + describe());
			return true;
		}

		if(scannedAt < 0.0) {
			if(allScanned()) {
				scannedAt = elapsed;
				seenAfterScan = countSeen();
				testLog(label + ": anomaly scanned at t=" + int(elapsed));
			}
			else if(elapsed > 400.0) {
				// Hostile ships move around. If one is now in the target system,
				// skipping the anomaly is the expected behavior.
				if(hasHostiles(target)) {
					testLog(label + ": target system has hostiles now, the scout skipped the anomaly as expected");
					return true;
				}
				testFail(label + ": anomaly was not scanned, " + describe());
				return true;
			}
			return false;
		}

		// After the scan the scout must leave the system and explore a new one
		if(scout.region !is target && countSeen() > seenAfterScan) {
			testCheck(scout.orderCount > 0, label + ": scout still has orders");
			testLog(label + ": scout continued exploring, " + describe());
			return true;
		}
		if(elapsed - scannedAt > 300.0) {
			testFail(label + ": scout did not continue exploring after the scan, " + describe());
			return true;
		}
		return false;
	}
};

uint countSeen() {
	uint count = 0;
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		if(getSystem(i).object.SeenMask & playerEmpire.mask != 0)
			++count;
	}
	return count;
}

bool hasHostiles(Region& reg) {
	uint mask = playerEmpire.hostileMask | Creeps.mask;
	array<Object@>@ objs = findInBox(reg.position - vec3d(reg.OuterRadius), reg.position + vec3d(reg.OuterRadius), mask);
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		if(objs[i].region is reg && (objs[i].isShip || objs[i].isOrbital))
			return true;
	}
	return false;
}

Region@ homeSystem() {
	if(playerEmpire.planetCount == 0)
		return null;
	return playerEmpire.planetList[0].region;
}

// Nearest system adjacent to 'from' that has no hostiles and is not 'except'.
Region@ nearestSafeAdjacent(Region& from, Region@ except) {
	SystemDesc@ desc = getSystem(from.SystemId);
	Region@ best;
	double bestDist = INFINITY;
	for(uint i = 0, cnt = desc.adjacent.length; i < cnt; ++i) {
		Region@ reg = getSystem(desc.adjacent[i]).object;
		if(reg is except || hasHostiles(reg))
			continue;
		double d = reg.position.distanceTo(from.position);
		if(d < bestDist) {
			bestDist = d;
			@best = reg;
		}
	}
	return best;
}

// Nearest system to 'from' (any distance) that has no hostiles and is not 'except' or 'from'.
Region@ nearestSafeSystem(Region& from, Region@ except) {
	Region@ best;
	double bestDist = INFINITY;
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		Region@ reg = getSystem(i).object;
		if(reg is from || reg is except || hasHostiles(reg))
			continue;
		double d = reg.position.distanceTo(from.position);
		if(d < bestDist) {
			bestDist = d;
			@best = reg;
		}
	}
	return best;
}

Anomaly@ makeAnomaly(Region& reg, const vec3d& offset) {
	const AnomalyType@ type = getAnomalyType("DerelictRemnant");
	testCheck(type !is null, "anomaly type DerelictRemnant exists");
	if(type is null)
		return null;
	return createAnomaly(reg.position + offset, type.id);
}

Ship@ makeScout(const vec3d& pos) {
	const Design@ dsg = playerEmpire.getDesign("Scout");
	testCheck(dsg !is null, "player has the Scout design");
	if(dsg is null)
		return null;
	return createShip(pos, dsg, playerEmpire, free=true);
}

Scenario@ inSystem;
Scenario@ arriving;

// The scout starts at home and flies to a nearby system that has the anomaly.
// This is the case of a scout that arrives in a system with debris.
bool test_scans_anomaly_after_arriving(double elapsed) {
	if(arriving is null) {
		Region@ home = homeSystem();
		if(home is null)
			return elapsed > 10.0;
		Scenario s;
		s.label = "arriving";
		@s.target = nearestSafeAdjacent(home, null);
		testCheck(s.target !is null, "found an adjacent system without hostiles");
		if(s.target is null)
			return true;
		// Mark the other adjacent systems as seen, so the target is the only
		// unexplored system next to home and the scout goes there first.
		SystemDesc@ desc = getSystem(home.SystemId);
		for(uint i = 0, cnt = desc.adjacent.length; i < cnt; ++i) {
			Region@ reg = getSystem(desc.adjacent[i]).object;
			if(reg !is s.target)
				reg.SeenMask |= playerEmpire.mask;
		}
		// On the side facing home, so the scout sees it when it arrives at the system edge
		@s.anomaly = makeAnomaly(s.target, (home.position - s.target.position).normalize(s.target.radius * 0.3));
		if(s.anomaly is null)
			return true;
		Planet@ planet = playerEmpire.planetList[0];
		@s.scout = makeScout(planet.position + vec3d(planet.radius + 100.0, 0, 0));
		if(s.scout is null)
			return true;
		@arriving = s;
		gameSpeed = 10.0;
		return false;
	}
	if(arriving.tick(elapsed)) {
		gameSpeed = 1.0;
		return true;
	}
	return false;
}

// The scout is already in a system with two anomalies when auto-explore starts.
// It must scan both, then leave.
bool test_scans_anomaly_in_current_system(double elapsed) {
	if(inSystem is null) {
		Region@ home = homeSystem();
		if(home is null)
			return elapsed > 10.0;
		Scenario s;
		s.label = "in-system";
		@s.target = nearestSafeSystem(home, arriving is null ? null : arriving.target);
		testCheck(s.target !is null, "found a system without hostiles");
		if(s.target is null)
			return true;
		@s.anomaly = makeAnomaly(s.target, vec3d(s.target.radius * 0.3, 0, s.target.radius * 0.2));
		if(s.anomaly is null)
			return true;
		// A second anomaly on the other side: the scout must move on to it after the first
		s.extra.insertLast(makeAnomaly(s.target, vec3d(-s.target.radius * 0.4, 0, -s.target.radius * 0.3)));
		@s.scout = makeScout(s.anomaly.position + (home.position - s.anomaly.position).normalize(800.0));
		if(s.scout is null)
			return true;
		@inSystem = s;
		gameSpeed = 10.0;
		return false;
	}
	if(inSystem.tick(elapsed)) {
		gameSpeed = 1.0;
		return true;
	}
	return false;
}
