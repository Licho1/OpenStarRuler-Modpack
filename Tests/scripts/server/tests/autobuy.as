// Support ship auto-buy (LeaderAI autoBuySupports) must keep the shipyard busy.
// Each scenario lets a fleet leader auto-buy supports at the home planet for a
// while and measures:
//  - the time the planet's support slot is idle while the leader still has room,
//  - the labor of the built supports compared with the labor the slot received.
// The gaps are about one tick long, so the clock of -SyncClock needs shorter steps than usual:
// @clock-step 0.015625
import object_creation;
import resources;
import ship_groups;

Planet@ getHome() {
	if(playerEmpire.planetCount == 0)
		return null;
	return playerEmpire.planetList[0];
}

const Design@ findLeaderDesign() {
	for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
		const Design@ dsg = playerEmpire.designs[i];
		if(dsg.obsolete || dsg.newest() !is dsg)
			continue;
		if(dsg.hasTag(ST_Support) || dsg.hasTag(ST_Satellite))
			continue;
		if(!dsg.hasTag(ST_Weapon))
			continue;
		return dsg;
	}
	return null;
}

int smallestSupportSize() {
	int best = -1;
	for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
		const Design@ dsg = playerEmpire.designs[i];
		if(dsg.obsolete || dsg.newest() !is dsg || !dsg.hasTag(ST_Support))
			continue;
		if(best < 0 || dsg.size < best)
			best = dsg.size;
	}
	return best;
}

//Labor of all supports of a leader.
double supportLabor(Object@ leader) {
	double total = 0;
	array<GroupData> groups;
	groups.syncFrom(leader.getSupportGroups());
	for(uint i = 0, cnt = groups.length; i < cnt; ++i)
		total += double(groups[i].amount) * getLaborCost(groups[i].dsg, 1);
	return total;
}

class AutoBuyScenario {
	string label;
	bool planetLeader = false;
	double extraLabor = 0;
	//When set, the planet makes exactly this much labor per second.
	double fixedLabor = 0;
	double duration = 300;
	double maxIdleRatio = 0.05;
	double maxAvgGap = 0.6;
	double minLaborUse = 0.9;
	double speed = 1.0;
	bool checkIdle = true;
	bool hadFillFrom = true;

	Planet@ home;
	Object@ leader;
	uint phase = 0;
	double last = 0;
	double startAt = 0;
	double busy = 0;
	double idle = 0;
	bool wasBuilding = false;
	double gapStart = -1;
	double maxGap = 0;
	uint gaps = 0;
	uint startSupports = 0;
	double startLabor = 0;
	double slotLabor = 0;
	int minSize = 1;

	AutoBuyScenario(const string& label, bool planetLeader, double extraLabor, double speed, double duration,
			double minLaborUse, bool checkIdle = false, double maxIdleRatio = 0, double maxAvgGap = 0) {
		this.checkIdle = checkIdle;
		this.speed = speed;
		this.label = label;
		this.planetLeader = planetLeader;
		this.extraLabor = extraLabor;
		this.duration = duration;
		this.maxIdleRatio = maxIdleRatio;
		this.maxAvgGap = maxAvgGap;
		this.minLaborUse = minLaborUse;
	}

	void finish() {
		if(leader !is null && leader.valid)
			leader.autoBuySupports = false;
		if(planetLeader && home !is null)
			home.allowFillFrom = hadFillFrom;
		if(home !is null && extraLabor != 0)
			home.modLaborIncome(-extraLabor);
		gameSpeed = 1.0;
	}

