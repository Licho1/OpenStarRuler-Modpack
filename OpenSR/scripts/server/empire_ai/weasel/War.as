// War
// ---
// Attacks and defends from enemy attacks during situations of war.
//

import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.Intelligence;
import empire_ai.weasel.Relations;
import empire_ai.weasel.Fleets;
import empire_ai.weasel.Systems;
import empire_ai.weasel.Movement;
import empire_ai.weasel.Scouting;
import empire_ai.weasel.Military;
import empire_ai.weasel.searches;
import empire_ai.weasel.Gathering;
import empire_ai.weasel.EnemyMemory;
import empire_ai.weasel.Reactions;
import empire_ai.weasel.PlanetValue;
import empire_ai.weasel.Odds;
import empire_ai.weasel.Defense;

import regions.regions;
import saving;


class BattleMission : Mission {
	Region@ battleIn;
	FleetAI@ fleet;
	MoveOrder@ move;
	Object@ defending;
	Planet@ capturing;
	Empire@ captureFrom;
	bool arrived = false;
	//Place in the line of a gathering attack, and whether the fleet is there
	uint slot = 0;
	bool gathered = false;
	//Flying around the enemy system on the way to the line
	bool detour = false;

	void save(Fleets& fleets, SaveFile& file) override {
		file << battleIn;
		fleets.saveAI(file, fleet);
		fleets.movement.saveMoveOrder(file, move);
		file << defending;
		file << capturing;
		file << captureFrom;
		file << arrived;
		file << slot;
		file << gathered;
		file << detour;
	}

	void load(Fleets& fleets, SaveFile& file) override {
		file >> battleIn;
		@fleet = fleets.loadAI(file);
		@move = fleets.movement.loadMoveOrder(file);
		file >> defending;
		file >> capturing;
		file >> captureFrom;
		file >> arrived;
		if(file >= SV_0165) {
			file >> slot;
			file >> gathered;
			file >> detour;
		}
	}
};

double captureSupply(Empire& emp, Object& check) {
	double loy = check.getLoyaltyFacing(emp);
	double cost = config::SIEGE_LOYALTY_SUPPLY_COST * loy;
	cost *= emp.CaptureSupplyFactor;
	cost *= check.owner.CaptureSupplyDifficulty;
	return cost;
}

class Battle {
	SystemAI@ system;
	Region@ staging;
	array<BattleMission@> fleets;
	uint curPriority = MiP_Critical;
	bool isAttack = false;

	double enemyStrength;
	double ourStrength;
	double lastCombat = 0;
	double bestCapturePct;
	double lastHadFleets = 0;
	//Strength of the enemy when we last saw it
	double seenStrength = 0;
	Gathering gather;
	//The fight goes wrong
	Reaction losing;
	double nextWeigh = 0;
	bool inCombat = false;
	bool isUnderSiege = false;

	Planet@ defendPlanet;
	Object@ eliminate;

	Battle() {
		lastHadFleets = gameTime;
		lastCombat = gameTime;
	}

	void save(War& war, SaveFile& file) {
		war.systems.saveAI(file, system);

		uint cnt = fleets.length;
		file << cnt;
		for(uint i = 0; i < cnt; ++i)
			war.fleets.saveMission(file, fleets[i]);

		file << curPriority;
		file << isAttack;
		file << lastCombat;
		file << inCombat;
		file << defendPlanet;
		file << eliminate;
		file << isUnderSiege;
		file << bestCapturePct;
		file << staging;
		file << seenStrength;
		gather.save(file);
		losing.save(file);
		file << nextWeigh;
	}

	void load(War& war, SaveFile& file) {
		@system = war.systems.loadAI(file);

		uint cnt = 0;
		file >> cnt;
		for(uint i = 0; i < cnt; ++i) {
			auto@ miss = cast<BattleMission>(war.fleets.loadMission(file));
			if(miss !is null)
				fleets.insertLast(miss);
		}

		file >> curPriority;
		file >> isAttack;
		file >> lastCombat;
		file >> inCombat;
		file >> defendPlanet;
		file >> eliminate;
		file >> isUnderSiege;
		file >> bestCapturePct;
		if(file >= SV_0165) {
			file >> staging;
			file >> seenStrength;
			gather.load(file);
		}
		else if(system !is null) {
			seenStrength = system.enemyStrength;
		}
		if(file >= SV_0166) {
			losing.load(file);
			file >> nextWeigh;
		}
	}

	BattleMission@ join(AI& ai, War& war, FleetAI@ flAI) {
		BattleMission mission;
		@mission.fleet = flAI;
		@mission.battleIn = system.obj;
		mission.priority = curPriority;

		if(war.log)
			ai.print("Assign to battle at "+system.obj.name
					+" for strength "+standardize(ourStrength * 0.001, true)
					+ " vs their "+standardize(enemyStrength * 0.001, true), flAI.obj);

		fleets.insertLast(mission);
		war.fleets.performMission(flAI, mission);

		//Station this fleet nearby after the battle is over
		if(staging !is null)
			war.military.stationFleet(flAI, staging);

		//Move last, because both calls above can give the fleet other orders
		if(gather.active) {
			mission.slot = gather.slots++;
			moveToGather(ai, war, mission);
		}
		else {
			Object@ moveTo = system.obj;
			if(defendPlanet !is null)
				@moveTo = defendPlanet;
			else if(eliminate !is null && eliminate.isShip)
				@moveTo = eliminate;
			@mission.move = war.movement.move(flAI.obj, moveTo, MP_Critical, spread=true, nearOnly=true);
		}
		return mission;
	}

