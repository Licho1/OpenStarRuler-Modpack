// Asteroids and artifacts of another empire (tow_territory.as): in peace no tractor beam takes them,
// in a war only manual orders do, and Auto-collect always leaves them alone.
import object_creation;
import tractor_tow;
import tow_territory;
import artifacts;
import orders;
import orbitals;
import resources;
import systems;
import tests.tractor_tow;
import tests.tow_recheck;
import Artifact@ createArtifact(const vec3d&, const ArtifactType@, Region@ region = null) from "objects.Artifact";
import void removeTractors() from "tests.tow_autocollect";
import Asteroid@ resourceAsteroid(const vec3d& pos, Region@ reg) from "tests.collect_priority";

//Game seconds to wait before something counts as not happening.
const double REFUSE_TIME = 6.0;
//Longer than the search interval of Auto-collect.
const double SKIP_TIME = 15.0;

class TerritoryScenario : RecheckScenario {
	void setWar(bool war) {
		playerEmpire.setHostile(emp, war);
		emp.setHostile(playerEmpire, war);
	}

	bool end() {
		if(emp !is null)
			setWar(false);
		return finish();
	}

	bool stop(const string& message) {
		fail(message);
		return end();
	}

	vec3d get_away() {
		return target.position + (target.position - reg.position).normalized() * 600.0;
	}

	void useBeam() {
		ship.activateAbilityFor(ship.owner, getTractorAbilityId(ship), target);
	}
};

Orbital@ addOutpost(Region@ reg, Empire@ emp, double side) {
	return createOrbital(getSide(reg, side), getOrbitalModule("TradeOutpost"), emp);
}

//Every way to take the target is refused: tow, collect, the beam itself. The ship is next to the target.
//Uses the phases first to first + 2.
bool checkRefused(TerritoryScenario& sc, double elapsed, uint first) {
	bool wait = elapsed - sc.time < REFUSE_TIME;
	if(sc.held is sc.target)
		return sc.stop("the beam took the object of " + sc.emp.name);
	if(sc.phase == first) {
		if(getTractorAbilityId(sc.ship) == -1 || !sc.target.isVisibleTo(playerEmpire))
			return false;
		testCheck(getTowBlocker(playerEmpire, sc.target) is sc.emp, "the object belongs to " + sc.emp.name);
		sc.ship.addTowOrder(sc.target, sc.away);
		sc.next(elapsed);
	}
	else if(sc.phase == first + 1 && !wait) {
		testCheck(sc.ship.orderCount == 0, "the tow order was refused");
		sc.ship.addCollectOrder(sc.target);
		sc.useBeam();
		sc.next(elapsed);
	}
	else if(sc.phase == first + 2 && !wait) {
		testCheck(sc.ship.orderCount == 0, "the collect order was refused");
		testLog("t=" + int(elapsed) + " tow, collect and beam were refused");
		sc.next(elapsed);
	}
	return false;
}

//A system with a planet or only an outpost of another empire, first in peace, then in a war.
bool runForeignSystem(TerritoryScenario& sc, double elapsed, bool outpost) {
	if(sc.phase == 0) {
		@sc.emp = getPeacefulAI();
		if(sc.emp is null || !findFreePlanet(sc)) {
			testLog("no fitting planet or empire on this map, test skipped");
			return true;
		}
		if(outpost)
			addOutpost(sc.reg, sc.emp, -0.5);
		else
			sc.planet.takeoverPlanet(sc.emp);
		place(sc, sc.reg, false);
		sc.next(elapsed);
		return false;
	}
	if(sc.isBroken(elapsed, 900.0)) {
		sc.setWar(false);
		return true;
	}
	if(sc.phase == 1) {
		//The planet mask follows a moment after the trade mask
		uint mask = outpost ? sc.reg.TradeMask : sc.reg.PlanetsMask;
		if(mask & sc.emp.mask != 0) {
			testCheck((sc.reg.PlanetsMask == 0) == outpost, "the system has " + (outpost ? "only an outpost" : "a planet"));
			sc.next(elapsed);
			//Client part: opens the right-click menu and checks the text
			testFocusCamera(sc.target, 700.0);
		}
		return elapsed > SETUP_TIME ? sc.stop("setup: the system got no owner") : false;
	}
	if(sc.phase == 2) {
		if(elapsed - sc.time < 3.0)
			return false;
		testScreenshot(outpost ? "tow_forbidden_outpost" : "tow_forbidden_planet");
		sc.next(elapsed);
		return false;
	}
	if(sc.phase < 6)
		return checkRefused(sc, elapsed, 3);
	if(sc.phase == 6) {
		sc.ship.addAutoCollectOrder();
		sc.next(elapsed);
		return false;
	}
	if(sc.phase == 7 || sc.phase == 8) {
		//Auto-collect leaves the artifact alone, first in peace, then in the war
		if(sc.cargo is sc.target || sc.held is sc.target)
			return sc.stop("Auto-collect takes the artifact of " + sc.emp.name);
		if(elapsed - sc.time < SKIP_TIME)
			return false;
		testCheck(isAutoCollecting(sc.ship), "Auto-collect is on");
		if(sc.phase == 7) {
			sc.setWar(true);
		}
		else {
			testLog("t=" + int(elapsed) + " Auto-collect left the artifact alone in peace and in the war");
			sc.ship.addTowOrder(sc.target, sc.away);
			gameSpeed = 5.0;
		}
		sc.next(elapsed);
		return false;
	}
	if(sc.phase == 9) {
		//In the war the manual tow works. Peace while the ship carries the artifact changes nothing.
		if(sc.held !is sc.target)
			return false;
		testLog("t=" + int(elapsed) + " the manual tow took the artifact in the war");
		gameSpeed = 1.0;
		sc.setWar(false);
		sc.next(elapsed);
		return false;
	}
	if(sc.phase == 10) {
		if(elapsed - sc.time < 4.0)
			return false;
		testCheck(sc.target.region is sc.reg, "the ship is still in the system");
		testCheck(sc.held is sc.target, "the ship still carries the artifact in peace");
		//The beam is a switch: the same call lets the object go
		sc.useBeam();
		sc.next(elapsed);
		return false;
	}
	if(elapsed - sc.time < 2.0)
		return false;
	if(sc.held is sc.target)
		return sc.stop("the beam did not let the artifact go, or took it again");
	if(elapsed - sc.time < SKIP_TIME)
		return false;
	testCheck(sc.cargo !is sc.target, "the order for the artifact ended");
	testLog("t=" + int(elapsed) + " released and not taken again");
	return sc.end();
}

