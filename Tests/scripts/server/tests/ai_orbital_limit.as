// The AI does not get stuck on an orbital that the server refuses (shared/orbital_limits.as).
// The test runs its own AI for the empire of the player, so it can look inside.
import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.Construction;
import empire_ai.weasel.Budget;
import settings.game_settings;
import orbitals;
import object_creation;
import systems;

AI@ ai;
Construction@ construction;
Budget@ budget;
BuildOrbital@ request;
BuildOrbital@ other;
Orbital@ blocker;
uint step = 0;
double stepAt = 0.0;
int freeBefore = 0;

void next(double elapsed) {
	step += 1;
	stepAt = elapsed;
}

vec3d inHome(double x) {
	Region@ reg = playerEmpire.planetList[0].region;
	return reg.position + vec3d(reg.radius * x, 0, 0);
}

uint countOrbitals(const OrbitalModule@ def) {
	uint count = 0;
	DataList@ objs = playerEmpire.getOrbitals();
	Object@ obj;
	while(receive(objs, obj)) {
		Orbital@ orb = cast<Orbital>(obj);
		if(orb !is null && orb.valid && orb.coreModule == def.id)
			++count;
	}
	return count;
}

void destroyOrbitals(const OrbitalModule@ def) {
	DataList@ objs = playerEmpire.getOrbitals();
	Object@ obj;
	while(receive(objs, obj)) {
		Orbital@ orb = cast<Orbital>(obj);
		if(orb !is null && orb.valid && orb.coreModule == def.id)
			orb.destroy();
	}
}

bool isWaiting(AllocateConstruction@ alloc) {
	for(uint i = 0, cnt = construction.allocations.length; i < cnt; ++i) {
		if(construction.allocations[i] is alloc)
			return true;
	}
	return false;
}

bool isActive(AllocateConstruction@ alloc) {
	for(uint i = 0, cnt = construction.factories.length; i < cnt; ++i) {
		if(construction.factories[i].active is alloc)
			return true;
	}
	return false;
}

BuildOrbital@ ask(const OrbitalModule@ def, double x) {
	return construction.buildOrbital(def, inHome(x), 5.0, true, BT_Infrastructure);
}

//Only the parts that build. The rest of the AI would order other things in between.
void runAI(double time) {
	budget.tick(time);
	construction.tick(time);
	construction.focusTick(time);
}

bool test_refused_order_is_dropped(double elapsed) {
	if(playerEmpire.planetCount == 0)
		return elapsed > 30.0;
	Planet@ home = playerEmpire.planetList[0];
	const OrbitalModule@ outpost = getOrbitalModule("TradeOutpost");
	const OrbitalModule@ yard = getOrbitalModule("Shipyard");
	double inStep = elapsed - stepAt;
	if(step != 0)
		runAI(0.25);
	switch(step) {
		case 0: {
			if(elapsed < 5.0)
				return false;
			home.canBuildOrbitals = true;
			while(home.constructionCount != 0)
				home.cancelConstruction(home.constructionID[0]);
			playerEmpire.modRemainingBudget(100000);
			home.modLaborIncome(+20.0);
			@ai = AI();
			EmpireSettings settings;
			ai.init(playerEmpire, settings);
			ai.init(playerEmpire);
			for(uint i = 0; i < ai.components.length; ++i)
				ai.components[i].start();
			@construction = cast<Construction>(ai.construction);
			@budget = cast<Budget>(ai.budget);
			for(uint i = 0; i < ai.components.length; ++i)
				ai.components[i].focusTick(0.25);
			budget.turn();
			budget.checkedMilitarySpending = true;
			testCheck(ai.defs.TradeOutpost is outpost, "the AI uses the limited outpost");
			testCheck(construction.factories.length != 0, "the AI knows its factory");

			//The empire already builds an outpost here
			@blocker = createOrbital(inHome(0.5), outpost, playerEmpire, disabled=true);
			freeBefore = budget.spendable(BT_Infrastructure);
			@request = ask(outpost, 0.6);
			next(elapsed);
		} break;
		case 1:
			if(!request.completed) {
				if(inStep < 20.0)
					return false;
				testFail("the request waits forever");
				return true;
			}
			testCheck(!request.started && !isWaiting(request) && !isActive(request), "the request is dropped before it is ordered");
			testCheck(budget.spendable(BT_Infrastructure) == freeBefore, "no money stays reserved: " + budget.spendable(BT_Infrastructure) + " / " + freeBefore);
			testCheck(countOrbitals(outpost) == 1 && home.constructionCount == 0, "nothing is ordered");

			//The AI goes on with something else
			@other = ask(yard, 0.4);
			next(elapsed);
		break;
		case 2:
			if(!other.completed) {
				if(inStep < 60.0)
					return false;
				testFail("the shipyard is not built, started: " + other.started);
				return true;
			}
			testCheck(other.started && countOrbitals(yard) == 1, "the AI builds a shipyard after the refused outpost");
			blocker.destroy();
			next(elapsed);
		break;
		case 3:
			if(inStep < 2.0)
				return false;
			//The money is already given to the request when the other outpost appears
			freeBefore = budget.spendable(BT_Infrastructure);
			@request = ask(outpost, 0.6);
			for(uint i = 0; i < 100 && (request.alloc is null || !request.alloc.allocated); ++i) {
				if(request.alloc is null)
					construction.focusTick(0.25);
				else
					budget.tick(0.25);
			}
			testCheck(request.alloc !is null && request.alloc.allocated && !request.started, "the request has its money");
			testCheck(budget.spendable(BT_Infrastructure) < freeBefore, "the money is reserved");
			@blocker = createOrbital(inHome(0.5), outpost, playerEmpire, disabled=true);
			next(elapsed);
		break;
		case 4:
			if(inStep < 2.0)
				return false;
			testCheck(request.completed && !request.started && !isWaiting(request) && !isActive(request), "the request with money is dropped");
			testCheck(budget.spendable(BT_Infrastructure) == freeBefore, "its money is free again: " + budget.spendable(BT_Infrastructure) + " / " + freeBefore);
			blocker.destroy();
			next(elapsed);
		break;
		case 5:
			if(inStep < 2.0)
				return false;
			//A normal order is not dropped by its own orbital
			@request = ask(outpost, 0.6);
			next(elapsed);
		break;
		case 6:
			if(!request.completed) {
				if(inStep < 60.0)
					return false;
				testFail("the outpost is not built, started: " + request.started);
				return true;
			}
			testCheck(request.started && countOrbitals(outpost) == 1, "the first outpost is built");
			testCheck(budget.spendable(BT_Infrastructure) < freeBefore, "its money stays spent");
			destroyOrbitals(outpost);
			destroyOrbitals(yard);
			home.modLaborIncome(-20.0);
			return true;
	}
	return false;
}