	void moveToGather(AI& ai, War& war, BattleMission@ miss) {
		Object@ obj = miss.fleet.obj;
		vec3d position = gather.waitPosition(ai, miss.slot);
		miss.detour = !miss.detour && gather.isBlocked(system.obj, obj.position, position);
		if(miss.detour)
			position = gather.aroundPosition(system.obj, obj.position, position);
		@miss.move = war.movement.move(obj, position, MP_Critical);
	}

	//Waits for the fleet with the longest flight, with some time to spare
	void setGatherDeadline(AI& ai, War& war) {
		double time = 0;
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
			Object@ obj = fleets[i].fleet.obj;
			vec3d position = gather.waitPosition(ai, fleets[i].slot);
			if(fleets[i].detour) {
				vec3d around = gather.aroundPosition(system.obj, obj.position, position);
				time = max(time, war.movement.eta(obj, around) + newtonArrivalTime(obj.maxAcceleration, position - around, vec3d()));
			}
			else {
				time = max(time, war.movement.eta(obj, position));
			}
		}
		gather.deadline = gameTime + min(time * 1.25 + 30.0, ai.behavior.gatherMaxTime);
	}

	//Updates what we know about the enemy in the system
	void updateEnemyStrength(AI& ai, War& war) {
		if(!ai.behavior.honestBattleIntel || system.visibleNow(ai)) {
			seenStrength = getTotalFleetStrength(system.obj, ai.enemyMask, planets=true);
			enemyStrength = seenStrength;
			war.memory.see(ai, system.obj, seenStrength);
		}
		else {
			enemyStrength = seenStrength * ai.behavior.unseenStrengthFactor;
		}
	}

	//Returns false when the attack is called off
	bool tickGathering(AI& ai, War& war) {
		if(fleets.length == 0)
			return true;

		double here = 0;
		bool allHere = true, attacked = false;
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
			auto@ miss = fleets[i];
			if(!miss.gathered) {
				allHere = false;
				continue;
			}
			here += sqrt(miss.fleet.strength);
			if(miss.fleet.obj.inCombat)
				attacked = true;
		}

		uint result = gather.decide(ai, sqr(here), ourStrength, enemyStrength, allHere, attacked);
		//We need some time to notice that the enemy got stronger
		bool tooStrong = result == GR_Abort && !attacked && gameTime < gather.deadline;
		if(tooStrong && !losing.ready(ai, true))
			return true;
		if(result == GR_Wait) {
			losing.ready(ai, false);
			return true;
		}

		gather.active = false;
		if(war.log)
			ai.print("BATTLE: "+(result == GR_Go ? "attack together" : "call off the attack")+", "+fleets.length+" fleets, strength here "
				+standardize(sqr(here) * 0.001, true)+" of "+standardize(ourStrength * 0.001, true)
				+" vs their "+standardize(enemyStrength * 0.001, true), system.obj);

		if(result == GR_Go) {
			for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
				fleets[i].detour = false;
				@fleets[i].move = war.movement.move(fleets[i].fleet.obj, gather.attackPosition(ai, fleets[i].slot), MP_Critical);
			}
			return true;
		}

		withdraw(ai, war);
		return false;
	}

	bool stayingHere(Object@ other) {
		if(other is null || !other.hasMover)
			return true;
		if(!inRegion(system.obj, other.position))
			return false;
		double acc = other.maxAcceleration;
		if(acc <= 0.0001)
			return true;
		vec3d compDest = other.computedDestination;
		if(inRegion(system.obj, compDest))
			return true;
		if(inRegion(system.obj, other.position + other.velocity * 10.0))
			return true;
		return false;
	}

	bool tick(AI& ai, War& war, double time) {
		//Compute strength values
		updateEnemyStrength(ai, war);
		ourStrength = 0;
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i)
			ourStrength += sqrt(fleets[i].fleet.strength);
		ourStrength *= ourStrength;
		inCombat = false;
		bool ourPlanetsPresent = system.obj.PlanetsMask & (ai.allyMask | ai.mask) != 0;

		if((enemyStrength < 0.01 || !ourPlanetsPresent) && defendPlanet is null)
			isUnderSiege = false;

		//Remove lost fleets
		bool anyArrived = false;
		bestCapturePct = 0.0;
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
			auto@ miss = fleets[i];
			miss.priority = curPriority;
			if(!miss.fleet.obj.valid || miss.canceled) {
				if(!miss.fleet.obj.valid) {
					for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
						Empire@ other = getEmpire(i);
						if(!other.major || !ai.empire.isHostile(other))
							continue;
						if(system.obj.ContestedMask & other.mask != 0)
							war.relations.recordLostTo(other, miss.fleet.obj);
					}
				}
				miss.canceled = true;
				if(war.log)
					ai.print("BATTLE: lost fleet "+miss.fleet.obj.name, system.obj);
				fleets.removeAt(i);
				--i; --cnt;
				if(fleets.length == 0)
					lastHadFleets = gameTime;
				continue;
			}
			if(miss.move !is null) {
				if(miss.move.failed) {
					miss.canceled = true;
					if(war.log)
						ai.print("BATTLE: move failed on lost fleet "+miss.fleet.obj.name, system.obj);
					fleets.removeAt(i);
					--i; --cnt;
					if(fleets.length == 0)
						lastHadFleets = gameTime;
					continue;
				}
				if(miss.move.completed) {
					if(gather.active && miss.detour) {
						moveToGather(ai, war, miss);
						continue;
					}
					if(gather.active)
						miss.gathered = true;
					else
						miss.arrived = true;
					@miss.move = null;
				}
				else if(miss.gathered && !gather.active && miss.fleet.obj.region is system.obj && miss.fleet.obj.inCombat) {
					//The enemy came to us while we flew in, so fight here
					miss.arrived = true;
					@miss.move = null;
					miss.fleet.obj.clearOrders();
				}
			}
			if(miss.arrived) {
				anyArrived = true;

				bool shouldRetreat = false;
				if(miss.fleet.supplies < 0.05) {
					if(isCapturingAny && eliminate is null)
						shouldRetreat = true;
					else if(ourStrength < enemyStrength * 0.75)
						shouldRetreat = true;
				}
				if(miss.fleet.fleetHealth < 0.25) {
					if(ourStrength < enemyStrength * 0.5)
						shouldRetreat = true;
				}
				// BEGIN NON-MIT CODE - DOF (AI)
				//DOF - Adding some leader based checks
				if(miss.fleet.flagshipHealth < 0.5)  {
					if(ourStrength < enemyStrength * 0.75)
						shouldRetreat = true;
				}
				// END NON-MIT CODE
				if(shouldRetreat) {
					war.fleets.returnToBase(miss.fleet, MP_Critical);
					fleets.removeAt(i);
					miss.canceled = true;
					--i; --cnt;
					if(fleets.length == 0)
						lastHadFleets = gameTime;
					continue;
				}
			}
			if(miss.capturing !is null)
				bestCapturePct = max(bestCapturePct, miss.capturing.capturePct);
		}

		//Wait for the other fleets before we go in
		if(gather.active && !tickGathering(ai, war))
			return false;

		//Leave together when the fight is not worth it anymore
		if(!gather.active && gameTime >= nextWeigh) {
			nextWeigh = gameTime + ai.behavior.weighInterval;
			if(!weigh(ai, war))
				return false;
		}

		//Defend our planets
		if(defendPlanet is null) {
			Planet@ defPl;
			double bestWeight = 0.0;
			for(uint i = 0, cnt = system.planets.length; i < cnt; ++i) {
				Planet@ pl = system.planets[i];
				double w = 1.0;
				if(pl.owner is ai.empire)
					w *= 2.0;
				else if(pl.owner.mask & ai.allyMask != 0)
					w *= 0.5;
				else
					continue;
				double capt = pl.capturePct;
				if(capt <= 0.01)
					continue;
				w *= capt;

				if(!pl.enemiesInOrbit)
					continue;
				if(w > bestWeight) {
					bestWeight = w;
					@defPl = pl;
				}
			}

			if(defPl !is null) {
				if(war.log)
					ai.print("BATTLE: protect planet "+defPl.name, system.obj);

				@defendPlanet = defPl;
				for(uint i = 0, cnt = fleets.length; i < cnt; ++i)
					moveTo(fleets[i], defendPlanet, force=true);
			}
		}
		else {
			//Check if there are still enemies in orbit
			if(!defendPlanet.enemiesInOrbit || !defendPlanet.valid || defendPlanet.owner.isHostile(ai.empire))
				@defendPlanet = null;
		}
		if(defendPlanet !is null) {
			//Make sure one fleet is in orbit
			inCombat = true;
			isUnderSiege = true;
			for(uint i = 0, cnt = fleets.length; i < cnt; ++i)
				moveTo(fleets[i], defendPlanet);
		}

		//Eliminate any remaining threats
		if(!inCombat) {
			//Eliminate any hostile targets in the system
			if(eliminate !is null) {
				//Make sure this is still a valid target to eliminate
				bool valid = true;
				if(!eliminate.valid) {
					valid = false;
					war.relations.recordTakenFrom(eliminate.owner, eliminate);
				}
				else if(!stayingHere(eliminate))
					valid = false;
				else if(!eliminate.isVisibleTo(ai.empire))
					valid = false;
				else if(!ai.empire.isHostile(eliminate.owner))
					valid = false;

				if(!valid) {
					@eliminate = null;
					clearOrders();
				}
				else {
					for(uint i = 0, cnt = fleets.length; i < cnt; ++i)
						attack(fleets[i], eliminate);
					inCombat = true;
				}
			}
			else {
				//Find a new target to eliminate
				Object@ check = findEnemy(system.obj, ai.empire, ai.enemyMask);
				if(check !is null) {
					if(stayingHere(check)) {
						@eliminate = check;
						for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
							auto@ obj = fleets[i].fleet.obj;
							if(!fleets[i].arrived)
								continue;
							obj.addAttackOrder(eliminate);
						}

						if(war.log)
							ai.print("BATTLE: Eliminate "+eliminate.name, system.obj);

						inCombat = true;
						for(uint i = 0, cnt = fleets.length; i < cnt; ++i)
							attack(fleets[i], eliminate, force=true);
					}
				}
			}
		}
		else {
			@eliminate = null;
		}

		//Capture enemy planets if possible
		//TODO: Respond to defense by abandoning all but 1 capture and swarming around the best one
		if(!inCombat) {
			for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
				auto@ miss = fleets[i];
				if(miss.capturing !is null) {
					if(canCapture(ai, miss, miss.capturing) && miss.fleet.remainingSupplies > captureSupply(ai.empire, miss.capturing) && miss.fleet.obj.hasOrders) {
						inCombat = true;
						continue;
					}
					else {
						if(miss.capturing.owner is ai.empire && miss.captureFrom !is null)
							war.relations.recordTakenFrom(miss.captureFrom, miss.capturing);
						@miss.capturing = null;
						@miss.captureFrom = null;
					}
				}
				if(!miss.arrived)
					continue;

				Planet@ bestCapture;
				double totalWeight = 0;

				for(uint i = 0, cnt = system.planets.length; i < cnt; ++i) {
					Planet@ check = system.planets[i];
					if(!canCapture(ai, miss, check))
						continue;

					//Don't send two fleets to the same thing
					if(isCapturing(check))
						continue;

					//Make sure we have the supplies remaining to capture
					if(miss.fleet.remainingSupplies < captureSupply(ai.empire, check) * ai.behavior.captureSupplyEstimate)
						continue;

					double str = check.getFleetStrength();
					double w = 1.0;
					w *= check.getLoyaltyFacing(ai.empire);
					if(str != 0)
						w /= str;

					totalWeight += w;
					if(randomd() < w / totalWeight)
						@bestCapture = check;
				}

				if(bestCapture !is null) {
					if(war.log)
						ai.print("BATTLE: Capture "+bestCapture.name+" with "+miss.fleet.obj.name, system.obj);

					@miss.capturing = bestCapture;
					@miss.captureFrom = bestCapture.owner;
					miss.fleet.obj.addCaptureOrder(bestCapture);
					inCombat = true;
				}
			}
		}
		else {
			for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
				auto@ miss = fleets[i];
				@miss.capturing = null;
				@miss.captureFrom = null;
			}
		}

		//Keep fleets here in non-critical mode for a few minutes
		if(!inCombat && (anyArrived || !isAttack)) {
			//TODO: Don't start this countdown until we've actually arrived
			if(gameTime > lastCombat + 90.0) {
				for(uint i = 0, cnt = fleets.length; i < cnt; ++i)
					fleets[i].completed = true;
				if(war.log)
					ai.print("BATTLE: ended", system.obj);
				//What we saw during the battle is destroyed or gone
				war.memory.replace(system.obj, enemyStrength);
				return false;
			}
			else if(gameTime > lastCombat + 30.0) {
				curPriority = MiP_Normal;
			}
			else {
				curPriority = MiP_High;
			}
		}
		else {
			if(ourPlanetsPresent && isUnderSiege) {
				curPriority = MiP_Critical;
				if(war.winnability(this) < 0.5)
					curPriority = MiP_High;
			}
			else if(bestCapturePct > 0.75)
				curPriority = MiP_Critical;
			else
				curPriority = MiP_High;
			lastCombat = gameTime;
		}

		//If needed, claim fleets for a gathering. Later weigh() calls them, and only when they can change the result.
		if(gather.active && isAttack && ourStrength < enemyStrength * ai.behavior.battleStrengthOverkill) {
			FleetAI@ claim;
			double bestWeight = 0;

			for(uint i = 0, cnt = war.fleets.fleets.length; i < cnt; ++i) {
				auto@ fleet = war.fleets.fleets[i];
				double w = war.assignable(this, fleet);

				if(w > bestWeight) {
					bestWeight = w;
					@claim = fleet;
				}
			}

			if(claim !is null)
				join(ai, war, claim);
		}

		//Give up the battle when we should
		if(fleets.length == 0) {
			if(!ourPlanetsPresent && !isAttack) {
				//We lost all our planets before we could respond with anything.
				// We might be able to use an attack to claim it back later, but for now we just give up on it.
				if(war.log)
					ai.print("BATTLE: aborted defense, no fleets and no planets left", system.obj);
				for(uint i = 0, cnt = fleets.length; i < cnt; ++i)
					fleets[i].canceled = true;
				return false;
			}
			if(isAttack) {
				//We haven't been able to find any fleets to assign here for a while,
				//so just abort the attack
				if(gameTime - lastHadFleets > 60.0) {
					if(war.log)
						ai.print("BATTLE: aborted attack, no fleets available", system.obj);
					for(uint i = 0, cnt = fleets.length; i < cnt; ++i)
						fleets[i].canceled = true;
					return false;
				}
			}
		}

		return true;
	}

	//Decides which fleets fight here and whether they wait for each other. Returns false when we give the battle up.
	bool weigh(AI& ai, War& war) {
		if(enemyStrength <= 0) {
			losing.ready(ai, false);
			return true;
		}

		bool mustFight = false;
		double value = ai.behavior.attackValue, deadline = INFINITY;
		if(!isAttack) {
			auto@ def = war.defenses.get(system.obj);
			def.watchCapture(ai);
			value = war.systemValue(system, mustFight);
			deadline = def.timeLeft;
		}

		array<Candidate@> options;
		double hereRoot = 0, hereCost = 0;
		bool fighting = false;
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
			auto@ option = war.candidate(fleets[i].fleet, system);
			//Fleets that enter together do not arrive at the same second
			if(fleets[i].arrived || fleets[i].fleet.obj.region is system.obj || option.arrival < ai.behavior.gatherSpread * 2.0) {
				option.arrival = 0;
				hereRoot += sqrt(option.strength);
				hereCost += option.cost;
				if(fleets[i].fleet.obj.inCombat)
					fighting = true;
			}
			options.insertLast(option);
		}
		uint own = options.length;
		for(uint i = 0, cnt = war.fleets.fleets.length; i < cnt; ++i) {
			auto@ fleet = war.fleets.fleets[i];
			if(war.assignable(this, fleet) > 0)
				options.insertLast(war.candidate(fleet, system));
		}
		options.sortAsc();

		auto@ plan = planFight(ai, options, enemyStrength, value, deadline, mustFight);

		//The fleets that are here now against the best plan
		double hereNow = 0;
		if(hereRoot > 0) {
			hereNow = fightScore(ai, sqr(hereRoot), enemyStrength, value, hereCost, hereCost / hereRoot * sqrt(enemyStrength));
			double leaving = fighting ? hereCost * ai.behavior.withdrawLoss : 0.0;
			bool leave = hereNow < plan.score - leaving - hereCost * 0.1;
			if(plan.count > 0 && !plan.gather)
				leave = false;
			if(!losing.ready(ai, leave)) {
				if(leave)
					return true;
			}
			else {
				war.logPlan(this, "leave", plan, value, deadline, sqr(hereRoot), hereNow);
				if(plan.count == 0) {
					withdraw(ai, war);
					return false;
				}
			}
			//We win with the fleets that are here, others only make it cheaper
			if(!leave && hereNow > 0 && plan.gather)
				return true;
		}
		else if(plan.count == 0) {
			war.logPlan(this, "give up", plan, value, deadline, 0, 0);
			withdraw(ai, war);
			return false;
		}

		//Same fleets as before
		uint added = 0;
		for(uint i = 0; i < plan.count; ++i) {
			if(!has(options[i].fleet))
				added += 1;
		}
		bool gathering = plan.gather && !isAttack;
		if(added == 0 && !(gathering && hereRoot > 0))
			return true;
		if(isAttack && plan.gather && hereRoot > 0 && hereNow <= 0)
			return true;

		war.logPlan(this, gathering ? "gather" : "fight", plan, value, deadline, sqr(hereRoot), hereNow);
		if(gathering)
			//The plan is already worth it, so we go when most of its strength is there
			war.startRelief(this, options, plan.count, mustFight ? 0.0 : min(plan.strength / enemyStrength * 0.8, ai.behavior.attackStrengthOverkill));
		for(uint i = 0; i < plan.count; ++i) {
			if(!has(options[i].fleet))
				join(ai, war, options[i].fleet);
		}
		if(gathering) {
			setGatherDeadline(ai, war);
			//Come before the planet falls if we can, otherwise we take it back
			if(plan.arrival < deadline - 20.0)
				gather.deadline = min(gather.deadline, gameTime + deadline - 15.0);
		}
		return true;
	}

	bool has(FleetAI@ fleet) {
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
			if(fleets[i].fleet is fleet)
				return true;
		}
		return false;
	}

	//All fleets leave together to a safe system
	void withdraw(AI& ai, War& war) {
		if(war.log)
			ai.print("BATTLE: withdraw "+fleets.length+" fleets, ours "+standardize(ourStrength * 0.001, true)
				+" vs their "+standardize(enemyStrength * 0.001, true), system.obj);
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
			auto@ fleet = fleets[i].fleet;
			Region@ safe = war.safeSystem(fleet.obj, system.obj);
			if(safe !is null) {
				@fleets[i].fleet.stationed = safe;
				war.movement.move(fleet.obj, safe, MP_Critical, spread=true);
			}
			else {
				war.fleets.returnToBase(fleet, MP_Critical);
			}
			fleets[i].canceled = true;
		}
		if(isAttack)
			war.nextAttack = gameTime + ai.behavior.attackAbortPause;
		else
			war.defenses.get(system.obj).nextDecision = gameTime + ai.behavior.giveUpPause;
	}

	void clearOrders() {
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
			auto@ obj = fleets[i].fleet.obj;
			if(!fleets[i].arrived)
				continue;
			if(obj.hasOrders)
				obj.clearOrders();
		}
	}

	bool canCapture(AI& ai, BattleMission@ miss, Planet@ check) {
		if(!ai.empire.isHostile(check.owner))
			return false;
		//TODO: Wait around a while maybe?
		if(check.isProtected(ai.empire))
			return false;
		return true;
	}

	void moveTo(BattleMission@ miss, Planet@ defPl, bool force = false) {
		if(!miss.arrived)
			return;
		if(!force) {
			if(miss.fleet.obj.hasOrders)
				return;
			double dist = miss.fleet.obj.position.distanceTo(defPl.position);
			if(dist < defPl.OrbitSize)
				return;
		}
		vec3d pos = defPl.position;
		vec2d offset = random2d(defPl.OrbitSize * 0.85);
		pos.x += offset.x;
		pos.z += offset.y;
		miss.fleet.obj.addMoveOrder(pos);
	}

	void attack(BattleMission@ miss, Object@ target, bool force = false) {
		//TODO: make this not chase stuff out of the system like a madman?
		// (in attack logic as well)
		if(!miss.arrived)
			return;
		if(!force) {
			if(miss.fleet.obj.hasOrders)
				return;
		}
		miss.fleet.obj.addAttackOrder(target);
	}

	bool isCapturing(Planet@ pl) {
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
			if(fleets[i].capturing is pl)
				return true;
		}
		return false;
	}

	bool get_isCapturingAny() {
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
			if(fleets[i].capturing !is null)
				return true;
		}
		return false;
	}
};

