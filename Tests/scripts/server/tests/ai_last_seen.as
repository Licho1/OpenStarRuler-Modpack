// The AI plans its attacks with the planet level that it saw last. A level that changes out of sight changes nothing until the
// planet is seen again, also after loading a saved game.
// The test runs its own AI for the empire of the player, so it can look inside.
// @run save
// @run loaded -LoadSave ai_last_seen
import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.AttackPlanner;
import settings.game_settings;

import planet_levels;

final class Look {
	AI@ ai;
	Planet@ target;
	uint phase = 0;
	double phaseAt = 0, hiddenAt = 0;
	uint level = 0;
	double value = 0, loss = 0, capture = 0;
	int facing = 0;

	void begin() {
		@ai = AI();
		EmpireSettings settings;
		ai.init(playerEmpire, settings);
		ai.init(playerEmpire);
		for(uint i = 0, cnt = getEmpireCount(); i < cnt && target is null; ++i) {
			Empire@ emp = getEmpire(i);
			if(emp.valid && emp.major && emp !is playerEmpire && emp.planetCount > 0)
				@target = emp.planetList[0];
		}
	}

	void next(double elapsed, const string& what) {
		phase += 1;
		phaseAt = elapsed;
		testLog("t=" + int(elapsed) + " " + what + ": real level " + target.level + ", known level "
			+ target.visibleLevelToEmp(playerEmpire) + ", visible " + target.isVisibleTo(playerEmpire) + ", " + text());
	}

	string text() {
		return "value " + int(enemyPlanetValue(ai, target)) + ", capture " + int(seconds()) + " s, loyalty "
			+ seenLoyaltyFacing(playerEmpire, target);
	}

	double seconds() {
		return captureSeconds(target, seenBaseLoyalty(playerEmpire, target));
	}

	void remember() {
		level = target.visibleLevelToEmp(playerEmpire);
		value = enemyPlanetValue(ai, target);
		loss = enemyPlanetLoss(ai, target);
		capture = seconds();
		facing = seenLoyaltyFacing(playerEmpire, target);
	}

	bool isSame() {
		return target.visibleLevelToEmp(playerEmpire) == level && enemyPlanetValue(ai, target) == value
			&& enemyPlanetLoss(ai, target) == loss && seconds() == capture;
	}

	bool late(double elapsed, double limit, const string& what) {
		if(elapsed - phaseAt < limit)
			return false;
		testFail(what);
		return true;
	}
};

Look sv;
bool test_save(double elapsed) {
	if(testFilter.findFirst("ai_last_seen") < 0 || isLoadedSave)
		return true;
	if(playerEmpire.planetCount == 0 || elapsed < 5.0)
		return elapsed > 30.0;
	switch(sv.phase) {
		case 0:
			sv.begin();
			if(sv.target is null) {
				testFail("no enemy planet");
				return true;
			}
			testCheck(sv.target.level > 0, "the enemy home planet has a level");
			sv.next(elapsed, "begin");
		break;
		case 1:
			sv.target.donatedVision |= playerEmpire.mask;
			if(!sv.target.isVisibleTo(playerEmpire) || elapsed - sv.phaseAt < 3.0)
				return sv.late(elapsed, 20.0, "the planet does not become visible");
			sv.remember();
			testCheck(sv.level == sv.target.level, "in sight the level is the real one");
			testCheck(sv.capture == captureSeconds(sv.target), "in sight the capture time is the real one");
			sv.next(elapsed, "seen");
		break;
		case 2:
			if(sv.target.isVisibleTo(playerEmpire)) {
				sv.hiddenAt = elapsed;
				return sv.late(elapsed, 60.0, "the planet stays visible");
			}
			//A planet stores what was seen once per second
			if(elapsed - sv.hiddenAt < 3.0)
				return false;
			//The modifiers of its empire are not known now
			sv.capture = sv.seconds();
			testCheck(sv.isSame(), "nothing changes when the planet is out of sight: " + sv.text());
			sv.target.maxLevel = 0;
			sv.next(elapsed, "hidden");
		break;
		case 3:
			if(sv.target.level != 0)
				return sv.late(elapsed, 20.0, "the level does not change");
			if(elapsed - sv.phaseAt < 5.0)
				return false;
			testCheck(!sv.target.isVisibleTo(playerEmpire), "the planet is still out of sight");
			testCheck(sv.isSame(), "a level that drops out of sight is not known: " + sv.text());
			testFocusCamera(sv.target);
			sv.next(elapsed, "saving");
		break;
		case 4:
			return elapsed - sv.phaseAt > 5.0;
	}
	return false;
}

Look ld;
bool test_loaded(double elapsed) {
	if(testFilter.findFirst("ai_last_seen.loaded") >= 0 && !isLoadedSave) {
		testFail("the save of the first game is missing");
		return true;
	}
	if(testFilter.findFirst("ai_last_seen") < 0 || !isLoadedSave)
		return true;
	if(elapsed < 3.0)
		return false;
	switch(ld.phase) {
		case 0:
			ld.begin();
			ld.remember();
			testCheck(ld.target.level == 0 && !ld.target.isVisibleTo(playerEmpire), "loaded: the level is 0 and out of sight");
			testCheck(ld.level > 0, "loaded: the last seen level is remembered");
			testCheck(ld.loss > 0, "loaded: the planet counts with the last seen level");
			ld.next(elapsed, "loaded");
		break;
		case 1:
			ld.target.donatedVision |= playerEmpire.mask;
			if(!ld.target.isVisibleTo(playerEmpire) || elapsed - ld.phaseAt < 3.0)
				return ld.late(elapsed, 20.0, "loaded: the planet does not become visible");
			testCheck(ld.target.visibleLevelToEmp(playerEmpire) == 0, "loaded: the new level is known when the planet is seen");
			testCheck(enemyPlanetLoss(ld.ai, ld.target) < ld.loss, "loaded: the planet is worth less now");
			ld.next(elapsed, "seen again");
		break;
		case 2:
			if(ld.target.isVisibleTo(playerEmpire)) {
				ld.hiddenAt = elapsed;
				return ld.late(elapsed, 60.0, "loaded: the planet stays visible");
			}
			if(elapsed - ld.hiddenAt < 3.0)
				return false;
			ld.target.maxLevel = 5;
			ld.next(elapsed, "hidden again");
		break;
		case 3:
			if(ld.target.level == 0)
				return ld.late(elapsed, 60.0, "loaded: the level does not rise");
			testCheck(ld.target.visibleLevelToEmp(playerEmpire) == 0, "loaded: a level that rises out of sight is not known");
			testCheck(enemyPlanetLoss(ld.ai, ld.target) == 0, "loaded: the planet is not worth more");
			ld.next(elapsed, "level is back");
			return true;
	}
	return false;
}