	//Returns true when the scenario is done.
	bool tick(double elapsed) {
		if(phase == 0) {
			@home = getHome();
			testCheck(home !is null, "player has a home planet");
			if(home is null)
				return true;
			minSize = smallestSupportSize();
			testCheck(minSize > 0, "player has a support design");

			//Lots of money, so the budget never stops the auto-buy.
			playerEmpire.modTotalBudget(+1000000, MoT_Misc);
			if(extraLabor != 0)
				home.modLaborIncome(+extraLabor);

			if(planetLeader) {
				@leader = home;
				//Fleets in the system must not take the new supports: they are counted.
				hadFillFrom = home.allowFillFrom;
				home.allowFillFrom = false;
			}
			else {
				const Design@ dsg = findLeaderDesign();
				testCheck(dsg !is null, "player has an armed flagship design");
				if(dsg is null)
					return true;
				vec3d pos = home.position + vec3d(home.radius + 30.0, 0, 0);
				@leader = createShip(pos, dsg, playerEmpire, free=true);
			}
			phase = 1;
			last = elapsed;
			startAt = elapsed;
			return false;
		}

		double dt = elapsed - last;
		last = elapsed;
		if(!leader.valid) {
			testFail(label + ": leader was destroyed");
			finish();
			return true;
		}

		if(phase == 1) {
			//A new ship gets its leader data after its first ticks.
			if(elapsed - startAt < 2.0)
				return false;
			//The homeworld gets its labor some seconds after the start of the game.
			if(fixedLabor > 0) {
				if(home.laborIncome <= 0 && elapsed - startAt < 30.0)
					return false;
				testCheck(home.laborIncome > 0, label + ": the planet has labor");
				extraLabor = (fixedLabor - home.laborIncome) / home.laborFactor;
				home.modLaborIncome(+extraLabor);
			}
			startSupports = leader.supportCount;
			leader.autoFillSupports = false;
			leader.autoBuySupports = true;
			//Room for many supports.
			leader.modSupplyCapacity(+4000);
			gameSpeed = speed;
			phase = 2;
			startAt = elapsed;
			return false;
		}

		if(phase == 2) {
			//Measure from the moment the first support is under construction. A small
			//support can be started and finished in one tick: then only the count grows.
			if(home.constructingSupport || leader.supportCount > startSupports) {
				phase = 3;
				startAt = elapsed;
				wasBuilding = true;
				startSupports = leader.supportCount;
				startLabor = supportLabor(leader);
				testLog(label + ": leader " + leader.name + ", labor/s " + toString(home.laborIncome, 3)
					+ ", support speed " + home.supportBuildSpeed + "%, smallest support size " + minSize);
			}
			else if(elapsed - startAt > 60.0) {
				testFail(label + ": auto-buy did not start any support construction");
				finish();
				return true;
			}
			return false;
		}

		bool building = home.constructingSupport;
		bool room = int(leader.SupplyCapacity) - int(leader.SupplyUsed) >= minSize;
		slotLabor += dt * home.laborIncome * double(home.supportBuildSpeed) / 100.0;
		if(building) {
			busy += dt;
			if(!wasBuilding && gapStart >= 0) {
				double gap = elapsed - gapStart;
				if(gap > maxGap)
					maxGap = gap;
				gaps += 1;
			}
		}
		else if(room) {
			idle += dt;
			if(wasBuilding)
				gapStart = elapsed;
		}
		wasBuilding = building;

		if(elapsed - startAt >= duration) {
			uint built = leader.supportCount - startSupports;
			double ratio = idle / max(0.001, idle + busy);
			double avgGap = idle / max(1.0, double(gaps));
			double labor = supportLabor(leader) - startLabor;
			double use = labor / max(0.001, slotLabor);
			testLog(label + ": built " + built + " supports in " + int(elapsed - startAt) + " s ("
				+ toString((elapsed - startAt) / max(1.0, double(built)), 2) + " s each), idle "
				+ toString(idle, 1) + " s = " + toString(ratio * 100.0, 1) + "%, gaps " + gaps
				+ ", avg gap " + toString(avgGap, 2) + " s, max gap " + toString(maxGap, 2)
				+ " s, labor used " + toString(use * 100.0, 1) + "%");
			testCheck(built >= 5, label + ": auto-buy built supports");
			//Supports that are finished within a tick or two leave the slot empty between
			//ticks, and the carried labor makes up for it. Only labor use counts there.
			if(checkIdle) testCheck(ratio <= maxIdleRatio, label + ": support slot idle " + toString(ratio * 100.0, 1)
				+ "% of the time, limit " + toString(maxIdleRatio * 100.0, 1) + "%");
			if(checkIdle) testCheck(avgGap <= maxAvgGap, label + ": average gap " + toString(avgGap, 2)
				+ " s, limit " + toString(maxAvgGap, 2) + " s");
			testCheck(use >= minLaborUse, label + ": supports got " + toString(use * 100.0, 1)
				+ "% of the support labor, limit " + toString(minLaborUse * 100.0, 1) + "%");
			finish();
			return true;
		}
		return false;
	}
};

//A slow planet: a support needs about 0.35 labor, so it takes about 14 s. Game speed 10, so ticks
//are long. The slot is empty for one or two ticks (0.15 to 0.3 s) after each support, so the limit
//of the idle time only fits supports that take this long.
AutoBuyScenario slowYard("slow yard", false, 0, 10.0, 300, 0.9, true, 0.03, 0.6);
bool test_autobuy_slow_yard(double elapsed) {
	slowYard.fixedLabor = 0.025;
	return slowYard.tick(elapsed);
}

//Developed planet: a small support takes less than 1 s. Normal game speed.
AutoBuyScenario fastYard("fast yard", false, 2.0, 1.0, 60, 0.8);
bool test_autobuy_fast_yard(double elapsed) {
	return fastYard.tick(elapsed);
}

//The planet is the leader and builds supports for itself.
AutoBuyScenario planetYard("planet leader", true, 2.0, 1.0, 60, 0.8);
bool test_autobuy_planet_leader(double elapsed) {
	return planetYard.tick(elapsed);
}