class War : AIComponent {
	Fleets@ fleets;
	Intelligence@ intelligence;
	Relations@ relations;
	Movement@ movement;
	Scouting@ scouting;
	Systems@ systems;
	Military@ military;

	array<Battle@> battles;

	ScoutingMission@ currentScout;

	EnemyMemory memory;
	SystemDefenses defenses;
	PlanetValue planetValue;

	//Not before this time we start a new attack
	double nextAttack = 0;

	void create() {
		@fleets = cast<Fleets>(ai.fleets);
		@intelligence = cast<Intelligence>(ai.intelligence);
		@relations = cast<Relations>(ai.relations);
		@movement = cast<Movement>(ai.movement);
		@scouting = cast<Scouting>(ai.scouting);
		@systems = cast<Systems>(ai.systems);
		@military = cast<Military>(ai.military);
		planetValue.create(ai);
	}

	void save(SaveFile& file) {
		uint cnt = battles.length;
		file << cnt;
		for(uint i = 0; i < cnt; ++i)
			battles[i].save(this, file);

		fleets.saveMission(file, currentScout);
		file << nextAttack;
		memory.save(file);
		defenses.save(file);
	}

	void load(SaveFile& file) {
		uint cnt = 0;
		file >> cnt;
		battles.length = cnt;
		for(uint i = 0; i < cnt; ++i) {
			@battles[i] = Battle();
			battles[i].load(this, file);
		}

		@currentScout = cast<ScoutingMission>(fleets.loadMission(file));
		if(file >= SV_0165) {
			file >> nextAttack;
			memory.load(file);
		}
		if(file >= SV_0166)
			defenses.load(file);
		ai.behavior.remnantAllowArbitraryClear = false;
	}

