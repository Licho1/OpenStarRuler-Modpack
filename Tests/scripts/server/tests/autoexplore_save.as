// Auto-explore in a saved game. Needs two runs with the same profile folder:
//   .\tools\run-tests.ps1 -Filter autoexplore_save.save -ProfileDir <dir>
//   .\tools\run-tests.ps1 -Filter autoexplore_save.loaded -ProfileDir <dir> -LoadSave autoexplore
// In a run of all tests both tests do nothing.
import systems;
import orders;
import saving;
import tests.autoexplore_idle;

IdleTest sv;
bool test_save(double elapsed) {
	if(testFilter.findFirst("autoexplore_save") < 0 || isLoadedSave)
		return true;
	if(homeRegion() is null)
		return elapsed > 10.0;
	if(!sv.ready())
		return false;
	if(sv.phase == 0) {
		sv.begin("save");
		homeRegion().SweptMask |= me();
		homeRegion().FogDangerMask |= me();
		sv.make("");
		sv.add(spawnScout(vec3d()));
		sv.add(spawnScout(vec3d(150, 0, 0)));
		sv.next(elapsed);
	}
	else if(sv.phase == 1) {
		if(sv.ships[0].region is null || sv.ships[1].region is null)
			return false;
		sv.ships[0].addAutoExploreOrder(true);
		sv.next(elapsed, "first scout ordered");
	}
	else if(sv.phase == 2) {
		if(!isClaimed(sv.target))
			return sv.late(elapsed, 60.0, "the first scout did not start");
		sv.ships[1].addAutoExploreOrder(true);
		sv.next(elapsed, "second scout ordered");
	}
	else if(sv.phase == 3) {
		if(elapsed - sv.phaseAt < 5.0)
			return false;
		gameSpeed = 1.0;
		testCheck(sv.target.SeenMask & me() == 0, "save: the first scout is on its way");
		testCheck(exploring(sv.ships[1]), "save: the second scout waits");
		testFocusCamera(sv.ships[0]);
		sv.next(elapsed, "saving");
	}
	else if(sv.phase == 4) {
		return elapsed - sv.phaseAt > 5.0;
	}
	return false;
}

IdleTest ld;
bool test_loaded(double elapsed) {
	if(testFilter.findFirst("autoexplore_save") < 0 || !isLoadedSave)
		return true;
	if(!ld.ready())
		return false;
	if(ld.phase == 0) {
		ld.label = "loaded";
		@ld.target = getSystem(systemCount - 1).object;
		array<Object@>@ objs = findInBox(homeRegion().position - vec3d(20000.0), homeRegion().position + vec3d(20000.0), me());
		for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
			Ship@ ship = cast<Ship>(objs[i]);
			if(ship !is null && ship.hasLeaderAI && ship.name == "Scout")
				testLog("loaded: " + info(ship) + " last order=" + (ship.orderCount == 0 ? -1 : int(ship.orderType[ship.orderCount - 1])));
			if(ship !is null && ship.hasLeaderAI && ship.orderCount > 0 && ship.orderType[ship.orderCount - 1] == OT_AutoExplore)
				ld.add(ship);
		}
		testCheck(ld.ships.length == 2, "loaded: both scouts are still on auto-explore: " + ld.ships.length);
		testCheck(homeRegion().SweptMask.value & me() != 0, "loaded: searched foggy systems are remembered");
		testCheck(homeRegion().FogDangerMask.value & me() != 0, "loaded: dangerous foggy systems are remembered");
		testCheck(isClaimed(ld.target) && ld.target.SeenMask & me() == 0, "loaded: the system is claimed and not explored");
		if(ld.ships.length != 2)
			return true;
		gameSpeed = 10.0;
		ld.next(elapsed);
	}
	else if(ld.phase == 1) {
		if(ld.target.SeenMask & me() == 0)
			return ld.late(elapsed, 400.0, "the system was not explored");
		ld.next(elapsed, "explored");
	}
	else if(ld.phase == 2) {
		if(elapsed - ld.phaseAt < 20.0)
			return false;
		testCheck(!isClaimed(ld.target), "loaded: the claim has ended");
		ld.make("");
		ld.next(elapsed);
	}
	else if(ld.phase == 3) {
		if(ld.target.SeenMask & me() == 0)
			return ld.late(elapsed, 400.0, "a waiting scout did not explore the new system");
		ld.next(elapsed, "new system explored");
		return true;
	}
	return false;
}
