// Auto-explore scouts that have nothing left to explore: they wait and go on by
// themselves, and they fly through foggy systems (nebulas) when nothing else is left.
import object_creation;
import systems;
import orders;
from game_start import generateNewSystem;
import artifacts;
import Artifact@ createArtifact(const vec3d&, const ArtifactType@, Region@ region = null) from "objects.Artifact";
from empire import Creeps;
from orders.AutoExploreOrder import isFoggySystem;

uint me() {
	return playerEmpire.mask;
}

Region@ homeRegion() {
	return playerEmpire.planetCount == 0 ? null : playerEmpire.planetList[0].region;
}

Ship@ spawnScout(const vec3d& offset) {
	Planet@ planet = playerEmpire.planetList[0];
	Ship@ ship = createShip(planet.position + vec3d(planet.radius + 100.0, 0, 0) + offset,
		playerEmpire.getDesign("Scout"), playerEmpire, free=true);
	return ship;
}

// Every system counts as explored and every known anomaly as scanned.
void exploreEverything() {
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		Region@ reg = getSystem(i).object;
		reg.SeenMask |= me();
		if(isFoggySystem(reg))
			reg.SweptMask |= me();
		array<Object@>@ objs = findInBox(reg.position - vec3d(reg.OuterRadius), reg.position + vec3d(reg.OuterRadius), 0);
		for(uint j = 0, jcnt = objs.length; j < jcnt; ++j) {
			Anomaly@ anom = cast<Anomaly>(objs[j]);
			if(anom !is null && anom.isKnownTo(playerEmpire) && anom.getEmpireProgress(playerEmpire) < 1.f)
				anom.addProgress(playerEmpire, 1.0e6f);
		}
	}
}

// Makes a system in free space near home. Type "" is an empty system. A nebula has
// the same size as in a normal galaxy. The game
// adds the system a moment later as the last one.
bool makeSystem(const string& type, double minDist = 7000.0) {
	Region@ home = homeRegion();
	for(double dist = minDist; dist < 60000.0; dist += 1000.0) {
		for(uint n = 0; n < 24; ++n) {
			double angle = twopi * double(n) / 24.0;
			vec3d pos = home.position + vec3d(cos(angle) * dist, 0, sin(angle) * dist);
			bool isFree = true;
			for(uint i = 0, cnt = systemCount; i < cnt && isFree; ++i)
				isFree = getSystem(i).position.distanceTo(pos) > 5500.0;
			if(!isFree)
				continue;
			generateNewSystem(pos, type.length > 0 ? 250.0 : 1000.0, null, "Test " + type + systemCount, true, type);
			return true;
		}
	}
	testFail("no free space for a new system");
	return false;
}

array<Object@>@ objectsIn(Region& reg, uint mask) {
	array<Object@> result;
	array<Object@>@ objs = findInBox(reg.position - vec3d(reg.OuterRadius), reg.position + vec3d(reg.OuterRadius), mask);
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		if(objs[i].valid && objs[i].region is reg)
			result.insertLast(objs[i]);
	}
	return result;
}

// Removes the Remnants of a new system.
void removeRemnants(Region& reg) {
	array<Object@>@ objs = findInBox(reg.position - vec3d(reg.OuterRadius), reg.position + vec3d(reg.OuterRadius), Creeps.mask);
	for(uint i = 0, cnt = objs.length; i < cnt; ++i)
		objs[i].destroy();
}

Ship@ makeGuard(const vec3d& pos) {
	Ship@ ship = createShip(pos, Creeps.getDesign("Gunship"), Creeps, free=true);
	// A Gunship without a flagship lives for about 170 game seconds.
	// The tests check decisions, not whether the scout survives a fight
	ship.maxAcceleration = 0.0;
	ship.setHoldFire(true);
	return ship;
}

bool exploring(Ship@ ship) {
	return ship.valid && ship.hasOrders;
}

bool isClaimed(Region& reg) {
	return reg.ScoutingMask.value & me() != 0;
}

string info(Ship@ ship) {
	return "valid=" + ship.valid + " region=" + (ship.region is null ? "none" : ship.region.name) + " moving=" + ship.isMoving
		+ " orders=" + ship.orderCount + " pos=" + int(ship.position.x) + "," + int(ship.position.z);
}