	double getCombatReadyStrength() {
		double str = 0;
		for(uint i = 0, cnt = fleets.fleets.length; i < cnt; ++i) {
			auto@ flAI = fleets.fleets[i];
			if(flAI.fleetClass != FC_Combat)
				continue;
			if(!flAI.readyForAction)
				continue;
			str += sqrt(flAI.strength);
		}
		return str * str;
	}

	Battle@ attack(SystemAI@ sys) {
		Battle atk;
		@atk.system = sys;
		atk.isAttack = true;
		atk.curPriority = MiP_High;
		@atk.staging = military.getStagingFor(sys.obj);

		atk.seenStrength = expectedStrength(sys);

		if(log)
			ai.print("Organizing an attack against "+sys.obj.name);

		array<FleetAI@> attackers;
		selectAttackers(sys, attackers);
		startGathering(atk, attackers);
		for(uint i = 0, cnt = attackers.length; i < cnt; ++i)
			atk.join(ai, this, attackers[i]);
		if(atk.gather.active)
			atk.setGatherDeadline(ai, this);
		battles.insertLast(atk);
		return atk;
	}

	Battle@ defend(SystemAI@ sys) {
		Battle def;
		@def.system = sys;
		@def.staging = military.getClosestStaging(sys.obj);
		//Fleets do not get a new base in the system that is under attack
		if(def.staging is sys.obj)
			@def.staging = null;

		if(log)
			ai.print("Organizing defense for "+sys.obj.name);

		battles.insertLast(def);
		return def;
	}

