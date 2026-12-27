// Auto-explore scans unguarded anomalies and keeps exploring afterwards.
import object_creation;
import systems;
import anomalies;
import orders;
from objects.Anomaly import createAnomaly;
from empire import Creeps;
from scene import removeForeignForces;
from orders.AutoExploreOrder import isFoggySystem, findGuard, isAnomalyScannable, regionAnomalies;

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

	// Later scenarios must not be affected by this scout.
	void removeScout() {
		if(scout !is null && scout.valid)
			scout.destroy();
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

// Leaves the scouts of the player nothing to do except the given system and its anomaly: all other
// systems count as explored, all other anomalies as scanned and all foggy systems as searched.
// A scout that knows another anomaly may fly there first, and one scan takes up to 360 seconds.
// New systems can appear during a game (influence event Expedition), so a test repeats this.
// Returns the names of the systems that did not count as explored.
string finishOtherWork(Region@ target, Anomaly@ except) {
	string unexplored;
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		Region@ reg = getSystem(i).object;
		if(reg !is target && reg.SeenMask & playerEmpire.mask == 0) {
			reg.SeenMask |= playerEmpire.mask;
			unexplored += " " + reg.name + " (" + (i + 1) + " of " + cnt + ")";
		}
		if(isFoggySystem(reg) && reg.SweptMask.value & playerEmpire.mask == 0)
			reg.SweptMask |= playerEmpire.mask;
		array<Anomaly@>@ list = regionAnomalies(reg);
		for(uint j = 0, jcnt = list.length; j < jcnt; ++j) {
			if(list[j] !is except && list[j].getEmpireProgress(playerEmpire) < 1.f)
				list[j].addProgress(playerEmpire, 1.0e6f);
		}
	}
	return unexplored;
}

// What a scout of the player could do instead of scanning the given anomaly, or "" for nothing.
string otherWork(Region@ target, Anomaly@ except) {
	string text;
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		Region@ reg = getSystem(i).object;
		if(reg !is target && reg.SeenMask & playerEmpire.mask == 0)
			text += " [explore " + reg.name + "]";
		else if(isFoggySystem(reg) && reg.SweptMask.value & playerEmpire.mask == 0)
			text += " [search " + reg.name + "]";
		array<Anomaly@>@ list = regionAnomalies(reg);
		for(uint j = 0, jcnt = list.length; j < jcnt; ++j) {
			if(list[j] !is except && isAnomalyScannable(list[j], playerEmpire))
				text += " [scan " + list[j].name + " in " + reg.name + ", progress " + list[j].getEmpireProgress(playerEmpire) + "]";
		}
	}
	return text;
}

// The ship or station that keeps the scouts of the player away from the system.
string guardName(Region@ reg) {
	Object@ found = findGuard(reg, playerEmpire);
	return found is null ? "none" : found.name + " of " + found.owner.name;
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
		arriving.removeScout();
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
		inSystem.removeScout();
		gameSpeed = 1.0;
		return true;
	}
	return false;
}

// An anomaly is guarded when the scout arrives. The scout must not scan it and
// must keep its auto-explore order. When the guard is gone, the scout must come
// back to it and scan it.
Scenario@ guarded;
array<uint> savedSeen;
array<uint> savedSwept;
Ship@ guard;
double arrivedAt = -1.0;
double guardKilledAt = -1.0;