class IdleTest {
	string label;
	int phase = 0;
	double phaseAt = 0.0;
	double nextLog = 0.0;
	array<Ship@> ships;
	array<uint> oldSeen;
	Ship@ guard;
	vec3d guardPos;
	Region@ target;
	Region@ foggy;
	// Index of a system that is being made, and whether it is the foggy one
	int making = -1;
	bool makingFoggy = false;

	void make(const string& type) {
		making = systemCount;
		makingFoggy = type.length > 0;
		makeSystem(type);
	}

	// False while a new system is being made
	bool ready() {
		if(making < 0)
			return true;
		if(int(systemCount) <= making)
			return false;
		if(makingFoggy)
			@foggy = getSystem(making).object;
		else
			@target = getSystem(making).object;
		testLog(label + ": new system " + getSystem(making).object.name);
		making = -1;
		return true;
	}

	void begin(const string& name) {
		label = name;
		oldSeen.length = systemCount;
		for(uint i = 0, cnt = systemCount; i < cnt; ++i)
			oldSeen[i] = getSystem(i).object.SeenMask;
		exploreEverything();
		gameSpeed = 10.0;
	}

	Ship@ add(Ship@ ship) {
		ships.insertLast(ship);
		return ship;
	}

	void next(double elapsed, const string& text = "") {
		++phase;
		phaseAt = elapsed;
		testLog(label + ": t=" + int(elapsed) + " phase " + phase + " " + text);
	}

	// True when the current phase has taken too long; the test then fails.
	bool late(double elapsed, double limit, const string& what) {
		if(elapsed >= nextLog) {
			nextLog = elapsed + 60.0;
			testLog(label + ": t=" + int(elapsed) + " " + info(ships[0]));
		}
		if(elapsed - phaseAt < limit && ships[ships.length - 1].valid)
			return false;
		testFail(label + ": " + what + ", " + info(ships[0]));
		Region@ close = findNearestRegion(ships[0].position);
		testLog(label + ": nearest system " + close.name + " seen=" + (close.SeenMask & me() != 0) + " visible=" + (close.VisionMask & me() != 0)
			+ " anomalies=" + close.anomalyCount + " distance=" + int(close.position.distanceTo(ships[0].position)) + " of " + int(close.OuterRadius));
		array<Object@>@ near = findInBox(ships[0].position - vec3d(1500.0), ships[0].position + vec3d(1500.0), ~me());
		for(uint i = 0, cnt = near.length; i < cnt; ++i) {
			if(near[i].isShip || near[i].isOrbital)
				testLog(label + ": near the scout: " + near[i].name + " of " + near[i].owner.name + " known=" + near[i].isKnownTo(playerEmpire) + " dist=" + int(near[i].position.distanceTo(ships[0].position)));
		}
		return true;
	}

	// Logs where a scout was when it is lost.
	array<string> lastInfo;
	void logLosses(double elapsed) {
		if(lastInfo.length != ships.length)
			lastInfo.length = ships.length;
		for(uint i = 0, cnt = ships.length; i < cnt; ++i) {
			Ship@ ship = ships[i];
			if(ship.valid) {
				lastInfo[i] = info(ship);
				continue;
			}
			if(lastInfo[i].length == 0)
				continue;
			testLog(label + ": t=" + int(elapsed) + " scout " + i + " lost, before: " + lastInfo[i]
				+ (foggy is null ? "" : " from nebula center=" + int(ship.position.distanceTo(foggy.position))));
			lastInfo[i] = "";
		}
	}

	bool end() {
		for(uint i = 0, cnt = ships.length; i < cnt; ++i) {
			if(ships[i].valid)
				ships[i].destroy();
		}
		if(guard !is null && guard.valid)
			guard.destroy();
		for(uint i = 0, cnt = oldSeen.length; i < cnt; ++i)
			getSystem(i).object.SeenMask = oldSeen[i];
		gameSpeed = 1.0;
		return true;
	}
};

