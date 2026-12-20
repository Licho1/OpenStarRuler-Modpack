enum OrderType {
	OT_Attack,
	OT_Goto,
	OT_Hyperdrive,
	OT_Move,
	OT_PickupOrder,
	OT_Capture,
	OT_Scan,
	OT_Refresh,
	OT_Fling,
	OT_OddityGate,
	OT_Slipstream,
	OT_Ability,
	OT_AutoExplore,
	OT_Wait,
	OT_Jumpdrive,
	OT_Chase,
	OT_Tow,
	OT_AutoCollect,
	OT_INVALID
};

bool isFTLOrder(uint type) {
	return type == OT_Hyperdrive || type == OT_Slipstream || type == OT_Fling || type == OT_Jumpdrive;
}

bool isTowOrder(uint type) {
	return type == OT_Tow || type == OT_AutoCollect;
}

void writeOrderTarget(Message& msg, Object@ target) {
	if(target !is null) {
		msg.write1();
		msg << target;
	}
	else {
		msg.write0();
	}
}

class OrderDesc : Serializable {
	uint type;
	bool hasMovement;
	vec3d moveDestination;
	//Object that a tow or auto-collect order works on
	Object@ target;

	void write(Message& msg) {
		msg << uint(type);
		if(hasMovement) {
			msg.write1();
			msg << moveDestination;
		}
		else {
			msg.write0();
		}
		if(isTowOrder(type))
			writeOrderTarget(msg, target);
	}

	void read(Message& msg) {
		msg >> type;
		hasMovement = msg.readBit();
		if(hasMovement)
			msg >> moveDestination;
		@target = null;
		if(isTowOrder(type) && msg.readBit())
			msg >> target;
	}
};
