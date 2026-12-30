// How AI empires colonize with the two races that cannot send colony ships: Mechanoid and Star Children.
// The game settings of the test mod give these races to the player and an AI empire when this file runs.
import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.Colonization;
import empire_ai.weasel.Resources;
import settings.game_settings;
import systems;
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
		gameSpeed = 20.0;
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
	if(elapsed > 1000.0) {
		testFail("the mothership never used its drive, FTL " + int(nylli.FTLStored) + " of " + int(nylli.FTLCapacity)
			+ ", planets " + nylliPlanets + " -> " + nylli.planetCount);
		return true;
	}
	return false;
}

//Mechanoids need a new person for every colony. The test runs the parts of its own AI that settle
//planets for the empire of the player, and takes all free money away, like flagships do. The AI must
//still pay for the people, and settle the planet whose resource it needs before the others.
final class SettleStage {
	AI@ ai;
	Colonization@ colonization;
	array<Planet@> targets;
	//In the order they were settled. The AI may give a planet up later, for example one that only has food
	array<Planet@> settled;
	Planet@ needed;
	double readyAt = 0, cycle = -1;
	bool ordered = false;

	void begin() {
		@ai = AI();
		EmpireSettings settings;
		ai.init(playerEmpire, settings);
		ai.init(playerEmpire);
		@colonization = cast<Colonization>(ai.colonization);
		readyAt = gameTime + 30.0;
	}

	//Colonies without a resource that the empire asked for come first in the list, the needed one is last
	bool order() {
		Planet@ home = playerEmpire.Homeworld;
		while(targets.length < 3) {
			Planet@ best;
			for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
				Region@ reg = getSystem(i).object;
				for(uint n = 0, ncnt = reg.planetCount; n < ncnt; ++n) {
					Planet@ pl = reg.planets[n];
					if(pl is null || pl.owner.valid || pl.quarantined || targets.find(pl) != -1)
						continue;
					if(best is null || pl.position.distanceTo(home.position) < best.position.distanceTo(home.position))
						@best = pl;
				}
			}
			if(best is null)
				return false;
			targets.insertLast(best);
		}
		@needed = targets[2];
		for(uint i = 0; i < targets.length; ++i) {
			auto@ data = colonization.colonize(targets[i]);
			if(targets[i] is needed) {
				ColonizeQueue queue;
				@queue.spec = ResourceSpec();
				@queue.target = needed;
				@queue.step = data;
				colonization.queue.insertLast(queue);
			}
		}
		//An empire starts with more people than its homeworld can hold. Take them away, so that nobody is to spare
		home.addPopulation(double(home.maxPopulation) - home.population);
		return true;
	}

	void think(double time) {
		array<IAIComponent@> parts = {ai.budget, ai.planets, ai.construction, ai.race};
		if(playerEmpire.BudgetCycleId != cycle) {
			for(uint i = 0; i < parts.length; ++i)
				parts[i].turn();
			cycle = playerEmpire.BudgetCycleId;
		}
		if(ordered && playerEmpire.RemainingBudget > 0)
			playerEmpire.addBonusBudget(-playerEmpire.RemainingBudget - 50);
		for(uint i = 0; i < parts.length; ++i)
			parts[i].tick(time);
		for(uint i = 0; i < parts.length; ++i)
			parts[i].focusTick(time);
	}
};

SettleStage@ settle;
double lastThought = 0;
bool test_mechanoid_pays_for_people_without_free_money(double elapsed) {
	if(settle is null) {
		gameSpeed = 10.0;
		//Enough income that the empire may borrow
		playerEmpire.modTotalBudget(+1500, MoT_Misc);
		@settle = SettleStage();
		settle.begin();
		lastThought = gameTime;
		return false;
	}
	if(gameTime < lastThought + 1.0)
		return false;
	settle.think(gameTime - lastThought);
	lastThought = gameTime;
	if(!settle.ordered) {
		if(gameTime < settle.readyAt)
			return false;
		settle.ordered = true;
		if(!settle.order()) {
			testFail("not enough free planets");
			return true;
		}
	}

	for(uint i = 0; i < settle.targets.length; ++i) {
		Planet@ pl = settle.targets[i];
		if(pl.owner !is playerEmpire || settle.settled.find(pl) != -1)
			continue;
		settle.settled.insertLast(pl);
		testLog("after " + int(gameTime - settle.readyAt) + " seconds: " + pl.name + " is settled, money " + playerEmpire.RemainingBudget);
		if(settle.settled.length == 1)
			testCheck(pl is settle.needed, "the planet with the needed resource is settled first");
	}
	//The first person is one that the homeworld does not need for its level, the others have to be paid
	if(settle.settled.length == settle.targets.length)
		return true;
	if(gameTime > settle.readyAt + 900.0) {
		testFail("only " + settle.settled.length + " of " + settle.targets.length + " planets settled in 15 minutes, population "
			+ playerEmpire.Homeworld.population + " of " + playerEmpire.Homeworld.maxPopulation + ", money " + playerEmpire.RemainingBudget
			+ ", FTL " + int(playerEmpire.FTLStored));
		return true;
	}
	return false;
}