// Nothing is left to explore. The scout waits, and explores a system that appears later.
// It also waits while another scout flies to the last system, and takes over when that scout is lost.
IdleTest a;
bool test_resumes_for_new_system(double elapsed) {
	if(homeRegion() is null)
		return elapsed > 10.0;
	if(!a.ready())
		return false;
	if(a.phase == 0) {
		a.begin("resume");
		a.add(spawnScout(vec3d()));
		a.next(elapsed, "everything explored");
	}
	else if(a.phase == 1) {
		if(a.ships[0].region is null)
			return false;
		a.ships[0].addAutoExploreOrder(true);
		a.next(elapsed, "ordered");
	}
	else if(a.phase == 2) {
		if(elapsed - a.phaseAt < 40.0)
			return false;
		testCheck(exploring(a.ships[0]), "resume: the scout keeps its order when nothing is left, " + info(a.ships[0]));
		testCheck(!a.ships[0].isMoving, "resume: the waiting scout stands still, " + info(a.ships[0]));
		a.make("");
		a.next(elapsed, "new system");
	}
	else if(a.phase == 3) {
		if(a.target.SeenMask & me() == 0)
			return a.late(elapsed, 400.0, "the scout did not explore the new system") ? a.end() : false;
		testCheck(a.ships[0].region is a.target, "resume: the scout is in the new system");
		// The next new system goes to the first scout. A second scout finds nothing to do and waits.
		a.make("");
		a.add(spawnScout(vec3d(100, 0, 0)));
		a.next(elapsed, "second new system");
	}
	else if(a.phase == 4) {
		if(!isClaimed(a.target))
			return a.late(elapsed, 60.0, "the first scout did not start to the second system") ? a.end() : false;
		if(a.ships[1].region is null)
			return false;
		a.ships[1].addAutoExploreOrder(true);
		a.next(elapsed, "claimed by the first scout, second scout ordered");
	}
	else if(a.phase == 5) {
		if(elapsed - a.phaseAt < 5.0)
			return false;
		testCheck(a.target.SeenMask & me() == 0, "resume: the first scout is still on its way");
		testCheck(exploring(a.ships[1]) && !a.ships[1].isMoving, "resume: the second scout waits, " + info(a.ships[1]));
		a.ships[0].destroy();
		a.next(elapsed, "first scout destroyed");
	}
	else if(a.phase == 6) {
		if(a.target.SeenMask & me() == 0)
			return a.late(elapsed, 400.0, "the second scout did not take over") ? a.end() : false;
		testCheck(a.ships[1].region is a.target, "resume: the second scout is in the system");
		a.next(elapsed, "done");
		return a.end();
	}
	return false;
}

// A manual order ends auto-explore while the scout waits, also when it is queued.
IdleTest m;
bool test_manual_order_ends_waiting(double elapsed) {
	if(homeRegion() is null)
		return elapsed > 10.0;
	if(!m.ready())
		return false;
	if(m.phase == 0) {
		m.begin("manual");
		m.add(spawnScout(vec3d()));
		m.add(spawnScout(vec3d(150, 0, 0)));
		m.next(elapsed);
	}
	else if(m.phase == 1) {
		if(m.ships[0].region is null || m.ships[1].region is null)
			return false;
		m.ships[0].addAutoExploreOrder(true);
		m.ships[1].addAutoExploreOrder(true);
		m.next(elapsed, "ordered");
	}
	else if(m.phase == 2) {
		if(elapsed - m.phaseAt < 25.0)
			return false;
		vec3d to = homeRegion().position + vec3d(0, 0, 1200);
		m.ships[0].addMoveOrder(to);
		m.ships[1].addMoveOrder(to + vec3d(200, 0, 0), true);
		m.next(elapsed, "move orders");
	}
	else if(m.phase == 3) {
		if(m.ships[0].hasOrders || m.ships[1].hasOrders)
			return m.late(elapsed, 300.0, "a move order did not finish") ? m.end() : false;
		vec3d to = homeRegion().position + vec3d(0, 0, 1200);
		testCheck(m.ships[0].position.distanceTo(to) < 100.0, "manual: the first scout is at its target");
		testCheck(m.ships[1].position.distanceTo(to + vec3d(200, 0, 0)) < 100.0, "manual: the second scout is at its target");
		m.ships[0].addAutoExploreOrder(true);
		m.next(elapsed, "auto-explore again");
	}
	else if(m.phase == 4) {
		if(elapsed - m.phaseAt < 15.0)
			return false;
		testCheck(exploring(m.ships[0]), "manual: auto-explore is on again");
		m.ships[0].clearOrders();
		m.next(elapsed, "stop");
	}
	else if(m.phase == 5) {
		if(elapsed - m.phaseAt < 15.0)
			return false;
		testCheck(!m.ships[0].hasOrders, "manual: stop ends auto-explore");
		return m.end();
	}
	return false;
}