	Candidate@ candidate(FleetAI@ fleet, SystemAI@ sys) {
		Candidate option;
		@option.fleet = fleet;
		option.strength = fleet.strength;
		option.cost = fleetCost(fleet);
		option.arrival = fleet.obj.region is sys.obj ? 0.0 : movement.eta(fleet.obj, sys.obj);
		return option;
	}

	//What the planets that we can lose in this system are worth
	double systemValue(SystemAI@ sys, bool& isHome) {
		double value = 0;
		for(uint i = 0, cnt = sys.planets.length; i < cnt; ++i) {
			Planet@ pl = sys.planets[i];
			if(pl.owner !is ai.empire)
				continue;
			if(planetValue.isHome(ai, pl))
				isHome = true;
			value += planetValue.value(ai, pl);
		}
		return value;
	}

	void logPlan(Battle@ battle, const string& decision, FightPlan@ plan, double value, double deadline, double here, double hereScore) {
		if(!log)
			return;
		ai.print("WEIGH: "+decision+", value "+int(value)+" falls in "+(deadline == INFINITY ? "-" : ""+int(deadline))
			+" theirs "+int(sqrt(battle.enemyStrength))+" here "+int(sqrt(here))+" score "+int(hereScore)
			+" plan "+plan.count+" fleets "+int(sqrt(plan.strength))+" in "+int(plan.arrival)+"s score "+(plan.count == 0 ? 0 : int(plan.score))
			+(plan.gather ? " gather" : ""), battle.system.obj);
	}

