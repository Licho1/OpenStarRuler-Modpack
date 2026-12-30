// How AI empires colonize with the two races that cannot send colony ships: Mechanoid and Star Children.
// The game settings of the test mod give these races to the AI empires when this file runs.
import orders;
from traits import getTraitID;
import resources;
from empire import ai_full_speed;

Empire@ empireWithTrait(const string& name) {
	for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
		Empire@ emp = getEmpire(i);
		if(emp.valid && emp.major && emp !is playerEmpire && emp.hasTrait(getTraitID(name)))
			return emp;
	}
	return null;
}

Ship@ findMothership(Empire@ emp) {
	auto@ data = emp.getFlagships();
	Object@ obj;
	Ship@ found;
	while(receive(data, obj)) {
		Ship@ ship = cast<Ship>(obj);
		if(ship !is null && ship.valid && ship.blueprint.design.hasTag(ST_Mothership))
			@found = ship;
	}
	return found;
}

//Star Children colonize with one mothership. It has its own slipstream drive and the FTL
//storage is full from the start, so it must jump to far planets instead of flying for minutes.
Empire@ nylli;
uint nylliPlanets = 0;
bool test_mothership_jumps_to_colonies(double elapsed) {
	if(elapsed == 0) {
		ai_full_speed.value = 1.0;
		gameSpeed = 10.0;
		@nylli = empireWithTrait("StarChildren");
		if(nylli is null) {
			testFail("no AI empire with the race Star Children");
			return true;
		}
		nylliPlanets = nylli.planetCount;
	}
	Ship@ ship = findMothership(nylli);
	if(ship is null) {
		if(elapsed < 60.0)
			return false;
		testFail("the AI has no mothership");
		return true;
	}
	if(ship.orderCount > 0 && ship.orderType[0] == OT_Slipstream) {
		testLog("game time " + int(gameTime) + ": the mothership opens a slipstream, FTL " + int(nylli.FTLStored));
		return true;
	}
	if(elapsed > 1200.0) {
		testFail("the mothership never used its drive, FTL " + int(nylli.FTLStored) + " of " + int(nylli.FTLCapacity)
			+ ", planets " + nylliPlanets + " -> " + nylli.planetCount);
		return true;
	}
	return false;
}

//Mechanoids need new population for every colony. Other orders take all money right after the
//budget cycle starts: the test takes it away all the time. The AI must still pay for the
//population of the planets that wait, and so get new planets.
Empire@ mono;
uint monoPlanets = 0;
double monoStart = 0;
bool test_mechanoid_colonizes_without_free_money(double elapsed) {
	if(elapsed == 0) {
		ai_full_speed.value = 1.0;
		gameSpeed = 10.0;
		@mono = empireWithTrait("Mechanoid");
		if(mono is null) {
			testFail("no AI empire with the race Mechanoid");
			return true;
		}
		//Enough income that the AI may borrow
		mono.modTotalBudget(+1500, MoT_Misc);
		monoStart = gameTime + 200.0;
		return false;
	}
	if(gameTime < monoStart) {
		monoPlanets = mono.planetCount;
		return false;
	}
	if(mono.RemainingBudget > 0)
		mono.addBonusBudget(-mono.RemainingBudget - 50);

	if(mono.planetCount >= monoPlanets + 3) {
		testLog("game time " + int(gameTime) + ": planets " + monoPlanets + " -> " + mono.planetCount);
		return true;
	}
	if(gameTime > monoStart + 720.0) {
		testFail("planets " + monoPlanets + " -> " + mono.planetCount + " in 12 minutes, money " + mono.RemainingBudget);
		return true;
	}
	return false;
}