// A nebula is the only thing left. The scout flies through it and finds the hidden objects.
// A new system interrupts that. A second scout does not search the same nebula.
IdleTest f;
array<Object@> hidden;
double sweepTime = 0.0;
bool shot = false;

uint countKnown() {
	uint known = 0;
	for(uint i = 0, cnt = hidden.length; i < cnt; ++i) {
		if(!hidden[i].valid || hidden[i].isKnownTo(playerEmpire))
			++known;
	}
	return known;
}

bool test_foggy_system_is_swept(double elapsed) {
	if(homeRegion() is null)
		return elapsed > 10.0;
	if(!f.ready())
		return false;
	if(f.phase == 0) {
		f.begin("foggy");
		f.make("Nebula");
		f.next(elapsed, "nebula");
	}
	else if(f.phase == 1) {
		if(elapsed - f.phaseAt < 2.0)
			return false;
		removeRemnants(f.foggy);
		// A sweep of the whole nebula takes about 2000 game seconds, too long for a test
		f.foggy.OuterRadius = 1050.0;
		// More hidden objects all over the area where the map generator puts objects
		for(uint i = 0; i < 40; ++i) {
			vec2d off = random2d(150.0, f.foggy.OuterRadius - 250.0);
			Artifact@ art = createArtifact(f.foggy.position + vec3d(off.x, randomd(-50.0, 50.0), off.y), getDistributedArtifactType(), f.foggy);
			art.seeableRange = 100.f;
			if(i % 2 == 0)
				art.orbitAround(f.foggy.position);
			hidden.insertLast(art);
		}
		array<Object@>@ objs = objectsIn(f.foggy, 0);
		for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
			if((objs[i].isAsteroid || objs[i].isArtifact || objs[i].isAnomaly) && hidden.find(objs[i]) < 0
					&& objs[i].position.distanceTo(f.foggy.position) < f.foggy.OuterRadius - 250.0)
				hidden.insertLast(objs[i]);
		}
		testCheck(isFoggySystem(f.foggy), "foggy: the nebula is a foggy system");
		testCheck(!isFoggySystem(homeRegion()), "foggy: the home system is not foggy");
		testCheck(hidden.length > 0, "foggy: the nebula has hidden objects");
		f.add(spawnScout(vec3d()));
		f.next(elapsed, "hidden objects: " + hidden.length + ", known: " + countKnown());
	}
	else if(f.phase == 2) {
		if(f.ships[0].region is null)
			return false;
		testLog("foggy: radius=" + int(f.foggy.InnerRadius) + "/" + int(f.foggy.OuterRadius) + " acceleration=" + f.ships[0].maxAcceleration + " sight=" + f.ships[0].sightRange);
		f.ships[0].addAutoExploreOrder(true);
		f.next(elapsed, "ordered");
	}
	else if(f.phase == 3) {
		// Seen from the edge like any other system, then the sweep starts
		if(f.ships[0].region !is f.foggy || !isClaimed(f.foggy) || f.foggy.SeenMask & me() == 0)
			return f.late(elapsed, 400.0, "the scout did not start in the nebula") ? f.end() : false;
		f.add(spawnScout(vec3d()));
		f.next(elapsed, "sight=" + f.ships[0].sightRange);
	}
	else if(f.phase == 4) {
		if(f.ships[1].region is null)
			return false;
		f.ships[1].addAutoExploreOrder(true);
		f.next(elapsed, "second scout ordered");
	}
	else if(f.phase == 5) {
		if(elapsed - f.phaseAt < 60.0)
			return false;
		testCheck(f.ships[1].region is homeRegion() && !f.ships[1].isMoving, "foggy: the second scout does not search the same nebula, " + info(f.ships[1]));
		testCheck(f.foggy.SweptMask.value & me() == 0, "foggy: the sweep is not done yet");
		f.ships[1].destroy();
		f.ships.removeLast();
		f.make("");
		f.next(elapsed, "new system, known: " + countKnown());
	}
	else if(f.phase == 6) {
		if(f.target.SeenMask & me() == 0)
			return f.late(elapsed, 400.0, "the scout did not leave the nebula for the new system") ? f.end() : false;
		testCheck(f.foggy.SweptMask.value & me() == 0, "foggy: the new system came before the end of the sweep");
		f.next(elapsed, "new system explored");
		gameSpeed = 20.0;
	}
	else if(f.phase == 7) {
		if(sweepTime == 0.0 && f.ships[0].region is f.foggy)
			sweepTime = elapsed;
		if(f.foggy.SweptMask.value & me() == 0)
			return f.late(elapsed, 6000.0, "the sweep did not end") ? f.end() : false;
		uint known = countKnown();
		testLog("foggy: rest of the sweep took " + int(elapsed - sweepTime) + " s, known " + known + " of " + hidden.length);
		for(uint i = 0, cnt = hidden.length; i < cnt; ++i) {
			if(hidden[i].valid && !hidden[i].isKnownTo(playerEmpire))
				testLog("foggy: not found: " + hidden[i].name + " type " + hidden[i].type + " dist=" + int(hidden[i].position.distanceTo(f.foggy.position))
					+ " y=" + int(hidden[i].position.y - f.foggy.position.y) + " seeable=" + hidden[i].seeableRange);
		}
		testCheck(known == hidden.length, "foggy: the scout has found all hidden objects");
		f.next(elapsed, "swept");
	}
	else if(f.phase == 8) {
		if(elapsed - f.phaseAt < 40.0)
			return false;
		testCheck(!isClaimed(f.foggy), "foggy: the claim has ended");
		testCheck(exploring(f.ships[0]) && !f.ships[0].isMoving, "foggy: the scout waits and does not search again, " + info(f.ships[0]));
		return f.end();
	}
	return false;
}