	//Brings the fleets of a defense together outside the system. Fleets that are inside leave it.
	void startRelief(Battle@ battle, array<Candidate@>& options, uint count, double overkill) {
		Region@ target = battle.system.obj;
		vec3d from;
		for(uint i = 0; i < count; ++i) {
			Object@ obj = options[i].fleet.obj;
			if(obj.region !is target)
				from += (obj.position - target.position).normalized();
		}
		if(from.length < 0.3)
			from = options[count - 1].fleet.obj.position - target.position;
		battle.gather.place(ai, target, from + target.position, 0.0);
		battle.gather.slots = 0;
		battle.gather.overkill = overkill;
		battle.gather.active = true;
		for(uint i = 0, cnt = battle.fleets.length; i < cnt; ++i) {
			auto@ miss = battle.fleets[i];
			miss.arrived = false;
			miss.gathered = false;
			miss.detour = false;
			miss.slot = battle.gather.slots++;
			battle.moveToGather(ai, this, miss);
		}
	}

	//The nearest own system without known enemies that we reach without a flight through the enemy system
	Region@ safeSystem(Object@ obj, Region@ danger) {
		Region@ best;
		double bestDist = INFINITY;
		for(uint i = 0, cnt = systems.owned.length; i < cnt; ++i) {
			auto@ sys = systems.owned[i];
			if(sys.obj is danger || memory.expected(ai, sys.obj) > 0 || isFightingIn(sys.obj))
				continue;
			if(sys.obj.PlanetsMask & ai.enemyMask != 0 || sys.obj.ContestedMask & ai.mask != 0)
				continue;
			double dist = sys.obj.position.distanceTo(obj.position);
			if(pathBlocked(danger, obj.position, sys.obj.position))
				dist += danger.radius * 6.0;
			for(uint n = 0, ncnt = memory.seen.length; n < ncnt; ++n) {
				if(memory.seen[n].region !is danger && pathBlocked(memory.seen[n].region, obj.position, sys.obj.position))
					dist += danger.radius * 6.0;
			}
			if(dist < bestDist) {
				bestDist = dist;
				@best = sys.obj;
			}
		}
		return best;
	}