TerritoryScenario foreignPlanet;
bool test_system_with_foreign_planet(double elapsed) {
	return runForeignSystem(foreignPlanet, elapsed, false);
}

TerritoryScenario foreignOutpost;
bool test_system_with_foreign_outpost(double elapsed) {
	return runForeignSystem(foreignOutpost, elapsed, true);
}

//Both empires have an outpost and nobody has a planet: Auto-collect takes the artifact.
TerritoryScenario shared;
bool test_shared_outposts(double elapsed) {
	TerritoryScenario@ sc = shared;
	if(sc.phase == 0) {
		@sc.emp = getPeacefulAI();
		array<Region@> free = getFreeRegions();
		if(sc.emp is null || free.length == 0) {
			testLog("no free system on this map, test skipped");
			return true;
		}
		addOutpost(free[0], sc.emp, -0.5);
		addOutpost(free[0], playerEmpire, -0.7);
		place(sc, free[0], false);
		sc.next(elapsed);
		return false;
	}
	if(sc.isBroken(elapsed, 300.0))
		return true;
	if(sc.phase == 1) {
		uint both = sc.emp.mask | playerEmpire.mask;
		if(sc.reg.TradeMask & both == both)
			sc.next(elapsed);
		return false;
	}
	if(sc.phase == 2) {
		if(startCollect(sc))
			sc.next(elapsed);
		return false;
	}
	if(sc.held !is sc.target)
		return false;
	testLog("t=" + int(elapsed) + " took the artifact in the shared system");
	testCheck(getTowBlocker(playerEmpire, sc.target) is null && getTowBlocker(sc.emp, sc.target) is null, "it is free for both empires");
	return sc.end();
}

//An asteroid with a mining base of another empire is refused in peace, in a system without an owner or in our
//home system. The game removes a mining base from a system with planets when its owner has no planet there and
//no planet or outpost in that system or next to it. So in our home system the empire needs an outpost next door.
bool runMiningBase(TerritoryScenario& sc, double elapsed, bool atHome) {
	if(sc.phase == 0) {
		@sc.emp = getPeacefulAI();
		if(sc.emp is null) {
			testLog("no peaceful empire, test skipped");
			return true;
		}
		Region@ home = getHome().region;
		array<Region@> free = getFreeRegions(atHome ? 1 : 3);
		bool adjacent = hasTradeAdjacent(sc.emp, home);
		testLog("home " + home.name + " of " + systemCount + " systems, " + sc.emp.name + " is "
			+ (adjacent ? "" : "not ") + "next to it, free systems: " + free.length);
		if(free.length == 0 && !(atHome && adjacent)) {
			testLog("no free system on this map, test skipped");
			return true;
		}
		removeTractors();
		vec3d pos;
		if(atHome) {
			if(free.length != 0)
				@sc.other = addOutpost(free[0], sc.emp, -0.5);
			@sc.reg = home;
			pos = getHome().position + (getHome().position - home.position).normalized() * 500.0;
		}
		else {
			@sc.reg = free[0];
			sc.reg.ExploredMask |= playerEmpire.mask;
			pos = getSide(sc.reg, 0.7);
		}
		@sc.target = resourceAsteroid(pos, sc.reg);
		@sc.ship = spawnTractor(pos + vec3d(0, 0, 80.0));
		sc.next(elapsed);
		return false;
	}
	if(sc.isBroken(elapsed, 300.0)) {
		sc.setWar(false);
		return true;
	}
	if(sc.phase == 1) {
		if(atHome && !hasTradeAdjacent(sc.emp, sc.reg))
			return elapsed > SETUP_TIME ? sc.stop("setup: no outpost next to the home system") : false;
		Asteroid@ roid = cast<Asteroid>(sc.target);
		roid.setup(sc.emp.planetList[0], sc.emp, roid.getAvailable(0));
		sc.next(elapsed);
		return false;
	}
	if(sc.phase == 2) {
		if(sc.target.owner is sc.emp)
			sc.next(elapsed);
		return elapsed > SETUP_TIME ? sc.stop("setup: no mining base") : false;
	}
	if(sc.phase < 7) {
		//Only the mining base makes the asteroid foreign, and it stays during all refusals
		if(sc.target.owner !is sc.emp)
			return sc.stop("setup: the mining base of " + sc.emp.name + " is gone");
		if(getTerritoryOwner(playerEmpire, sc.reg, true) !is null)
			return sc.stop("setup: the system belongs to another empire");
	}
	if(sc.phase < 6)
		return checkRefused(sc, elapsed, 3);
	if(sc.phase == 6) {
		sc.setWar(true);
		sc.ship.addTowOrder(sc.target, sc.away);
		sc.next(elapsed);
		return false;
	}
	if(sc.held !is sc.target)
		return false;
	testLog("t=" + int(elapsed) + " the manual tow took the asteroid in the war");
	return sc.end();
}