bool test_rescans_anomaly_after_guard_is_gone(double elapsed) {
	if(guarded is null) {
		// At the start of the game hasHostiles() does not find the Remnants yet
		if(gameTime < 5.0)
			return false;
		Region@ home = homeSystem();
		if(home is null)
			return elapsed > 10.0;
		Scenario s;
		s.label = "guarded";
		Region@ except1 = arriving is null ? null : arriving.target;
		Region@ except2 = inSystem is null ? null : inSystem.target;
		Region@ best;
		double bestDist = INFINITY;
		for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
			Region@ reg = getSystem(i).object;
			if(reg is home || reg is except1 || reg is except2 || isFoggySystem(reg) || hasHostiles(reg))
				continue;
			double d = reg.position.distanceTo(home.position);
			if(d < bestDist) {
				bestDist = d;
				@best = reg;
			}
		}
		@s.target = best;
		testCheck(s.target !is null, "found a system without hostiles");
		if(s.target is null)
			return true;
		// All other systems count as explored and their anomalies as scanned, so the target is the
		// only place to go.
		// finishGuarded() puts the old state back for later tests.
		savedSeen.length = systemCount;
		savedSwept.length = systemCount;
		for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
			savedSeen[i] = getSystem(i).object.SeenMask;
			savedSwept[i] = getSystem(i).object.SweptMask.value;
		}
		s.target.SeenMask &= ~playerEmpire.mask;
		// Anomaly and guard behind the system center (not on the star), far from
		// where the scout arrives
		@s.anomaly = makeAnomaly(s.target, (s.target.position - home.position).normalize(s.target.radius * 0.2));
		if(s.anomaly is null)
			return true;
		const Design@ gdsg = Creeps.getDesign("Gunship");
		testCheck(gdsg !is null, "creeps have the Gunship design");
		if(gdsg is null)
			return true;
		vec3d guardPos = s.anomaly.position + (s.target.position - home.position).normalize(150.0);
		@guard = createShip(guardPos, gdsg, Creeps, free=true);
		// The guard must not chase the scout: the test is about the scout's
		// decisions, not about whether it survives a fight.
		guard.maxAcceleration = 0.0;
		Planet@ planet = playerEmpire.planetList[0];
		@s.scout = makeScout(planet.position + vec3d(planet.radius + 100.0, 0, 0));
		if(s.scout is null)
			return true;
		finishOtherWork(s.target, s.anomaly);
		// The scout must see the guard from the system edge
		s.scout.sightRange = 5000.0;
		@guarded = s;
		gameSpeed = 10.0;
		return false;
	}

	Scenario@ s = guarded;
	if(!s.ordered) {
		if((s.scout.region is null || s.anomaly.region is null) && elapsed < 10.0)
			return false;
		string other = otherWork(s.target, s.anomaly);
		testCheck(other.length == 0, "guarded: the scout has nothing else to do, but there is" + other);
		s.scout.addAutoExploreOrder(true);
		s.ordered = true;
		testLog("guarded: auto-explore started, anomaly and guard in " + s.target.name);
		return false;
	}
	string unexplored = finishOtherWork(s.target, s.anomaly);
	if(unexplored.length != 0)
		testLog("guarded: t=" + int(elapsed) + " not explored any more, or new:" + unexplored);
	if(elapsed >= s.nextLog) {
		s.nextLog = elapsed + 20.0;
		testLog("guarded: t=" + int(elapsed) + " " + s.describe() + " guardValid=" + guard.valid
			+ (guard.valid ? " guardStrength=" + guard.getFleetStrength() + " guardVisible=" + guard.isVisibleTo(playerEmpire)
				+ " guardRegion=" + (guard.region is null ? "none" : guard.region.name) + " leaderAI=" + guard.hasLeaderAI
				+ " hostile=" + (playerEmpire.hostileMask & Creeps.mask != 0) : ""));
	}
	if(!s.scout.valid) {
		testLog("guarded: INCONCLUSIVE, scout was destroyed, " + s.describe());
		return finishGuarded();
	}

	// Phase 1: the scout arrives and must leave the guarded anomaly alone
	if(guardKilledAt < 0.0) {
		if(arrivedAt < 0.0) {
			if(s.scout.region is s.target) {
				arrivedAt = elapsed;
				testLog("guarded: scout arrived at t=" + int(elapsed));
			}
			else if(elapsed > 300.0) {
				testFail("guarded: scout did not go to the target system, " + s.describe()
					+ " guard=" + guardName(s.target) + " otherWork=" + otherWork(s.target, s.anomaly));
				return finishGuarded();
			}
			return false;
		}
		testCheck(s.anomaly.getEmpireProgress(playerEmpire) == 0.f, "guarded: no scan while the guard is there");
		if(elapsed - arrivedAt < 30.0)
			return false;
		testCheck(s.scout.orderCount > 0, "guarded: scout keeps its auto-explore order while waiting");
		testLog("guarded: removing the guard at t=" + int(elapsed) + ", " + s.describe());
		guard.destroy();
		guardKilledAt = elapsed;
		return false;
	}

	// Phase 2: the guard is gone, the scout must come back and scan. No other fleet may take the
	// place of the guard.
	removeForeignForces(s.target);
	if(s.anomaly.getEmpireProgress(playerEmpire) >= 1.f) {
		testLog("guarded: anomaly scanned " + int(elapsed - guardKilledAt) + " game seconds after the guard was removed");
		return finishGuarded();
	}
	if(elapsed - guardKilledAt > 400.0) {
		testFail("guarded: anomaly was not scanned after the guard was removed, " + s.describe()
			+ " guard=" + guardName(s.target) + " otherWork=" + otherWork(s.target, s.anomaly));
		return finishGuarded();
	}
	return false;
}

bool finishGuarded() {
	for(uint i = 0, cnt = savedSeen.length; i < cnt; ++i) {
		getSystem(i).object.SeenMask = savedSeen[i];
		getSystem(i).object.SweptMask.value = savedSwept[i];
	}
	guarded.removeScout();
	if(guard !is null && guard.valid)
		guard.destroy();
	gameSpeed = 1.0;
	return true;
}