	bool pathBlocked(Region@ region, const vec3d& from, const vec3d& to) {
		return Gathering().isBlocked(region, from, to);
	}

	//Strength of the enemy in the system, with the fleets that were there a short time ago
	double expectedStrength(SystemAI@ sys) {
		if(sys.visible)
			memory.see(ai, sys.obj, sys.enemyStrength);
		return max(sys.enemyStrength, memory.expected(ai, sys.obj));
	}

	//Takes the nearest ready fleets until the attack is strong enough. The others stay at home as a reserve.
	void selectAttackers(SystemAI@ sys, array<FleetAI@>& attackers) {
		double theirStrength = expectedStrength(sys);
		array<FleetAI@> ready;
		array<double> times;
		for(uint i = 0, cnt = fleets.fleets.length; i < cnt; ++i) {
			auto@ flAI = fleets.fleets[i];
			if(flAI.fleetClass != FC_Combat)
				continue;
			if(!flAI.readyForAction)
				continue;
			double time = movement.eta(flAI.obj, sys.obj);
			uint at = 0;
			while(at < times.length && times[at] <= time)
				++at;
			ready.insertAt(at, flAI);
			times.insertAt(at, time);
		}

		double str = 0;
		for(uint i = 0, cnt = ready.length; i < cnt; ++i) {
			if(i * 2 >= cnt && sqr(str) >= theirStrength * ai.behavior.attackStrengthEnough)
				break;
			attackers.insertLast(ready[i]);
			str += sqrt(ready[i].strength);
		}
	}

	void startGathering(Battle@ atk, array<FleetAI@>& attackers) {
		if(attackers.length < 2)
			return;

		Region@ target = atk.system.obj;
		vec3d from;
		for(uint i = 0, cnt = attackers.length; i < cnt; ++i) {
			Object@ obj = attackers[i].obj;
			//There is nothing to gather before when we are already there
			if(obj.region is target)
				return;
			from += (obj.position - target.position).normalized();
		}
		//Fleets on opposite sides: use the side of the nearest one
		if(from.length < 0.3)
			from = attackers[0].obj.position - target.position;
		from += target.position;

		//Do not wait inside another enemy system
		array<double> angles = {0.0, 0.5, -0.5, 1.0, -1.0};
		for(uint i = 0, cnt = angles.length; i < cnt; ++i) {
			atk.gather.place(ai, target, from, angles[i]);
			auto@ inside = systems.getAI(getRegion(atk.gather.point));
			if(inside is null || inside.seenPresent & ai.enemyMask == 0)
				break;
		}

		atk.gather.overkill = ai.behavior.attackStrengthOverkill;
		atk.gather.active = true;
	}

	void sendFleetToJoin(Battle@ atk) {
		for(uint i = 0, cnt = fleets.fleets.length; i < cnt; ++i) {
			auto@ flAI = fleets.fleets[i];
			if(flAI.fleetClass != FC_Combat)
				continue;
			if(!flAI.readyForAction)
				continue;
			atk.join(ai, this, flAI);
			break;
		}
	}

	bool isFightingIn(Region@ reg) {
		for(uint i = 0, cnt = battles.length; i < cnt; ++i) {
			if(battles[i].system.obj is reg)
				return true;
		}
		return false;
	}

	//Looks at some visible enemy systems in every tick, so that we know their fleets before we plan an attack
	uint nextWatched = 0;
	void watchEnemySystems() {
		for(uint i = 0, cnt = min(systems.all.length, uint(4)); i < cnt; ++i) {
			auto@ sys = systems.all[nextWatched++ % systems.all.length];
			if(sys.obj.PlanetsMask & ai.enemyMask != 0 && sys.visibleNow(ai))
				memory.see(ai, sys.obj, getTotalFleetStrength(sys.obj, ai.enemyMask));
		}
	}

	void tick(double time) override {
		watchEnemySystems();
		for(uint i = 0, cnt = battles.length; i < cnt; ++i) {
			if(!battles[i].tick(ai, this, time)) {
				battles.removeAt(i);
				--i; --cnt;
			}
		}
	}

	double ourStrength;
	double curTime;
	SystemAI@ best;
	double totalWeight;
	SystemAI@ scout;
	uint scoutCount;
	void check(SystemAI@ sys, double baseWeight) {
		if(isFightingIn(sys.obj))
			return;

		if(!sys.visible) {
			sys.strengthCheck(ai, minInterval=5*60.0);
			if(sys.lastStrengthCheck < curTime - 5 * 60.0) {
				scoutCount += 1;
				if(randomd() < 1.0 / double(scoutCount))
					@scout = sys;
				return;
			}
		}
		else {
			sys.strengthCheck(ai, minInterval=60.0);
		}

		double theirStrength = expectedStrength(sys);
		if(!sys.visible)
			theirStrength *= ai.behavior.unseenStrengthFactor;
		if(ourStrength < theirStrength * ai.behavior.attackStrengthOverkill)
			return;

		double w = baseWeight;

		//Try to capture less important systems at first
		//TODO: This should flip when we go from border skirmishes to subjugation war
		uint capturable = 0;
		for(uint i = 0, cnt = sys.planets.length; i < cnt; ++i) {
			Planet@ pl = sys.planets[i];
			if(!ai.empire.isHostile(pl.owner))
				continue;
			if(pl.isProtected(ai.empire))
				continue;
			w /= 1.0 + double(pl.level);
			capturable += 1;
		}

		//Ignore protected systems
		if(capturable == 0)
			return;

		//See where their defenses are low
		if(theirStrength != 0) {
			double defRatio = ourStrength / theirStrength;
			if(defRatio > 4.0) {
				//We prefer destroying some minor assets over fighting an entirely undefended system,
				//because it hurts more to lose stuff.
				w *= 6.0;
			}
		}
		else {
			w *= 2.0;
		}

		totalWeight += w;
		if(randomd() < w / totalWeight)
			@best = sys;
	}

