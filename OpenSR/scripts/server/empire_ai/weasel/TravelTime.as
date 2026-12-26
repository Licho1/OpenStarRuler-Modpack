// Travel time
// -----------
// How long our fleets need to a place, without FTL and with a hyperdrive jump. Uses the same conditions as ftl/Hyperdrive.as,
// which gives the jump order. Other FTL drives count as flights without FTL.
//

import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.Movement;
import empire_ai.weasel.BattleJudge;

import ftl;

from orders import OrderType;

//Shorter flights do not use the hyperdrive
const double JUMP_MIN_DISTANCE = 3000.0;

//Seconds that a jump to this place needs, INFINITY when the fleet does not jump. cost: FTL that we still have to pay for it
double jumpTime(Movement& movement, Object& obj, const vec3d& to, double& cost) {
	cost = 0;
	double distance = to.distanceTo(obj.position);
	Ship@ ship = cast<Ship>(obj);
	if(ship is null)
		return INFINITY;
	double speed = hyperdriveMaxSpeed(obj);
	if(speed <= 0)
		return INFINITY;
	if(obj.inFTL)
		return distance / speed;
	double charge = obj.owner.HyperdriveNeedCharge == 0 ? 0.0 : HYPERDRIVE_CHARGE_TIME;
	//The FTL is paid when the drive starts to charge
	if(obj.firstOrderType == OT_Hyperdrive)
		return charge + distance / speed;
	if(distance < JUMP_MIN_DISTANCE || !canHyperdrive(obj) || !canHyperdriveTo(obj, to))
		return INFINITY;
	//A gate or a wormhole can be the better way
	if(movement.getPathDistance(obj.position, to, obj.maxAcceleration) < distance * 0.6)
		return INFINITY;
	cost = hyperdriveCost(obj, to);
	return charge + distance / speed;
}

//Speed of the drive, 0: the fleet has none
double jumpSpeed(Object& obj) {
	return cast<Ship>(obj) is null ? 0.0 : hyperdriveMaxSpeed(obj);
}

//Seconds for a jump over this distance with a drive of this speed
double jumpTimeFor(double distance, double speed) {
	return distance < JUMP_MIN_DISTANCE ? INFINITY : HYPERDRIVE_CHARGE_TIME + distance / speed;
}

//Seconds until a fleet that has its orders already is there
double orderedTime(Movement& movement, Object& obj, const vec3d& to) {
	double time = movement.eta(obj, to);
	if(obj.inFTL || obj.firstOrderType == OT_Hyperdrive) {
		double cost = 0;
		time = min(time, jumpTime(movement, obj, to, cost));
	}
	return time;
}
