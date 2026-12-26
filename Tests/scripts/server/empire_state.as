// A known state of the player's empire for one test.
//
// The tests of one file share one game, so money, labor and orbitals of earlier tests are still
// there. A test calls takeEmpireState() before it starts and restoreEmpireState() when it ends:
// then it does not depend on earlier tests and does not change later ones.
import orbitals;
import resources;

const int RICH_BUDGET = 1000000;

bool stateTaken = false;
int budgetBefore = 0;
int budgetChange = 0;
double energyBefore = 0;
double ftlBefore = 0;
int influenceBefore = 0;

//The budget cycle does not end in the next seconds. A new cycle replaces the budget, so a test
//that measures money waits for this. The game runs faster until then.
bool hasBudgetTime(double seconds) {
	bool enough = playerEmpire.BudgetCycle - playerEmpire.BudgetTimer > seconds;
	gameSpeed = enough ? 1.0 : 10.0;
	return enough;
}

//A full budget now, exactly this budget in the next cycle (it decides how much the empire can
//borrow), no stored labor and an empty queue in the homeworld.
void takeEmpireState(int nextBudget = 300) {
	if(stateTaken)
		restoreEmpireState();
	stateTaken = true;
	budgetBefore = playerEmpire.RemainingBudget;
	energyBefore = playerEmpire.EnergyStored;
	ftlBefore = playerEmpire.FTLStored;
	influenceBefore = playerEmpire.Influence;

	//Debts count in EstNextBudget, so first the budget of this cycle
	playerEmpire.modRemainingBudget(RICH_BUDGET - playerEmpire.RemainingBudget);
	budgetChange = nextBudget - playerEmpire.EstNextBudget;
	playerEmpire.modTotalBudget(budgetChange, MoT_Misc);

	Planet@ home = playerEmpire.planetList[0];
	while(home.constructionCount != 0)
		home.cancelConstruction(home.constructionID[0]);
	home.setRepeating(false);
	home.modStoredLabor(-home.currentLaborStored);
}

void restoreEmpireState() {
	if(!stateTaken)
		return;
	stateTaken = false;
	playerEmpire.modRemainingBudget(budgetBefore - playerEmpire.RemainingBudget);
	playerEmpire.modTotalBudget(-budgetChange, MoT_Misc);
	playerEmpire.modEnergyStored(energyBefore - playerEmpire.EnergyStored);
	playerEmpire.modFTLStored(ftlBefore - playerEmpire.FTLStored);
	playerEmpire.modInfluence(influenceBefore - playerEmpire.Influence);
}

//Orbitals of this type that an earlier test left behind
void destroyOwnOrbitals(const string& ident) {
	auto@ def = getOrbitalModule(ident);
	DataList@ objs = playerEmpire.getOrbitals();
	Object@ obj;
	array<Orbital@> found;
	while(receive(objs, obj)) {
		Orbital@ orb = cast<Orbital>(obj);
		if(orb !is null && orb.valid && orb.coreModule == def.id)
			found.insertLast(orb);
	}
	for(uint i = 0, cnt = found.length; i < cnt; ++i)
		found[i].destroy();
}
