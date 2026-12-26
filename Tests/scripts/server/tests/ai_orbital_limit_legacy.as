// The legacy AI ends an order for an orbital that the server refuses (shared/orbital_limits.as).
import empire_ai.BasicAI;
import empire_state;
import orbitals;
import object_creation;
import systems;
import orbital_limits;

BasicAI@ ai;
BuildOrbital@ action;
Orbital@ blocker;
uint step = 0;
double stepAt = 0.0;

bool test_refused_order_ends(double elapsed) {
	if(playerEmpire.planetCount == 0)
		return elapsed > 30.0;
	Planet@ home = playerEmpire.planetList[0];
	Region@ region = home.region;
	auto@ def = getOrbitalModule("TradeOutpost");
	double inStep = elapsed - stepAt;
	switch(step) {
		case 0:
			if(elapsed < 5.0)
				return false;
			home.canBuildOrbitals = true;
			takeEmpireState();
			destroyOwnOrbitals("TradeOutpost");
			home.modLaborIncome(+1.0);
			@ai = BasicAI();
			@ai.empire = playerEmpire;
			ai.factories.insertLast(home);
			@blocker = createOrbital(region.position + vec3d(region.radius * 0.5, 0, 0), def, playerEmpire, disabled=true);
			step = 1;
			stepAt = elapsed;
		break;
		case 1:
			if(inStep < 2.0)
				return false;
			@action = BuildOrbital(region, OT_TradeOutpost);
			testCheck(action.perform(ai), "the action ends, so the AI does not wait for it");
			testCheck(action.builder is null, "no factory is reserved");
			blocker.destroy();
			step = 2;
			stepAt = elapsed;
		break;
		case 2:
			if(inStep < 2.0)
				return false;
			testCheck(home.constructionCount == 0, "nothing was ordered");
			@action = BuildOrbital(region, OT_TradeOutpost);
			testCheck(!action.perform(ai), "the action waits for its outpost");
			testCheck(action.builder !is null, "the outpost is ordered when there is room");
			step = 3;
			stepAt = elapsed;
		break;
		case 3:
			if(inStep < 1.0)
				return false;
			//Stored labor can finish it at once
			testCheck(getReachedLimit(playerEmpire, def, region.position) != -1, "the outpost is built or under construction");
			while(home.constructionCount != 0)
				home.cancelConstruction(home.constructionID[0]);
			home.modLaborIncome(-1.0);
			destroyOwnOrbitals("TradeOutpost");
			restoreEmpireState();
			return true;
	}
	return false;
}