TerritoryScenario freeBase;
bool test_foreign_mining_base(double elapsed) {
	return runMiningBase(freeBase, elapsed, false);
}

TerritoryScenario homeBase;
bool test_foreign_mining_base_at_home(double elapsed) {
	return runMiningBase(homeBase, elapsed, true);
}

//The same rule holds for an AI empire in our home system.
TerritoryScenario byAI;
bool test_ai_cannot_take_from_player(double elapsed) {
	TerritoryScenario@ sc = byAI;
	if(sc.phase == 0) {
		@sc.emp = getPeacefulAI();
		const Design@ dsg = sc.emp is null ? null : sc.emp.getDesign("Tractor");
		if(dsg is null) {
			testLog("no peaceful empire with a tractor design, test skipped");
			return true;
		}
		removeTractors();
		@sc.reg = getHome().region;
		vec3d pos = getSide(sc.reg, 0.8);
		@sc.target = createArtifact(pos, getArtifactType("RevenantCore"), sc.reg);
		@sc.ship = createShip(pos + vec3d(0, 0, 80.0), dsg, sc.emp, free=true);
		sc.target.donatedVision |= sc.emp.mask;
		sc.next(elapsed);
		return false;
	}
	if(sc.isBroken(elapsed, 300.0))
		return true;
	sc.target.donatedVision |= sc.emp.mask;
	if(sc.held is sc.target || sc.cargo is sc.target)
		return sc.stop("the AI ship takes the artifact of the player");
	if(sc.phase == 1) {
		if(getTractorAbilityId(sc.ship) == -1)
			return false;
		testCheck(getTowBlocker(sc.emp, sc.target) is playerEmpire, "the artifact belongs to the player");
		sc.ship.addTowOrder(sc.target, sc.away);
		sc.useBeam();
		sc.next(elapsed);
		return false;
	}
	if(sc.phase == 2 && elapsed - sc.time > REFUSE_TIME) {
		sc.ship.addAutoCollectOrder();
		sc.next(elapsed);
		return false;
	}
	if(sc.phase == 3 && elapsed - sc.time > SKIP_TIME) {
		testLog("t=" + int(elapsed) + " the AI ship left the artifact alone, orders: " + sc.ship.orderCount);
		return sc.end();
	}
	return false;
}

//A manual tow in a war ends when the empires make peace before the pickup.
TerritoryScenario peace;
bool test_peace_before_pickup(double elapsed) {
	TerritoryScenario@ sc = peace;
	if(sc.phase == 0) {
		@sc.emp = getPeacefulAI();
		if(sc.emp is null || !findFreePlanet(sc)) {
			testLog("no fitting planet or empire on this map, test skipped");
			return true;
		}
		sc.planet.takeoverPlanet(sc.emp);
		place(sc, sc.reg, true);
		sc.next(elapsed);
		return false;
	}
	if(sc.isBroken(elapsed, 300.0)) {
		sc.setWar(false);
		return true;
	}
	if(sc.phase == 1) {
		if(sc.reg.TradeMask & sc.emp.mask == 0 || getTractorAbilityId(sc.ship) == -1)
			return false;
		sc.setWar(true);
		sc.ship.addTowOrder(sc.target, sc.away);
		sc.next(elapsed);
		return false;
	}
	if(sc.phase == 2) {
		if(elapsed - sc.time < 5.0)
			return false;
		testCheck(sc.cargo is sc.target, "the ship has the tow order in the war");
		testCheck(sc.held is null, "the ship is still on its way");
		sc.setWar(false);
		sc.next(elapsed);
		return false;
	}
	if(sc.ship.orderCount != 0)
		return elapsed - sc.time > REFUSE_TIME ? sc.stop("the tow order goes on in peace") : false;
	testLog("t=" + int(elapsed) + " the order ended " + (elapsed - sc.time) + " s after the peace");
	testCheck(sc.held is null, "the ship holds nothing");
	return sc.end();
}
