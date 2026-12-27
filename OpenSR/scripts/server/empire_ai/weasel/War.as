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
import empire_ai.weasel.BattleJudge;
import empire_ai.weasel.CaptureTeam;
import empire_ai.weasel.PlanetValue;
import empire_ai.weasel.Defense;
import empire_ai.weasel.ThreatMap;
import empire_ai.weasel.Interception;
import empire_ai.weasel.AttackChoice;
import empire_ai.weasel.AttackPlanner;
import empire_ai.weasel.FlightPlan;
import empire_ai.weasel.TravelTime;
import empire_ai.weasel.FleetSharing;
import empire_ai.weasel.Recall;
import empire_ai.weasel.DefenceSupply;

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

//Money that we paid for a fleet with its support ships
double fleetCost(FleetAI& fleet) {
	Ship@ ship = cast<Ship>(fleet.obj);
	if(ship is null)
		return 0;
	double cost = ship.blueprint.design.total(HV_BuildCost);
	for(uint i = 0, cnt = ship.supportCount; i < cnt; ++i) {
		Ship@ support = cast<Ship>(ship.supportShip[i]);
		if(support !is null)
			cost += support.blueprint.design.total(HV_BuildCost);
	}
	return cost;
}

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
	//What the attack is for
	double attackValue = 0;
	//The empire that we raid with this attack
	Empire@ raidOn;

	double enemyStrength;
	double ourStrength;
	double lastCombat = 0;
	double bestCapturePct;
	double lastHadFleets = 0;
	//Strength of the enemy when we last saw it
	double seenStrength = 0;
	//Enemy fleets that fly to our system, and the seconds until they are here
	double comingStrength = 0;
	double comesIn = 0;
	Gathering gather;
	BattleJudge judge;
	double nextWeigh = 0;
	bool inCombat = false;
	bool isUnderSiege = false;
	//Whether the enemy did more than fly to our system or through it
	bool attacked = false;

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
		judge.save(file);
		file << nextWeigh;
		file << attacked;
		file << attackValue;
		file << raidOn;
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
			judge.load(file);
			file >> nextWeigh;
		}
		if(file >= SV_0167)
			file >> attacked;
		else
			attacked = true;
		if(file >= SV_0169) {
			file >> attackValue;
			file >> raidOn;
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
				time = max(time, orderedTime(war.movement, obj, around) + newtonArrivalTime(obj.maxAcceleration, position - around, vec3d()));
			}
			else {
				time = max(time, orderedTime(war.movement, obj, position));
			}
		}
		gather.deadline = gameTime + min(time * 1.25 + 30.0, isAttack ? ai.behavior.attackMaxTime : ai.behavior.gatherMaxTime);
	}

	//Updates what we know about the enemy in the system
	void updateEnemyStrength(AI& ai, War& war) {
		if(!ai.behavior.honestBattleIntel || system.visibleNow(ai)) {
			seenStrength = getVisibleStrength(system.obj, ai.enemyMask, ai.empire);
			enemyStrength = seenStrength;
			war.memory.see(ai, system.obj, seenStrength);
		}
		else {
			enemyStrength = seenStrength * ai.behavior.unseenStrengthFactor;
		}

		comingStrength = 0;
		comesIn = 0;
		Threat@ threat = war.threats.get(system.obj);
		//We have the planet before they are here
		if(threat !is null && isAttack && gameTime + captureLeft() < threat.arrival)
			@threat = null;
		if(threat !is null) {
			comingStrength = threat.strength;
			//When there are enemies already, the fight is now
			if(enemyStrength < 0.01)
				comesIn = max(threat.arrival - gameTime, 0.0);
			enemyStrength = sqr(sqrt(enemyStrength) + comingStrength);
		}
	}

	//Seconds until we have the first planet that we take now
	double captureLeft() {
		double left = INFINITY;
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
			auto@ pl = fleets[i].capturing;
			if(pl !is null && pl.owner.valid && fleets[i].arrived)
				left = min(left, captureSeconds(pl) * (1.0 - double(pl.capturePct)));
		}
		return left;
	}

	//Returns false when the attack is called off
	bool tickGathering(AI& ai, War& war) {
		if(fleets.length == 0) {
			//A defense starts again with other fleets
			if(!isAttack)
				gather.active = false;
			return true;
		}

		double here = 0, hereCost = 0, totalCost = 0, rest = 0;
		bool allHere = true, attacked = false;
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
			auto@ miss = fleets[i];
			double cost = isAttack ? 0.0 : fleetCost(miss.fleet);
			totalCost += cost;
			if(!miss.gathered) {
				allHere = false;
				if(!isAttack)
					rest = max(rest, orderedTime(war.movement, miss.fleet.obj, gather.waitPosition(ai, miss.slot)));
				continue;
			}
			hereCost += cost;
			here += sqrt(miss.fleet.strength);
			if(miss.fleet.obj.inCombat)
				attacked = true;
		}

		double theirs = sqrt(enemyStrength), total = sqrt(ourStrength);
		double needed = theirs * gather.overkill;
		double value = 0, deadline = INFINITY;
		if(!isAttack) {
			bool mustFight = false;
			war.stakes(system, value, deadline, mustFight);
			deadline += comesIn;
			needed = mustFight || total <= 0 ? 0.0 : neededStrength(ai.behavior.combat, theirs, value, totalCost / total);
		}
		uint result = decideGathering(ai.behavior.combat, here, total, needed, allHere, attacked, gather.deadline);
		if(result == GR_Wait && !isAttack) {
			if(goesEarly(ai.behavior.combat, here, hereCost, total, totalCost, rest, theirs, value, deadline))
				result = GR_Go;
		}
		if(result == GR_Wait)
			return true;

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
		double speed = other.velocity.length, acc = other.acceleration.length;
		if(speed < 1.0)
			return true;
		//When it brakes we know where it stops
		if(acc > 0.0001 && other.acceleration.dot(other.velocity) < 0 && inRegion(system.obj, other.position + other.velocity * (speed / (acc * 2.0))))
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
					ai.print((miss.fleet.obj.valid ? "BATTLE: another task for fleet " : "BATTLE: lost fleet ")+miss.fleet.obj.name, system.obj);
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

		if(isUnderSiege || (!isAttack && system.obj.SiegedMask & ai.mask != 0))
			attacked = true;
		for(uint i = 0, cnt = fleets.length; i < cnt && !attacked; ++i)
			attacked = fleets[i].fleet.obj.inCombat;

		//Wait for the other fleets before we go in
		if(gather.active && !tickGathering(ai, war))
			return false;

		//Leave together when the fight is not worth it anymore
		if(!gather.active && gameTime >= nextWeigh) {
			nextWeigh = gameTime + ai.behavior.combat.weighInterval;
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
			array<BattleMission@> free;
			for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
				auto@ miss = fleets[i];
				if(miss.capturing !is null) {
					bool possible = canCapture(ai, miss, miss.capturing) && miss.fleet.obj.hasOrders;
					if(possible && capturingSupplies(miss.capturing) > captureSupply(ai.empire, miss.capturing)) {
						inCombat = true;
						continue;
					}
					else {
						//Without this the fleet stays in orbit and loses the rest of its supplies for nothing
						if(possible) {
							if(war.log)
								ai.print("BATTLE: Stop the capture of "+miss.capturing.name+", not enough supplies", system.obj);
							miss.fleet.obj.clearOrders();
						}
						if(miss.capturing.owner is ai.empire && miss.captureFrom !is null) {
							war.relations.recordTakenFrom(miss.captureFrom, miss.capturing);
							//The whole team took it only once
							for(uint n = 0; n < cnt; ++n) {
								if(fleets[n].capturing is miss.capturing)
									@fleets[n].captureFrom = null;
							}
						}
						@miss.capturing = null;
						@miss.captureFrom = null;
					}
				}
				if(miss.arrived)
					free.insertLast(miss);
			}

			while(free.length != 0) {
				array<double> supplies;
				for(uint i = 0, cnt = free.length; i < cnt; ++i)
					supplies.insertLast(free[i].fleet.remainingSupplies);

				Planet@ bestCapture;
				array<uint>@ bestTeam;
				double totalWeight = 0;

				for(uint i = 0, cnt = system.planets.length; i < cnt; ++i) {
					Planet@ check = system.planets[i];
					if(!canCapture(ai, free[0], check) || isCapturing(check))
						continue;

					//Make sure we have the supplies remaining to capture
					auto@ team = captureTeam(supplies, captureSupply(ai.empire, check) * ai.behavior.captureSupplyEstimate);
					if(team.length == 0)
						continue;

					double str = check.getFleetStrength();
					double w = 1.0;
					w *= check.getLoyaltyFacing(ai.empire);
					if(str != 0)
						w /= str;

					totalWeight += w;
					if(bestCapture is null || randomd() < w / totalWeight) {
						@bestCapture = check;
						@bestTeam = team;
					}
				}

				if(bestCapture is null)
					break;

				if(war.log)
					ai.print("BATTLE: Capture "+bestCapture.name+" with "+bestTeam.length+" fleets", system.obj);
				for(uint i = 0, cnt = bestTeam.length; i < cnt; ++i) {
					auto@ miss = free[bestTeam[i]];
					@miss.capturing = bestCapture;
					@miss.captureFrom = bestCapture.owner;
					miss.fleet.obj.addCaptureOrder(bestCapture);
				}
				for(int i = int(free.length) - 1; i >= 0; --i) {
					if(free[i].capturing !is null)
						free.removeAt(i);
				}
				inCombat = true;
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
		if(!inCombat && comingStrength > 0) {
			curPriority = MiP_High;
			lastCombat = gameTime;
		}
		else if(!inCombat && !isAttack && !attacked && !anyArrived && enemyStrength < 0.01 && gameTime > lastCombat + ai.behavior.combat.threatRelease) {
			release(ai, war);
			return false;
		}
		else if(!inCombat && !isAttack && gather.active && fleets.length != 0) {
			//The planet can fall before all fleets are there. They still come to take it back
			curPriority = MiP_High;
			lastCombat = gameTime;
		}
		else if(!inCombat && (anyArrived || !isAttack)) {
			//TODO: Don't start this countdown until we've actually arrived
			if(gameTime > lastCombat + 90.0) {
				for(uint i = 0, cnt = fleets.length; i < cnt; ++i)
					fleets[i].completed = true;
				if(war.log)
					ai.print("BATTLE: ended", system.obj);
				//What we saw during the battle is destroyed or gone
				war.memory.replace(system.obj, seenStrength);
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

	//Lets the judge decide which fleets fight here and gives the orders. Returns false when we give the battle up.
	bool weigh(AI& ai, War& war) {
		bool mustFight = false;
		double value = attackValue > 0 ? attackValue : ai.behavior.attackValue, deadline = INFINITY;
		if(!isAttack)
			war.stakes(system, value, deadline, mustFight);

		array<FightOption@> options;
		array<FleetAI@> candidates;
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
			auto@ fleet = fleets[i].fleet;
			auto@ option = war.fightOption(fleet, system, candidates);
			option.joined = true;
			//Fleets that gathered enter as one group
			option.here = fleets[i].arrived || fleets[i].gathered || fleet.obj.region is system.obj;
			option.fighting = fleet.obj.region is system.obj && fleet.obj.inCombat;
			options.insertLast(option);
		}
		for(uint i = 0, cnt = war.fleets.fleets.length; i < cnt; ++i) {
			auto@ fleet = war.fleets.fleets[i];
			//Fleets of an attack are asked below
			if(!isAttack && ai.behavior.recallFleets && war.attackOf(fleet) !is null)
				continue;
			if(war.assignable(this, fleet) <= 0)
				continue;
			options.insertLast(war.fightOption(fleet, system, candidates));
		}
		if(!isAttack && ai.behavior.recallFleets && enemyStrength > 0)
			war.addRecalled(this, options, candidates, value, deadline, mustFight);
		if(!isAttack && ai.behavior.shareFleets && enemyStrength > 0)
			war.addShared(this, options, candidates, value, deadline, mustFight);
		shareFTL(options, ai.empire.FTLStored);
		//Nobody waits that long, except for the home planet
		if(!mustFight)
			dropLate(options, isAttack ? ai.behavior.attackMaxTime : ai.behavior.gatherMaxTime);
		if(isAttack) {
			double cost = 0;
			for(uint i = 0, cnt = options.length; i < cnt; ++i) {
				if(options[i].joined)
					cost += options[i].cost;
			}
			value = max(value, cost * ai.behavior.combat.attackValuePart);
		}
		if(comesIn > 0)
			waitForEnemy(options, comesIn);

		uint decision = judge.decide(ai.behavior.combat, options, sqrt(enemyStrength), value, deadline, mustFight, isAttack);
		if(decision == BD_Stay)
			return true;

		auto@ plan = judge.plan;
		if(war.log) {
			ai.print("WEIGH: "+(decision == BD_Fight ? "fight" : (decision == BD_Gather ? "gather" : "withdraw"))
				+", value "+int(value)+" falls in "+(deadline == INFINITY ? "-" : ""+int(deadline))
				+" theirs "+int(sqrt(enemyStrength))+" here "+int(judge.here)+" score "+int(judge.hereScore)
				+" plan "+plan.count+" fleets "+int(plan.strength)+" in "+int(plan.arrival)+"s score "+(plan.count == 0 ? 0 : int(plan.score))
				+(plan.gather ? " gather" : ""), system.obj);
		}
		if(decision == BD_Withdraw) {
			withdraw(ai, war);
			return false;
		}

		array<FleetAI@> chosen;
		for(uint i = 0; i < plan.count; ++i)
			chosen.insertLast(candidates[options[i].index]);
		if(decision == BD_Gather)
			war.startRelief(this, chosen);
		for(uint i = 0, cnt = chosen.length; i < cnt; ++i) {
			if(!has(chosen[i]))
				join(ai, war, chosen[i]);
		}
		if(decision == BD_Gather) {
			setGatherDeadline(ai, war);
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
			war.sendToSafety(fleets[i].fleet, system.obj);
			fleets[i].canceled = true;
		}
		//Fleets that are based in the system do not wait there for the enemy
		if(!isAttack) {
			for(uint i = 0, cnt = war.fleets.fleets.length; i < cnt; ++i) {
				auto@ fleet = war.fleets.fleets[i];
				if(fleet.fleetClass == FC_Combat && fleet.mission is null && fleet.obj.valid && fleet.obj.region is system.obj)
					war.sendToSafety(fleet, system.obj);
			}
		}
		if(isAttack)
			war.nextAttack = gameTime + ai.behavior.attackAbortPause;
		else
			war.defenses.get(system.obj).nextDecision = gameTime + ai.behavior.combat.giveUpPause;
	}

	//The enemy flew past us, so our fleets turn back
	void release(AI& ai, War& war) {
		if(war.log)
			ai.print("BATTLE: nobody attacks, "+fleets.length+" fleets turn back", system.obj);
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
			auto@ fleet = fleets[i].fleet;
			fleets[i].canceled = true;
			if(fleet.stationed !is null)
				war.movement.move(fleet.obj, fleet.stationed, spread=true);
			else
				fleet.obj.clearOrders();
		}
		war.memory.replace(system.obj, seenStrength);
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

	//Supplies of all fleets that take this planet
	double capturingSupplies(Planet@ pl) {
		double supplies = 0;
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
			if(fleets[i].capturing is pl && fleets[i].fleet.obj.hasOrders)
				supplies += fleets[i].fleet.remainingSupplies;
		}
		return supplies;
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
	ThreatMap threats;

	//Not before this time we start a new attack
	double nextAttack = 0;
	AttackPlanner planner;
	double nextPlan = 0;
	double nextPlanLog = 0;
	//How long we already see a chance for a raid
	Reaction raidChance;
	DefenceSupply supply;

	void create() {
		@fleets = cast<Fleets>(ai.fleets);
		@intelligence = cast<Intelligence>(ai.intelligence);
		@relations = cast<Relations>(ai.relations);
		@movement = cast<Movement>(ai.movement);
		@scouting = cast<Scouting>(ai.scouting);
		@systems = cast<Systems>(ai.systems);
		@military = cast<Military>(ai.military);
		planetValue.create(ai);
		supply.create(ai, planetValue);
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
		threats.save(file);
		raidChance.save(file);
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
		if(file >= SV_0167)
			threats.load(file);
		if(file >= SV_0169)
			raidChance.load(file);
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

	//plan: the fleets that we send. Without it the nearest fleets go
	Battle@ attack(SystemAI@ sys, PlannedAttack@ plan = null) {
		Battle atk;
		@atk.system = sys;
		atk.isAttack = true;
		atk.curPriority = MiP_High;
		@atk.staging = military.getStagingFor(sys.obj);

		atk.seenStrength = expectedStrength(sys);

		if(log)
			ai.print("Organizing an attack against "+sys.obj.name);

		array<FleetAI@> attackers;
		if(plan is null) {
			selectAttackers(sys, attackers);
		}
		else {
			atk.attackValue = plan.plan.worth;
			if(plan.plan.raid) {
				@atk.raidOn = plan.empire;
				relations.get(plan.empire).startRaidPause(ai);
			}
			for(uint i = 0; i < plan.plan.count; ++i)
				attackers.insertLast(plan.fleets[plan.options[i].index]);
		}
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

	//The index of the option is the place of the fleet in the list
	FightOption@ fightOption(FleetAI@ fleet, SystemAI@ sys, array<FleetAI@>& list) {
		FightOption option;
		option.index = list.length;
		option.strength = sqrt(max(fleet.strength, 0.0));
		option.cost = fleetCost(fleet);
		if(fleet.obj.region !is sys.obj) {
			vec3d edge;
			getNearPosition(fleet.obj, sys.obj, edge);
			option.arrival = movement.eta(fleet.obj, sys.obj);
			option.entry = min(movement.eta(fleet.obj, edge), option.arrival);
			option.flight = option.arrival;
			option.jump = jumpTime(movement, fleet.obj, edge, option.jumpCost);
		}
		list.insertLast(fleet);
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
			value += max(planetValue.value(ai, pl), ai.behavior.combat.minPlanetValue);
		}
		return value;
	}

	//Seconds until the first of our planets falls when its siege has not started. A planet with support ships has no siege.
	double holdTime(SystemAI@ sys) {
		auto@ rules = ai.behavior.combat;
		double left = INFINITY;
		for(uint i = 0, cnt = sys.planets.length; i < cnt; ++i) {
			Planet@ pl = sys.planets[i];
			if(pl.valid && pl.owner is ai.empire)
				left = min(left, captureSeconds(pl) + (pl.supportCount > rules.reserveSupports ? rules.supplyHoldTime : 0.0));
		}
		return left == INFINITY ? rules.fallTimeGuess : max(left, rules.fallTimeGuess);
	}

	//What we fight for in a defense, and how many seconds are left until the enemy takes it
	void stakes(SystemAI@ sys, double& value, double& deadline, bool& mustFight) {
		auto@ def = defenses.get(sys.obj);
		def.lastAttacked = gameTime;
		def.watchCapture(ai);
		if(gameTime > def.ownedTime + ai.behavior.combat.weighInterval) {
			def.home = false;
			def.owned = systemValue(sys, def.home);
			def.ownedTime = gameTime;
		}
		double owned = def.owned;
		mustFight = def.home;
		//Planets that fell can be taken back
		def.value = max(def.value, owned);
		value = owned + (def.value - owned) * ai.behavior.combat.retakeValueFactor;
		deadline = def.capture.timeLeft;
		if(deadline == INFINITY && sys.obj.PlanetsMask & ai.mask != 0)
			deadline = ai.behavior.defenceSupply ? holdTime(sys) : ai.behavior.combat.fallTimeGuess;
	}

	//Brings the fleets of a defense together outside the system. Fleets that are inside leave it.
	void startRelief(Battle@ battle, array<FleetAI@>& chosen) {
		Region@ target = battle.system.obj;
		vec3d from;
		for(uint i = 0, cnt = chosen.length; i < cnt; ++i) {
			Object@ obj = chosen[i].obj;
			if(obj.region !is target)
				from += (obj.position - target.position).normalized();
		}
		if(from.length < 0.3)
			from = chosen[chosen.length - 1].obj.position - target.position;
		placeGathering(battle, from + target.position);
		battle.gather.slots = 0;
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

	void sendToSafety(FleetAI@ fleet, Region@ danger) {
		Region@ safe = safeSystem(fleet.obj, danger);
		if(safe is null && fleet.stationed !is danger)
			@safe = fleet.stationed;
		if(safe is null || fleet.obj.region is safe) {
			//Forget the flight to the battle
			if(fleet.obj.region !is danger)
				fleet.obj.clearOrders();
			if(safe is null)
				return;
		}
		military.stationFleet(fleet, safe);
		if(fleet.obj.region !is safe)
			movement.move(fleet.obj, safe, MP_Critical, spread=true);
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
			//Fleets get new supports and supplies at a base or a factory
			if(military.getBase(sys.obj) !is null || planetValue.construction.getFactory(sys.obj) !is null)
				dist *= 0.5;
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

	//The side of the enemy system from which we come, but not inside another enemy system
	void placeGathering(Battle@ battle, const vec3d& from) {
		array<double> angles = {0.0, 0.5, -0.5, 1.0, -1.0};
		for(uint i = 0, cnt = angles.length; i < cnt; ++i) {
			battle.gather.place(ai, battle.system.obj, from, angles[i]);
			auto@ inside = systems.getAI(getRegion(battle.gather.point));
			if(inside is null || inside.seenPresent & ai.enemyMask == 0)
				break;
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

		placeGathering(atk, from);
		atk.gather.overkill = sqrt(ai.behavior.attackStrengthOverkill);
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
				memory.see(ai, sys.obj, getVisibleStrength(sys.obj, ai.enemyMask, ai.empire));
		}
	}

	//Sends free support ships to our planets. Goes on when our fleets gave a system up.
	void supplyPlanets() {
		array<AttackedPlace@> attacked;
		for(uint i = 0, cnt = systems.owned.length; i < cnt; ++i) {
			auto@ sys = systems.owned[i];
			Threat@ threat = threats.get(sys.obj);
			bool here = isUnderAttack(sys);
			//Before that we did not have the time to react
			if(here) {
				auto@ def = defenses.get(sys.obj);
				here = def.attack.due >= 0 && gameTime >= def.attack.due;
			}
			if(!here && threat is null)
				continue;
			AttackedPlace place;
			@place.system = sys;
			place.theirs = sqrt(max(expectedStrength(sys), 0.0));
			if(threat !is null) {
				place.theirs += threat.strength;
				if(!here)
					place.enemyIn = max(threat.arrival - gameTime, 0.0);
			}
			for(uint n = 0, ncnt = battles.length; n < ncnt; ++n) {
				if(!battles[n].isAttack && battles[n].system is sys)
					place.help = sqrt(max(battles[n].ourStrength, 0.0));
			}
			attacked.insertLast(place);
		}
		supply.log = log;
		supply.tick(ai, attacked);
	}

	void tick(double time) override {
		watchEnemySystems();
		double strength = 0;
		for(uint i = 0, cnt = fleets.fleets.length; i < cnt; ++i) {
			if(fleets.fleets[i].fleetClass == FC_Combat)
				strength += sqrt(max(fleets.fleets[i].strength, 0.0));
		}
		//Also watch who flies to the systems that we attack
		array<SystemAI@> watched = systems.owned;
		for(uint i = 0, cnt = battles.length; i < cnt; ++i) {
			if(battles[i].isAttack && watched.find(battles[i].system) < 0)
				watched.insertLast(battles[i].system);
		}
		threats.update(ai, intelligence, watched, strength, log);
		for(uint i = 0, cnt = battles.length; i < cnt; ++i) {
			if(!battles[i].tick(ai, this, time)) {
				if(battles[i].raidOn !is null)
					relations.get(battles[i].raidOn).startRaidPause(ai);
				battles.removeAt(i);
				--i; --cnt;
			}
		}
		if(ai.behavior.defenceSupply && gameTime >= supply.nextPlan)
			supplyPlanets();
	}

	double ourStrength;
	double curTime;
	SystemAI@ best;
	double totalWeight;
	SystemAI@ scout;
	uint scoutCount;
	//Rates all enemy systems that we know and attacks the best one. Looks at a system again before the fleets leave when that is possible.
	void planAttacks() {
		if(gameTime < nextPlan)
			return;
		nextPlan = gameTime + ai.behavior.attackPlanInterval;
		planner.clear();
		@scout = null;
		scoutCount = 0;
		//Without a way back our fleets stay at home while somebody attacks us
		bool defending = false;
		for(uint i = 0, cnt = battles.length; i < cnt && !ai.behavior.recallFleets; ++i) {
			if(!battles[i].isAttack)
				defending = true;
		}
		for(uint i = 0, cnt = intelligence.intel.length; i < cnt; ++i) {
			auto@ intel = intelligence.intel[i];
			if(intel is null)
				continue;
			auto@ relation = relations.get(intel.empire);
			bool conquest = relation.wantsAttack(ai), raid = !defending && relation.canRaid(ai);
			if(!conquest && !raid)
				continue;
			for(uint n = 0, ncnt = intel.theirOwned.length; n < ncnt; ++n)
				planAttackOn(intel.theirOwned[n], conquest, raid);
		}
		double total = 0, away = 0;
		for(uint i = 0, cnt = fleets.fleets.length; i < cnt; ++i) {
			if(fleets.fleets[i].fleetClass == FC_Combat)
				total += sqrt(fleets.fleets[i].strength);
		}
		for(uint i = 0, cnt = battles.length; i < cnt; ++i) {
			for(uint n = 0, ncnt = battles[i].fleets.length; n < ncnt && battles[i].isAttack; ++n)
				away += sqrt(battles[i].fleets[n].fleet.strength);
		}
		auto@ plan = planner.choose(ai.behavior.combat, total, away);
		if(log && plan is null && gameTime >= nextPlanLog) {
			nextPlanLog = gameTime + 60.0;
			for(uint i = 0, cnt = planner.attacks.length; i < cnt; ++i) {
				auto@ atk = planner.attacks[i];
				ai.print("NO PLAN: stop "+atk.plan.stop+" value "+int(atk.target.value)+" loss "+int(atk.target.loss)+" defence "+int(atk.target.defence)
					+" supply "+int(atk.target.supply)+" of "+int(atk.suppliesOf(2))+" others "+atk.target.others.length+" fleets "+atk.fleets.length+" chance "+int(atk.plan.chance * 100)+" %"
					+(atk.target.conquest ? "" : " raid only")+(atk.target.raidAllowed ? "" : " no raids"), atk.system.obj);
			}
		}
		bool raidNow = raidChance.ready(ai.behavior.combat, planner.anyRaid);
		if(plan !is null && plan.plan.raid && !raidNow)
			return;
		if(plan !is null) {
			if(log)
				ai.print((plan.plan.raid ? "PLAN RAID: value " : "PLAN: value ")+int(plan.target.value)+" defence "+int(plan.target.defence)+" capture "+int(plan.target.captureTime)
					+"s, "+plan.plan.count+" of "+plan.fleets.length+" fleets "+int(plan.plan.strength)+" in "+int(plan.plan.arrival)
					+"s, theirs until then "+int(plan.plan.theirs)+", keep "+int(plan.plan.keep * 100)+" %, score "+int(plan.plan.score), plan.system.obj);
			attack(plan.system, plan);
		}
		else if(scout !is null && currentScout is null) {
			if(log)
				ai.print("War requests scout to flyby "+scout.obj.name);
			@currentScout = scouting.scout(scout.obj);
		}
	}

	void planAttackOn(SystemAI@ sys, bool conquest, bool raid) {
		if(!sys.explored || isFightingIn(sys.obj))
			return;
		sys.strengthCheck(ai, minInterval=5.0);
		if(sys.lastStrengthCheck < gameTime - 5.0 * 60.0) {
			//A scout looks at systems near our border first
			if(sys.outsideBorder || sys.owned) {
				scoutCount += 1;
				if(randomd() < 1.0 / double(scoutCount))
					@scout = sys;
			}
			return;
		}
		double defence = expectedStrength(sys);
		if(!sys.visibleNow(ai))
			defence *= ai.behavior.unseenStrengthFactor;
		auto@ atk = planner.add(ai, intelligence, sys, sqrt(defence), sys.seenPresent & ai.mask != 0, conquest, raid);
		if(atk is null)
			return;
		for(uint i = 0, cnt = fleets.fleets.length; i < cnt; ++i) {
			auto@ fleet = fleets.fleets[i];
			if(fleet.fleetClass != FC_Combat || !fleet.readyForAction)
				continue;
			auto@ option = fightOption(fleet, sys, atk.fleets);
			option.supply = fleet.remainingSupplies;
			atk.options.insertLast(option);
		}
		shareFTL(atk.options, ai.empire.FTLStored);
		dropLate(atk.options, ai.behavior.attackMaxTime);
	}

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
			if(!ai.empire.isHostile(pl.visibleOwnerToEmp(ai.empire)))
				continue;
			if(pl.isProtected(ai.empire))
				continue;
			w /= 1.0 + double(pl.visibleLevelToEmp(ai.empire));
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
			//Other defences are asked in addShared(). After their fight the fleets are free
			if(ai.behavior.shareFleets && miss !is null && miss.priority > MiP_Normal && attackOf(fleet) is null)
				return 0.0;
		}

		if(fleet.mission is null && fleet.isHome && fleet.stationed is battle.system.obj) {
			//This should be allowed to fight always
		}
		else if(battle.curPriority >= MiP_Critical || battle.comingStrength > 0) {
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

	//The attack that the fleet takes part in, or null
	Battle@ attackOf(FleetAI@ fleet) {
		auto@ miss = cast<BattleMission>(fleet.mission);
		if(miss is null)
			return null;
		for(uint i = 0, cnt = battles.length; i < cnt; ++i) {
			if(battles[i].isAttack && battles[i].fleets.find(miss) >= 0)
				return battles[i];
		}
		return null;
	}

	//Asks every attack whether its fleets are needed more in this defence, and adds the fleets of the one that helps most
	void addRecalled(Battle@ battle, array<FightOption@>& options, array<FleetAI@>& candidates, double value, double deadline, bool mustFight) {
		auto@ rules = ai.behavior.combat;
		array<FightOption@> own = copyOptions(options);
		shareFTL(own, ai.empire.FTLStored);
		DefenceTask task = defenceTask(battle, value, deadline, mustFight);
		double without = defenceScore(rules, own, task);

		Battle@ best;
		double bestGain = 0;
		for(uint i = 0, cnt = battles.length; i < cnt; ++i) {
			auto@ atk = battles[i];
			if(!atk.isAttack || atk.fleets.length == 0)
				continue;
			array<FightOption@> all = copyOptions(options);
			array<FleetAI@> list;
			RecallQuestion question;
			double strength = 0;
			bool fighting = false;
			for(uint n = 0, ncnt = atk.fleets.length; n < ncnt; ++n) {
				auto@ fleet = atk.fleets[n].fleet;
				double cost = fleetCost(fleet);
				strength += sqrt(fleet.strength);
				question.cost += cost;
				if(fleet.obj.inCombat && atk.enemyStrength > 0)
					fighting = true;
				if(canHelp(fleet))
					all.insertLast(fightOption(fleet, battle.system, list));
			}
			if(list.length == 0)
				continue;
			shareFTL(all, ai.empire.FTLStored);
			for(uint n = options.length, ncnt = all.length; n < ncnt; ++n)
				question.back = max(question.back, all[n].arrival - battle.comesIn);
			question.deadline = deadline;
			question.captureLeft = atk.captureLeft();
			question.attackScore = fightScore(rules, strength, sqrt(atk.enemyStrength), atk.attackValue > 0 ? atk.attackValue : ai.behavior.attackValue, question.cost);
			question.leaveCost = fighting ? question.cost * rules.withdrawLoss : 0.0;
			question.without = without;
			question.withThem = defenceScore(rules, all, task);
			uint answer = decideRecall(rules, question);
			if(log && answer != RA_Stay)
				ai.print("RECALL: "+(answer == RA_Leave ? "come back from " : "wait at ")+atk.system.obj.name+", back in "+int(question.back)+" falls in "+int(min(deadline, 9999.0))
					+" with them "+int(question.withThem)+" without "+int(question.without)+" attack "+int(question.attackScore)+" leaving costs "+int(question.leaveCost)
					+" capture "+int(min(question.captureLeft, 9999.0)), battle.system.obj);
			if(answer != RA_Leave || (best !is null && question.withThem - question.attackScore <= bestGain))
				continue;
			bestGain = question.withThem - question.attackScore;
			@best = atk;
		}
		if(best is null)
			return;
		for(uint i = 0, cnt = best.fleets.length; i < cnt; ++i) {
			if(canHelp(best.fleets[i].fleet))
				options.insertLast(fightOption(best.fleets[i].fleet, battle.system, candidates));
		}
	}

	DefenceTask@ defenceTask(Battle@ battle, double value, double deadline, bool mustFight) {
		DefenceTask task;
		task.theirs = sqrt(battle.enemyStrength);
		task.value = value;
		task.deadline = deadline;
		task.mustFight = mustFight;
		task.comesIn = battle.comesIn;
		return task;
	}

	//For the choice between two systems the home planet counts with a higher value. A defence at any price would keep one fleet there for nothing
	DefenceTask@ sharedTask(Battle@ battle, double value, double deadline, bool isHome) {
		return defenceTask(battle, isHome ? value + ai.behavior.combat.supplyHomeValue : value, deadline, false);
	}

	//Asks every other defence whether its fleets are needed more here, and adds the fleets of the one where that is true the most
	void addShared(Battle@ battle, array<FightOption@>& options, array<FleetAI@>& candidates, double value, double deadline, bool mustFight) {
		auto@ rules = ai.behavior.combat;
		DefenceTask@ here = sharedTask(battle, value, deadline, mustFight);
		array<FleetAI@> best;
		double bestGain = 0;
		string from;
		for(uint i = 0, cnt = battles.length; i < cnt; ++i) {
			auto@ other = battles[i];
			if(other.isAttack || other is battle || other.fleets.length == 0)
				continue;
			array<FleetAI@> list, unused;
			array<FightOption@> busy, stay;
			for(uint n = 0, ncnt = other.fleets.length; n < ncnt; ++n) {
				auto@ fleet = other.fleets[n].fleet;
				//Fleets that already left to another battle in this tick
				if(fleet.mission !is other.fleets[n] || !fleet.obj.valid)
					continue;
				auto@ option = fightOption(fleet, other.system, unused);
				option.fighting = fleet.obj.region is other.system.obj && fleet.obj.inCombat;
				option.index = list.length;
				stay.insertLast(option);
				busy.insertLast(fightOption(fleet, battle.system, list));
			}
			//The same FTL can be used only once
			array<FightOption@> all = copyOptions(options);
			for(uint n = 0, ncnt = busy.length; n < ncnt; ++n)
				all.insertLast(busy[n]);
			shareFTL(all, ai.empire.FTLStored);
			shareFTL(stay, ai.empire.FTLStored);
			array<FightOption@> free;
			for(uint n = 0, ncnt = options.length; n < ncnt; ++n)
				free.insertLast(all[n]);
			for(int n = int(busy.length) - 1; n >= 0; --n) {
				if(!canHelp(list[busy[n].index]))
					busy.removeAt(n);
			}
			if(!mustFight)
				dropLate(busy, ai.behavior.gatherMaxTime);
			if(busy.length == 0)
				continue;
			double thereValue = 0, thereDeadline = INFINITY, gain = 0;
			bool thereMust = false;
			stakes(other.system, thereValue, thereDeadline, thereMust);
			//Without an enemy only the planets that they take back hold them
			if(other.enemyStrength <= 0) {
				auto@ def = defenses.get(other.system.obj);
				thereValue = (def.value - def.owned) * rules.retakeValueFactor;
				thereMust = false;
			}
			uint count = fleetsToTake(rules, here, free, busy, sharedTask(other, thereValue, thereDeadline, thereMust), stay, gain);
			if(count == 0 || gain <= bestGain)
				continue;
			bestGain = gain;
			from = other.system.obj.name;
			best.length = 0;
			for(uint n = 0; n < count; ++n)
				best.insertLast(list[busy[n].index]);
		}
		if(log && best.length != 0)
			ai.print("SHARE: "+best.length+" fleets of the defence of "+from+", gain "+int(bestGain)+" value "+int(value)+" falls in "+int(min(deadline, 9999.0)), battle.system.obj);
		for(uint i = 0, cnt = best.length; i < cnt; ++i)
			options.insertLast(fightOption(best[i], battle.system, candidates));
	}

	//Whether a fleet can fight to save one of our planets, also when it is not in the best condition
	bool canHelp(FleetAI@ fleet) {
		return fleet.obj.valid && fleet.supplies >= 0.25 && fleet.fleetHealth >= 0.25 && fleet.filled >= 0.2 && fleet.flagshipHealth >= 0.5;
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
			if(!def.attack.ready(ai.behavior.combat, true))
				continue;
			if(isFightingIn(sys.obj))
				continue;
			if(gameTime < def.nextDecision)
				continue;
			defend(sys);
			return;
		}
		//Prepare for enemy fleets that fly to us
		for(uint i = 0, cnt = systems.owned.length; i < cnt; ++i) {
			SystemAI@ sys = systems.owned[i];
			if(threats.get(sys.obj) is null || isFightingIn(sys.obj) || gameTime < defenses.get(sys.obj).nextDecision)
				continue;
			if(log)
				ai.print("Enemy fleets fly to "+sys.obj.name);
			//Not as important as an attack that has already started
			defend(sys).curPriority = MiP_High;
			return;
		}
		defenses.clean();

		//Do attacks
		uint ready = fleets.countCombatReadyFleets();
		if(ready != 0 && gameTime >= nextAttack) {
			//See if we can start a new attack
			if(battles.length < ai.behavior.maxBattles && (relations.wantsAnyAttack() || relations.canRaidAny())
					&& (battles.length == 0 || ai.behavior.recallFleets || ready > ai.behavior.battleReserveFleets)) {
				if(ai.behavior.plannedAttacks) {
					planAttacks();
					return;
				}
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