	int totalEnemySize(SystemAI@ sys) {
		int size = 0;
		for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
			Empire@ other = getEmpire(i);
			if(other.major && ai.empire.isHostile(other))
				size += sys.obj.getStrength(other);
		}
		return size;
	}

	bool isUnderAttack(SystemAI@ sys) {
		if(sys.obj.ContestedMask & ai.mask == 0)
			return false;
		if(totalEnemySize(sys) < 100) {
			if(sys.obj.SiegedMask & ai.mask == 0)
				return false;
		}
		return true;
	}

	double assignable(Battle& battle, FleetAI& fleet) {
		if(fleet.fleetClass != FC_Combat)
			return 0.0;
		double w = 1.0;
		if(fleet.mission !is null) {
			w *= 0.1;
			if(fleet.mission.priority >= MiP_High)
				w *= 0.1;
			if(fleet.mission.priority >= battle.curPriority)
				return 0.0;

			auto@ miss = cast<BattleMission>(fleet.mission);
			if(miss !is null && miss.battleIn is battle.system.obj)
				return 0.0;
		}

		if(fleet.mission is null && fleet.isHome && fleet.stationed is battle.system.obj) {
			//This should be allowed to fight always
		}
		else if(battle.curPriority >= MiP_Critical) {
			if(fleet.supplies < 0.25)
				return 0.0;
			if(fleet.fleetHealth < 0.25)
				return 0.0;
			if(fleet.filled < 0.2)
				return 0.0;
			//DOF - Do not send badly damaged flagships
			if(fleet.flagshipHealth < 0.5)
				return 0.0;

			if(fleet.obj.isMoving) {
				if(fleet.obj.velocity.length / fleet.obj.maxAcceleration > 16.0)
					w *= 0.1;
			}
		}
		else {
			if(!fleet.isFitForBattle)
				return 0.0;
		}
		if(sqr(sqrt(battle.ourStrength) + sqrt(fleet.strength)) < battle.enemyStrength * ai.behavior.battleStrengthOverkill)
			w *= 0.25;
		return w;
	}

	double winnability(Battle& battle) {
		double ours = sqrt(battle.ourStrength);
		double theirs = battle.enemyStrength;
		if(theirs <= 0.0)
			return 10.0;

		for(uint i = 0, cnt = fleets.fleets.length; i < cnt; ++i) {
			auto@ fleet = fleets.fleets[i];
			double w = assignable(battle, fleet);
			if(w != 0.0)
				ours += sqrt(fleet.strength);
		}
		ours *= ours;

		return ours / theirs;
	}

	void focusTick(double time) override {
		if(currentScout !is null) {
			if(currentScout.canceled || currentScout.completed)
				@currentScout = null;
		}

		//Change our behavior a little depending on the state
		ai.behavior.remnantAllowArbitraryClear = !relations.wantsAnyAttack() && battles.length == 0;

		//Find any systems that need defending
		//TODO: Defend allies at lowered priority
		for(uint i = 0, cnt = systems.owned.length; i < cnt; ++i) {
			SystemAI@ sys = systems.owned[i];
			if(!isUnderAttack(sys))
				continue;
			auto@ def = defenses.get(sys.obj);
			def.lastAttacked = gameTime;
			def.watchCapture(ai);
			if(!def.attack.ready(ai, true))
				continue;
			if(isFightingIn(sys.obj))
				continue;
			if(gameTime < def.nextDecision)
				continue;
			defend(sys);
			return;
		}
		defenses.clean();

		//Do attacks
		uint ready = fleets.countCombatReadyFleets();
		if(ready != 0 && gameTime >= nextAttack) {
			//See if we can start a new attack
			if(battles.length < ai.behavior.maxBattles && relations.wantsAnyAttack()
					&& (battles.length == 0 || ready > ai.behavior.battleReserveFleets)) {
				//Determine our own strength
				ourStrength = getCombatReadyStrength();

				//Evaluate systems to attack in our aggressive war
				@best = null;
				totalWeight = 0;
				curTime = gameTime;
				@scout = null;
				scoutCount = 0;
				//TODO: Consider aggressive wars against an empire to also be against that empire's vassals
				for(uint i = 0, cnt = intelligence.intel.length; i < cnt; ++i) {
					auto@ intel = intelligence.intel[i];
					if(intel is null)
						continue;

					auto@ relation = relations.get(intel.empire);
					if(!relation.wantsAttack(ai))
						continue;

					for(uint n = 0, ncnt = intel.shared.length; n < ncnt; ++n) {
						auto@ sys = intel.shared[n];
						check(sys, 20.0);
					}

					for(uint n = 0, ncnt = intel.theirBorder.length; n < ncnt; ++n) {
						auto@ sys = intel.theirBorder[n];
						check(sys, 1.0);
					}
				}

				//Make the attack with our fleets
				if(best !is null) {
					//The known strength can be a minute old, so look again before we send the fleets
					best.strengthCheck(ai, minInterval=0.0);
					if(ourStrength >= expectedStrength(best) * ai.behavior.attackStrengthOverkill)
						attack(best);
				}
				else if(scout !is null && currentScout is null) {
					if(log)
						ai.print("War requests scout to flyby "+scout.obj.name);
					@currentScout = scouting.scout(scout.obj);
				}
			}
		}
	}
};

AIComponent@ createWar() {
	return War();
}
