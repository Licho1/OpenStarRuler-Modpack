// Auto-explore in the normal generated galaxy, without test setup in the systems.
// Every anomaly in a system the scout visited must be scanned, unless the system
// has hostile armed ships or stations. In a foggy system (a nebula) that is not searched yet,
// this holds for the anomalies that the empire knows: the others are only seen from close by,
// and scouts search such a system last (tests/autoexplore_idle.as checks the search).
import object_creation;
import systems;
import orders;
from empire import Creeps;
from orders.AutoExploreOrder import isFoggySystem;

// Game seconds in which the scout visits systems.
const double VISIT_TIME = 900.0;
// Then it gets time to come back: it can fly through a system on its way to another one, and it
// stays away from an anomaly for up to 600 s when a guard was there (SKIP_TIME_MAX).
const double RETURN_TIME = 800.0;

Ship@ realScout;
bool visiting = true;
double visitEnd = 0.0;
double nextCheck = 0.0;
bool realOrdered = false;
double realNextLog = 0.0;
array<Region@> visited;
array<uint> entries;
Region@ lastRegion;
// Screenshot of the scout while it scans a debris field
int shotState = 0;
double shotAt = 0.0;

bool realHostiles(Region& reg) {
	uint mask = playerEmpire.hostileMask | Creeps.mask;
	array<Object@>@ objs = findInBox(reg.position - vec3d(reg.OuterRadius), reg.position + vec3d(reg.OuterRadius), mask);
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		Object@ obj = objs[i];
		if(obj.region !is reg || !obj.valid)
			continue;
		if(obj.isOrbital)
			return true;
		if(obj.isShip && cast<Ship>(obj).MaxDPS > 0.0)
			return true;
	}
	return false;
}

array<Anomaly@>@ anomaliesIn(Region& reg) {
	array<Anomaly@> result;
	array<Object@>@ objs = findInBox(reg.position - vec3d(reg.OuterRadius), reg.position + vec3d(reg.OuterRadius), 0);
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		Object@ obj = objs[i];
		if(obj.type == OT_Anomaly && obj.valid && obj.region is reg)
			result.insertLast(cast<Anomaly>(obj));
	}
	return result;
}

// Whether the scout has to scan this anomaly and has not done it yet.
bool isOpen(Anomaly& anom, Region& reg) {
	if(anom.getEmpireProgress(playerEmpire) >= 1.f || realHostiles(reg))
		return false;
	bool unsearched = isFoggySystem(reg) && reg.SweptMask.value & playerEmpire.mask == 0;
	return !unsearched || anom.isKnownTo(playerEmpire);
}

uint countOpen() {
	uint count = 0;
	for(uint i = 0, cnt = visited.length; i < cnt; ++i) {
		array<Anomaly@>@ list = anomaliesIn(visited[i]);
		for(uint j = 0, jcnt = list.length; j < jcnt; ++j) {
			if(isOpen(list[j], visited[i]))
				++count;
		}
	}
	return count;
}

Ship@ spawnRealScout() {
	Planet@ planet = playerEmpire.planetList[0];
	return createShip(planet.position + vec3d(planet.radius + 100.0, 0, 0), playerEmpire.getDesign("Scout"), playerEmpire, free=true);
}