// A nebula as the map generator makes it, with its Remnants near the center. The first scout
// can be lost there, because Remnants shoot further than it sees. No other scout goes in then.
// Two nebulas, because the result depends on the random Remnants.
IdleTest r;
uint realRound = 0;
uint realAlive = 0;
bool test_nebula_with_remnants(double elapsed) {
	if(homeRegion() is null)
		return elapsed > 10.0;
	if(!r.ready())
		return false;
	if(r.phase == 0) {
		if(realRound == 0)
			r.begin("remnants");
		for(uint i = 0, cnt = systemCount; i < cnt; ++i)
			getSystem(i).object.SeenMask |= me();
		r.make("Nebula");
		r.next(elapsed, "round " + realRound);
	}
	else if(r.phase == 1) {
		if(elapsed - r.phaseAt < 5.0)
			return false;
		// The outer part takes a long time and has no Remnants
		r.foggy.OuterRadius = 700.0;
		r.foggy.SeenMask |= me();
		for(uint i = 0; i < 3; ++i)
			r.add(spawnScout(vec3d(150.0 * i, 0, 0)));
		r.next(elapsed);
	}
	else if(r.phase == 2) {
		if(elapsed - r.phaseAt < 2.0)
			return false;
		for(uint i = 0; i < 3; ++i)
			r.ships[i].addAutoExploreOrder(true);
		r.next(elapsed);
	}
	else if(r.phase == 3) {
		r.logLosses(elapsed);
		bool swept = r.foggy.SweptMask.value & me() != 0;
		bool known = false;
		array<Object@>@ objs = findInBox(r.foggy.position - vec3d(1000.0), r.foggy.position + vec3d(1000.0), Creeps.mask);
		for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
			if(objs[i].isShip && objs[i].isKnownTo(playerEmpire))
				known = true;
		}
		bool danger = r.foggy.FogDangerMask.value & me() != 0;
		if(!swept && !known && !danger && elapsed - r.phaseAt < 600.0)
			return false;
		testCheck(swept || known || danger, "remnants: the scouts met the Remnants or searched the nebula");
		r.next(elapsed, "swept=" + swept + " remnants=" + objs.length + " known=" + known + " danger=" + danger);
	}
	else if(r.phase == 4) {
		r.logLosses(elapsed);
		if(elapsed - r.phaseAt < 200.0)
			return false;
		uint alive = 0;
		for(uint i = 0; i < 3; ++i) {
			testLog("remnants: scout " + i + " " + info(r.ships[i]));
			if(r.ships[i].valid) {
				++alive;
				r.ships[i].destroy();
			}
		}
		testLog("remnants: RESULT round " + realRound + " alive=" + alive);
		testCheck(alive >= 2, "remnants: at most one scout is lost");
		r.foggy.SweptMask |= me();
		r.ships.length = 0;
		r.phase = 0;
		if(++realRound >= 2)
			return r.end();
	}
	return false;
}

