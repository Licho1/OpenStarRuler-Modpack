// Salvage
// -------
// Builds tractor ships and gives them the Auto-collect order (orders.TowOrder).
// The order finds free artifacts and asteroids outside our systems and tows
// them to our planets. Artifacts in our systems are then used by Energy.
//

import empire_ai.weasel.WeaselAI;

import empire_ai.weasel.Fleets;
import empire_ai.weasel.Systems;
import empire_ai.weasel.Construction;
import empire_ai.weasel.Budget;
import empire_ai.weasel.Colonization;

import orders;
import tractor_tow;
from traits import getTraitID;
import tow_territory;

//Name of the default design the AI builds as a tractor ship.
const string SALVAGE_DESIGN = "Tractor";
//The AI does not build tractor ships before this game time (seconds).
const double SALVAGE_START_TIME = 4.0 * 60.0;
//Seconds to wait before a lost tractor ship is replaced.
const double SALVAGE_REBUILD_DELAY = 5.0 * 60.0;
//Only cargo this many system jumps from our space counts as work.
const int SALVAGE_MAX_HOPS = 5;
//With this much known cargo, the AI keeps a second tractor ship.
const uint SALVAGE_SECOND_SHIP_CARGO = 6;

//Whether a ship design is a tractor ship that the salvage component manages:
//it has a tractor beam, is not a mothership and has almost no weapons.
bool isSalvageDesign(const Design@ dsg) {
	if(dsg is null)
		return false;
	if(!dsg.hasSubsystem(subsystem::TractorBeam))
		return false;
	if(dsg.hasTag(ST_Mothership))
		return false;
	if(dsg.total(SV_DPS) > 0.1 * dsg.size)
		return false;
	return true;
}

bool hasTowOrder(Object@ obj) {
	if(obj is null || !obj.hasLeaderAI || obj.orderCount == 0)
		return false;
	return isTowOrder(obj.orderType[0]);
}

//A tractor ship that runs Auto-collect for as long as it lives.
class SalvageMission : Mission {
	double nextIssue = 0;

	void save(Fleets& fleets, SaveFile& file) override {
	}

	void load(Fleets& fleets, SaveFile& file) override {
	}

	double getPerformWeight(AI& ai, FleetAI& fleet) override {
		if(fleet.fleetClass != FC_Salvage)
			return 0.0;
		return 1.0;
	}

	void start(AI& ai, FleetAI& fleet) override {
		issue(fleet);
	}

	void issue(FleetAI& fleet) {
		nextIssue = gameTime + 5.0;
		//The order is not added while the new ship has no abilities yet.
		fleet.obj.addAutoCollectOrder();
	}

	void tick(AI& ai, FleetAI& fleet, double time) override {
		if(!hasTowOrder(fleet.obj) && gameTime >= nextIssue)
			issue(fleet);
	}
};

class Salvage : AIComponent {
	Fleets@ fleets;
	Systems@ systems;
	Construction@ construction;
	Budget@ budget;

	array<BuildFlagship@> constructing;
	double lostAt = -INFINITY;
	uint prevShips = 0;
	uint knownCargo = 0;
	bool enabled = true;

	void create() {
		@fleets = cast<Fleets>(ai.fleets);
		@systems = cast<Systems>(ai.systems);
		@construction = cast<Construction>(ai.construction);
		@budget = cast<Budget>(ai.budget);

		//Star Children have no planet shipyards for flagships.
		if(ai.empire.hasTrait(getTraitID("StarChildren")))
			enabled = false;
	}

	void save(SaveFile& file) {
		file << lostAt;
		file << prevShips;
		uint cnt = constructing.length;
		file << cnt;
		for(uint i = 0; i < cnt; ++i)
			construction.saveConstruction(file, constructing[i]);
	}