bool test_scans_anomalies_in_visited_systems(double elapsed) {
	if(realScout is null) {
		if(playerEmpire.planetCount == 0)
			return elapsed > 10.0;
		const Design@ dsg = playerEmpire.getDesign("Scout");
		testCheck(dsg !is null, "player has the Scout design");
		if(dsg is null)
			return true;
		@realScout = spawnRealScout();
		gameSpeed = 20.0;
		return false;
	}
	if(!realOrdered) {
		if(realScout.region is null && elapsed < 10.0)
			return false;
		realScout.addAutoExploreOrder(true);
		realOrdered = true;
		return false;
	}

	if(visiting && realScout.valid && realScout.region !is null && realScout.region !is lastRegion) {
		@lastRegion = realScout.region;
		int index = -1;
		for(uint i = 0, cnt = visited.length; i < cnt; ++i) {
			if(visited[i] is lastRegion)
				index = int(i);
		}
		if(index < 0) {
			visited.insertLast(lastRegion);
			entries.insertLast(1);
		}
		else {
			entries[index] += 1;
		}
	}
	if(elapsed >= realNextLog) {
		realNextLog = elapsed + 60.0;
		testLog("t=" + int(elapsed) + " visited=" + visited.length + " region="
			+ (realScout.region is null ? "none" : realScout.region.name) + " valid=" + realScout.valid);
	}
	if(shotState == 0 && realScout.valid && realScout.region !is null) {
		array<Anomaly@>@ near = anomaliesIn(realScout.region);
		for(uint i = 0, cnt = near.length; i < cnt; ++i) {
			float p = near[i].getEmpireProgress(playerEmpire);
			if(p > 0.2f && p < 0.6f && near[i].position.distanceTo(realScout.position) < 60.0) {
				gameSpeed = 1.0;
				testFocusCamera(realScout, 250.0);
				shotState = 1;
				shotAt = elapsed;
				break;
			}
		}
	}
	else if(shotState == 1 && elapsed - shotAt > 3.0) {
		testScreenshot("autoexplore_scanning_debris");
		gameSpeed = 20.0;
		shotState = 2;
	}
	if(visiting) {
		if(elapsed < VISIT_TIME && realScout.valid)
			return false;
		visiting = false;
		visitEnd = elapsed;
		// The scout takes the nearest target, so new systems would keep it from coming back
		for(uint i = 0, cnt = systemCount; i < cnt; ++i)
			getSystem(i).object.SeenMask |= playerEmpire.mask;
		testLog("t=" + int(elapsed) + " no new systems from now on, open anomalies: " + countOpen());
	}
	if(elapsed < visitEnd + RETURN_TIME) {
		if(elapsed < nextCheck)
			return false;
		nextCheck = elapsed + 5.0;
		uint open = countOpen();
		if(open != 0) {
			if(!realScout.valid) {
				testLog("t=" + int(elapsed) + " the scout is lost, another one scans the last " + open + " anomalies");
				@realScout = spawnRealScout();
				realOrdered = false;
			}
			return false;
		}
	}
	testLog("t=" + int(elapsed) + " end, open anomalies: " + countOpen());

	// Report and check every visited system with anomalies
	uint total = 0, scanned = 0, missed = 0;
	for(uint i = 0, cnt = visited.length; i < cnt; ++i) {
		Region@ reg = visited[i];
		array<Anomaly@>@ list = anomaliesIn(reg);
		if(list.length == 0)
			continue;
		bool hostile = realHostiles(reg);
		bool unsearched = isFoggySystem(reg) && reg.SweptMask.value & playerEmpire.mask == 0;
		for(uint j = 0, jcnt = list.length; j < jcnt; ++j) {
			Anomaly@ anom = list[j];
			++total;
			bool done = anom.getEmpireProgress(playerEmpire) >= 1.f;
			if(done)
				++scanned;
			string info = reg.name + ": " + anom.name + " scanned=" + done + " known=" + anom.isKnownTo(playerEmpire)
				+ " hostiles=" + hostile + " unsearched nebula=" + unsearched + " fromCenter=" + int(anom.position.distanceTo(reg.position))
				+ " radius=" + int(reg.radius);
			testLog(info);
			// The system the scout is in at the end may still be in progress
			if(isOpen(anom, reg) && reg !is realScout.region) {
				++missed;
				testFail("not scanned: " + info);
			}
		}
	}
	// The scout must not keep coming back into systems with hostiles.
	// Passing through on the way to another system counts too, so allow a few.
	for(uint i = 0, cnt = visited.length; i < cnt; ++i) {
		if(realHostiles(visited[i]))
			testCheck(entries[i] <= 3, "entered system with hostiles " + visited[i].name + " " + entries[i] + " times");
	}
	testLog("visited=" + visited.length + " anomalies=" + total + " scanned=" + scanned + " missed=" + missed);
	if(realScout.valid)
		realScout.destroy();
	gameSpeed = 1.0;
	return true;
}