// Remnants in a nebula. Known ones keep the scout out. The scout leaves when it finds
// unknown ones, and searches the nebula when they are gone.
IdleTest g;
bool test_guarded_foggy_system_is_avoided(double elapsed) {
	if(homeRegion() is null)
		return elapsed > 10.0;
	if(!g.ready())
		return false;
	if(g.phase == 0) {
		g.begin("guarded");
		g.make("Nebula");
		g.next(elapsed);
	}
	else if(g.phase == 1) {
		if(elapsed - g.phaseAt < 2.0)
			return false;
		removeRemnants(g.foggy);
		g.foggy.SeenMask |= me();
		vec3d dir = (homeRegion().position - g.foggy.position).normalized(g.foggy.InnerRadius * 0.5);
		@g.guard = makeGuard(g.foggy.position + dir);
		g.add(spawnScout(vec3d()));
		g.next(elapsed);
	}
	else if(g.phase == 2) {
		if(elapsed - g.phaseAt < 3.0)
			return false;
		g.guard.donatedVision |= me();
		if(!g.guard.isKnownTo(playerEmpire))
			return g.late(elapsed, 30.0, "the guard is not known") ? g.end() : false;
		g.ships[0].addAutoExploreOrder(true);
		g.next(elapsed, "guard is known, ordered");
	}
	else if(g.phase == 3) {
		testCheck(g.ships[0].region !is g.foggy, "guarded: the scout stays out of a nebula with known Remnants");
		if(elapsed - g.phaseAt < 90.0)
			return false;
		testCheck(exploring(g.ships[0]) && !g.ships[0].isMoving, "guarded: the scout waits, " + info(g.ships[0]));
		g.guard.destroy();
		g.next(elapsed, "guard destroyed");
	}
	else if(g.phase == 4) {
		if(g.ships[0].region !is g.foggy)
			return g.late(elapsed, 400.0, "the scout did not search the nebula after the guard was gone") ? g.end() : false;
		// An unknown guard on the outer ring of the sweep, a quarter of the way around
		vec3d off = g.ships[0].position - g.foggy.position;
		off = vec3d(-off.z, 0, off.x).normalized(g.foggy.OuterRadius - 300.0);
		g.guardPos = g.foggy.position + off;
		@g.guard = makeGuard(g.guardPos);
		g.next(elapsed, "in the nebula, unknown guard added");
	}
	else if(g.phase == 5) {
		// The scout can leave for a while, because it scans an anomaly in another system that
		// it has just seen. The guard does not live that long, so another one takes its place.
		if(!g.guard.valid) {
			testLog("guarded: t=" + int(elapsed) + " the guard is gone, a new one takes its place, " + info(g.ships[0]));
			@g.guard = makeGuard(g.guardPos);
		}
		if(!g.guard.isKnownTo(playerEmpire))
			return g.late(elapsed, 900.0, "the scout did not meet the guard") ? g.end() : false;
		testLog("guarded: found the guard at distance " + int(g.guard.position.distanceTo(g.ships[0].position)));
		g.next(elapsed, "guard found");
	}
	else if(g.phase == 6) {
		if(g.ships[0].region is g.foggy)
			return g.late(elapsed, 120.0, "the scout did not leave the nebula") ? g.end() : false;
		g.next(elapsed, "left the nebula");
	}
	else if(g.phase == 7) {
		testCheck(g.ships[0].region !is g.foggy, "guarded: the scout does not come back");
		if(elapsed - g.phaseAt < 40.0)
			return false;
		testCheck(exploring(g.ships[0]), "guarded: the scout keeps its order, " + info(g.ships[0]));
		testCheck(g.foggy.SweptMask.value & me() == 0, "guarded: the nebula does not count as searched");
		testCheck(!isClaimed(g.foggy), "guarded: the claim has ended");
		g.guard.destroy();
		g.next(elapsed, "second guard destroyed");
	}
	else if(g.phase == 8) {
		if(g.ships[0].region !is g.foggy)
			return g.late(elapsed, 400.0, "the scout did not come back") ? g.end() : false;
		// Manual order in the middle of a sweep
		g.ships[0].addMoveOrder(homeRegion().position + vec3d(0, 0, 1200));
		g.next(elapsed, "back in the nebula, manual order");
	}
	else if(g.phase == 9) {
		if(g.ships[0].hasOrders)
			return g.late(elapsed, 500.0, "the manual order did not finish") ? g.end() : false;
		testCheck(g.ships[0].region is homeRegion(), "guarded: the manual order was carried out");
		testCheck(!isClaimed(g.foggy), "guarded: a manual order ends the claim");
		return g.end();
	}
	return false;
}