	void load(SaveFile& file) {
		file >> lostAt;
		file >> prevShips;
		uint cnt = 0;
		file >> cnt;
		for(uint i = 0; i < cnt; ++i) {
			auto@ cons = cast<BuildFlagship>(construction.loadConstruction(file));
			if(cons !is null)
				constructing.insertLast(cons);
		}
	}

	const Design@ getDesign() {
		const Design@ base = ai.empire.getDesign(SALVAGE_DESIGN);
		if(base is null)
			return null;
		const Design@ dsg = base.newest();
		if(dsg.obsolete || !isSalvageDesign(dsg))
			return null;
		return dsg;
	}

	//Count free artifacts and asteroids in explored systems near our space
	//that the Auto-collect order would take.
	uint countCargo() {
		uint count = 0;
		Empire@ emp = ai.empire;
		for(uint i = 0, cnt = systems.all.length; i < cnt; ++i) {
			auto@ sys = systems.all[i];
			if(!sys.explored || sys.hopDistance > SALVAGE_MAX_HOPS)
				continue;
			Region@ reg = sys.obj;
			if(reg is null || reg.PlanetsMask & ai.mask != 0)
				continue;
			if(getTerritoryOwner(emp, reg, false) !is null)
				continue;
			for(uint n = 0, ncnt = sys.artifacts.length; n < ncnt; ++n) {
				if(isTowCargo(sys.artifacts[n]) && sys.artifacts[n].region is reg)
					count += 1;
			}
			for(uint n = 0, ncnt = sys.asteroids.length; n < ncnt; ++n) {
				Asteroid@ roid = sys.asteroids[n];
				if(!isTowCargo(roid) || roid.region !is reg)
					continue;
				if(roid.getAvailableCount() == 0 && roid.cargoTypes == 0)
					continue;
				count += 1;
			}
		}
		return count;
	}

	void focusTick(double time) override {
		//Give every idle tractor ship its mission
		uint ships = 0;
		for(uint i = 0, cnt = fleets.fleets.length; i < cnt; ++i) {
			FleetAI@ flAI = fleets.fleets[i];
			if(flAI.fleetClass != FC_Salvage)
				continue;
			ships += 1;
			if(flAI.mission is null) {
				if(log)
					ai.print("Start auto-collect with "+flAI.obj.name, flAI.obj);
				fleets.performMission(flAI, SalvageMission());
			}
		}
		if(ships < prevShips)
			lostAt = gameTime;
		prevShips = ships;

		for(uint i = 0, cnt = constructing.length; i < cnt; ++i) {
			if(constructing[i].completed && constructing[i].completedAt + 30.0 < gameTime) {
				constructing.removeAt(i);
				--i; --cnt;
			}
		}

		if(!enabled || gameTime < SALVAGE_START_TIME || gameTime < lostAt + SALVAGE_REBUILD_DELAY)
			return;
		if(constructing.length != 0)
			return;

		knownCargo = countCargo();
		if(knownCargo == 0)
			return;
		uint wanted = knownCargo >= SALVAGE_SECOND_SHIP_CARGO ? 2 : 1;
		if(ships >= wanted)
			return;

		const Design@ dsg = getDesign();
		if(dsg is null)
			return;
		//The maintenance is high, so the empire needs a good budget also after it pays for the ship.
		if(ai.empire.EstNextBudget - int(ceil(dsg.total(HV_MaintainCost))) < budget.highThreshold)
			return;
		//Mechanoids build every person in the same shipyards. A tractor ship takes one for many minutes.
		if(ai.empire.hasTrait(getTraitID("Mechanoid")) && cast<Colonization>(ai.colonization).awaitingSource.length != 0)
			return;
		if(log)
			ai.print("Build tractor ship for "+knownCargo+" free objects");
		//Priority 1.0, because the budget pays requests with a lower priority without checking the money.
		constructing.insertLast(construction.buildFlagship(dsg, priority=1.0));
	}
};

AIComponent@ createSalvage() {
	return Salvage();
}
