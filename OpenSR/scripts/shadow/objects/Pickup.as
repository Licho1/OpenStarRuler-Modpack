import pickups;
import regions.regions;

tidy class PickupScript {
	void destroy(Pickup& obj) {
		leaveRegion(obj);
	}

	void syncInitial(Pickup& obj, Message& msg) {
		msg >> obj.PickupType;
		obj.readPickup(msg);
		obj.initPickup();
	}

	void syncDelta(Pickup& obj, Message& msg, double tDiff) {
		obj.readPickup(msg);
	}

	double tick(Pickup& obj, double time) {
		updateRegion(obj);
		obj.tickPickup(time);
		return 0.5;
	}
};

tidy class PickupControl : Component_PickupControl {
	const PickupType@ type;
	Object@[] protectors;
	//The pickup moves together with this protector (the first one).
	//When it is gone, the pickup stays where it is.
	Object@ anchor;
	bool anchorSet = false;
	vec3d offset;

	PickupControl() {
	}

	void generateMesh(Object& obj) {
		MeshDesc mesh;
		@mesh.model = type.model;
		@mesh.material = type.material;
		@mesh.iconSheet = type.iconSheet;
		mesh.iconIndex = type.iconIndex;
		mesh.memorable = true;
		bindMesh(obj, mesh);

		Node@ node = obj.getNode();
		node.customColor = true;
		node.color = Color(0x998888ff);
	}

	void initPickup(Object& obj) {
		Pickup@ pickup = cast<Pickup>(obj);
		@type = getPickupType(pickup.PickupType);

		generateMesh(obj);
	}

	Object@ getProtector() {
		if(protectors.length == 0)
			return null;
		return protectors[0];
	}

	bool get_isPickupProtected() {
		return protectors.length != 0;
	}

	bool isProtector(Object@ obj) {
		for(uint i = 0, cnt = protectors.length; i < cnt; ++i) {
			if(protectors[i] is obj)
				return true;
		}
		return false;
	}

	void tickPickup(Object& pickup, double time) {
		if(!anchorSet && protectors.length != 0) {
			anchorSet = true;
			@anchor = protectors[0];
			offset = anchor.position - pickup.position;
		}
		if(anchor !is null && (!anchor.valid || !isProtector(anchor)))
			@anchor = null;
		if(anchor !is null) {
			pickup.position = anchor.position - offset;
			pickup.velocity = anchor.velocity;
			pickup.acceleration = anchor.acceleration;
		}
		else {
			pickup.velocity = vec3d();
			pickup.acceleration = vec3d();
		}
	}

	void readPickup(Object& obj, Message& msg) {
		uint cnt = 0, prevCnt = protectors.length;
		msg >> cnt;
		protectors.length = cnt;
		for(uint i = 0; i < cnt; ++i)
			msg >> protectors[i];
	}
};