// One salvo of unseen enemies destroys the scout in a nebula. The next scout stays out until
// the empire has seen an enemy there and that enemy is gone.
IdleTest d;
bool test_nebula_is_dangerous_after_a_loss(double elapsed) {
	if(homeRegion() is null)
		return elapsed > 10.0;
	if(!d.ready())
		return false;
	if(d.phase == 0) {
		d.begin("loss");
		d.make("Nebula");
		d.next(elapsed);
	}
	else if(d.phase == 1) {
		if(elapsed - d.phaseAt < 2.0)
			return false;
		removeRemnants(d.foggy);
		d.foggy.SeenMask |= me();
		d.add(spawnScout(vec3d()));
		d.next(elapsed);
	}
	else if(d.phase == 2) {
		if(elapsed - d.phaseAt < 2.0)
			return false;
		d.ships[0].addAutoExploreOrder(true);
		d.next(elapsed, "first scout ordered");
	}
	else if(d.phase == 3) {
		if(d.ships[0].region !is d.foggy || !isClaimed(d.foggy))
			return d.late(elapsed, 400.0, "the first scout did not start in the nebula") ? d.end() : false;
		// Lost without an enemy, like a ship that the player scuttles
		d.ships[0].destroy();
		d.add(spawnScout(vec3d()));
		d.next(elapsed, "first scout destroyed without a fight");
	}
	else if(d.phase == 4) {
		if(elapsed - d.phaseAt < 2.0)
			return false;
		testCheck(d.foggy.FogDangerMask.value & me() == 0, "loss: without a fight the nebula is not dangerous");
		d.ships[1].addAutoExploreOrder(true);
		d.next(elapsed, "second scout ordered");
	}
	else if(d.phase == 5) {
		if(d.ships[1].region !is d.foggy || !isClaimed(d.foggy))
			return d.late(elapsed, 400.0, "the second scout did not start in the nebula") ? d.end() : false;
		d.ships[1].engaged = true;
		d.ships[1].destroy();
		d.add(spawnScout(vec3d()));
		d.next(elapsed, "second scout shot down");
	}
	else if(d.phase == 6) {
		if(elapsed - d.phaseAt < 2.0)
			return false;
		testCheck(d.foggy.FogDangerMask.value & me() != 0, "loss: the nebula is dangerous after the scout was shot down");
		testCheck(!isClaimed(d.foggy), "loss: the claim has ended");
		d.ships[2].addAutoExploreOrder(true);
		d.next(elapsed, "third scout ordered");
	}
	else if(d.phase == 7) {
		if(elapsed - d.phaseAt < 60.0)
			return false;
		testCheck(d.ships[2].region is homeRegion() && exploring(d.ships[2]) && !d.ships[2].isMoving, "loss: the third scout waits, " + info(d.ships[2]));
		@d.guard = makeGuard(d.foggy.position);
		d.guard.donatedVision |= me();
		d.next(elapsed, "the empire sees a guard");
	}
	else if(d.phase == 8) {
		d.guard.donatedVision |= me();
		if(d.foggy.FogDangerMask.value & me() != 0)
			return d.late(elapsed, 60.0, "the mark did not end") ? d.end() : false;
		testCheck(d.ships[2].region is homeRegion(), "loss: the third scout still waits, " + info(d.ships[2]));
		d.guard.destroy();
		d.next(elapsed, "guard destroyed");
	}
	else if(d.phase == 9) {
		if(d.ships[2].region !is d.foggy)
			return d.late(elapsed, 400.0, "the third scout did not search the nebula") ? d.end() : false;
		return d.end();
	}
	return false;
}
