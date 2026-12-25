// Gathering
// ---------
// Brings the fleets of an attack together in open space before the enemy system, so that they enter it at the
// same time and not one by one. War.as owns the fleets and gives the orders, this file decides where and when.
//

import empire_ai.weasel.WeaselAI;
import regions.regions;
import saving;

enum GatherResult {
	GR_Wait,
	GR_Go,
	GR_Abort,
};

final class Gathering {
	bool active = false;
	//Middle of the line on which the fleets wait
	vec3d point;
	//Direction from the line to the enemy system
	vec3d forward;
	//How far the fleets go into the system at the end
	double advance = 0;
	double deadline = 0;
	uint slots = 0;
	//How many times stronger than the enemy we have to be to go in
	double overkill = 1.5;

	void save(SaveFile& file) {
		file << active;
		file << point;
		file << forward;
		file << advance;
		file << deadline;
		file << slots;
		file << overkill;
	}

	void load(SaveFile& file) {
		file >> active;
		file >> point;
		file >> forward;
		file >> advance;
		file >> deadline;
		file >> slots;
		if(file >= SV_0166)
			file >> overkill;
	}

	//Sets the place outside the target system. angle turns it around the system, 0 is the side of 'from'.
	void place(AI& ai, Region& target, const vec3d& from, double angle) {
		vec3d dir = from - target.position;
		dir.y = 0;
		dir = quaterniond_fromAxisAngle(vec3d_up(), angle) * dir.normalized();
		point = target.position + dir * (target.radius + ai.behavior.gatherDistance);
		forward = dir * -1.0;
		advance = ai.behavior.gatherDistance + target.radius * 0.25;
	}

	//Slots go to both sides of the middle in turns: 0, 1, -1, 2, -2, ...
	vec3d waitPosition(AI& ai, uint slot) {
		double side = double((slot + 1) / 2) * (slot % 2 == 1 ? 1.0 : -1.0);
		return point + forward.cross(vec3d_up()).normalized() * (side * ai.behavior.gatherSpacing);
	}

	vec3d attackPosition(AI& ai, uint slot) {
		return waitPosition(ai, slot) + forward * advance;
	}

	//Whether a straight flight to the waiting line goes through the enemy system
	bool isBlocked(Region& target, const vec3d& from, const vec3d& to) {
		vec3d line = to - from;
		double length = line.length;
		if(length < 1.0)
			return false;
		vec3d dir = line / length;
		double along = (target.position - from).dot(dir);
		if(along <= 0 || along >= length)
			return false;
		return (from + dir * along).distanceTo(target.position) < target.radius;
	}

	//A point beside the enemy system for a flight in two parts, on the side of 'from'
	vec3d aroundPosition(Region& target, const vec3d& from, const vec3d& to) {
		vec3d around = quaterniond_fromAxisAngle(vec3d_up(), pi * 0.5) * (to - target.position);
		if(around.dot(from - target.position) < 0)
			around *= -1.0;
		return target.position + around * 1.3;
	}

	//here: strength of the fleets on the line, total: strength with the fleets on the way
	uint decide(AI& ai, double here, double total, double enemy, bool allHere, bool attacked) {
		double needed = enemy * overkill;

		//The enemy found us. Waiting for more fleets would only let it fight us one by one.
		if(attacked)
			return here >= needed ? GR_Go : GR_Abort;

		if(allHere) {
			if(total >= needed)
				return GR_Go;
			//The enemy got stronger. Leave some time for more fleets to be called.
			deadline = min(deadline, gameTime + ai.behavior.gatherExtraTime);
		}

		if(gameTime > deadline)
			return here >= needed ? GR_Go : GR_Abort;
		return GR_Wait;
	}
};
