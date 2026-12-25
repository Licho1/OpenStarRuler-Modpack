// The AI uses tractor ships with the Auto-collect order (empire_ai.weasel.Salvage).
import object_creation;
import artifacts;
import tractor_tow;
import orders;
import systems;
import Artifact@ createArtifact(const vec3d&, const ArtifactType@, Region@ region = null) from "objects.Artifact";
import bool isSalvageDesign(const Design@ dsg) from "empire_ai.weasel.Salvage";

bool isAIEmpire(Empire@ emp) {
	return emp !is null && emp.valid && emp.major && emp !is playerEmpire && emp.planetCount > 0;
}

bool hasTowOrder(Object@ obj) {
	return obj !is null && obj.valid && obj.orderCount > 0 && obj.orderType[0] == OT_AutoCollect;
}

//A system next to the empire's home system without any planets of any empire.
Region@ findFreeNeighbour(Empire@ emp, Region@ home) {
	auto@ desc = getSystem(home);
	if(desc is null)
		return null;
	for(uint i = 0, cnt = desc.adjacent.length; i < cnt; ++i) {
		Region@ reg = getSystem(desc.adjacent[i]).object;
		if(reg.PlanetsMask == 0)
			return reg;
	}
	return null;
}

class SalvageScenario {
	Empire@ emp;
	Ship@ ship;
	Artifact@ artifact;
	Region@ from;
	uint phase = 0;
	bool towing = false;
	double towAt = 0;
};

//An AI empire gets a tractor ship next to a free artifact in a system next to its home.
//The AI must give the ship the Auto-collect order by itself, and the ship must
//bring the artifact into a system with the AI's planets.
SalvageScenario scen;
bool test_ai_collects_artifact(double elapsed) {
	SalvageScenario@ sc = scen;
	if(sc.phase == 0) {
		Planet@ home;
		Region@ target;
		for(uint i = 0, cnt = getEmpireCount(); i < cnt && target is null; ++i) {
			Empire@ emp = getEmpire(i);
			if(!isAIEmpire(emp))
				continue;
			Planet@ pl = emp.planetList[0];
			if(pl is null || pl.region is null)
				continue;
			Region@ reg = findFreeNeighbour(emp, pl.region);
			if(reg !is null) {
				@sc.emp = emp;
				@home = pl;
				@target = reg;
			}
		}
		if(target is null) {
			testFail("no AI empire with a free neighbour system");
			return true;
		}
		@sc.from = target;
		target.ExploredMask |= sc.emp.mask;

		vec3d pos = target.position + vec3d(target.radius * 0.3, 0, target.radius * 0.3);
		@sc.artifact = createArtifact(pos, getArtifactType(0), target);
		const Design@ dsg = sc.emp.getDesign("Tractor");
		testCheck(dsg !is null, "AI empire has the Tractor design");
		if(dsg is null)
			return true;
		testCheck(isSalvageDesign(dsg), "Tractor design counts as a salvage design");
		@sc.ship = createShip(pos + vec3d(60.0, 0, 0), dsg, sc.emp, free=true);
		testLog(sc.emp.name + ": tractor ship and " + sc.artifact.name + " in " + target.name
			+ ", home " + home.region.name);
		gameSpeed = 10.0;
		sc.phase = 1;
		return false;
	}

	if(!sc.ship.valid) {
		testFail("the tractor ship was destroyed");
		gameSpeed = 1.0;
		return true;
	}
	if(!sc.towing && hasTowOrder(sc.ship)) {
		sc.towing = true;
		sc.towAt = elapsed;
		testLog("t=" + int(elapsed) + " AI gave the ship order: " + sc.ship.orderCount + " orders, first is Auto-collect");
	}

	Region@ reg = sc.artifact.region;
	if(sc.artifact.valid && reg !is null && reg.PlanetsMask & sc.emp.mask != 0) {
		testLog("t=" + int(elapsed) + " artifact is in " + reg.name);
		testCheck(sc.towing, "the AI gave the tractor ship the tow order");
		gameSpeed = 1.0;
		return true;
	}
	if(elapsed > 120.0 && !sc.towing) {
		testFail("the AI did not give the tractor ship the Auto-collect order");
		gameSpeed = 1.0;
		return true;
	}
	if(elapsed > 1500.0) {
		testFail("artifact was not brought to the AI's space; it is in "
			+ (reg is null ? "deep space" : reg.name) + ", ship-artifact="
			+ int(sc.ship.position.distanceTo(sc.artifact.position)));
		gameSpeed = 1.0;
		return true;
	}
	return false;
}

//Rich AI empires build their own tractor ships once there is free cargo
//near their space, and put them on Auto-collect.
bool test_ai_builds_tractor(double elapsed) {
	if(elapsed == 0) {
		//Tractor ships wait until the empire can afford them
		for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
			if(isAIEmpire(getEmpire(i)))
				getEmpire(i).modTotalBudget(+3000, MoT_Misc);
		}
	}
	if(elapsed == 0 || gameSpeed < 10.0)
		gameSpeed = 20.0;
	for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
		Empire@ emp = getEmpire(i);
		if(!isAIEmpire(emp))
			continue;
		auto@ data = emp.getFlagships();
		Object@ obj;
		while(receive(data, obj)) {
			Ship@ ship = cast<Ship>(obj);
			if(ship is null || ship is scen.ship || !isSalvageDesign(ship.blueprint.design))
				continue;
			if(!hasTowOrder(ship))
				continue;
			testLog("game time " + int(gameTime) + ": " + emp.name + " built " + ship.name + " and runs Auto-collect");
			gameSpeed = 1.0;
			return true;
		}
	}
	if(elapsed > 1800.0) {
		testFail("no AI empire built a tractor ship with Auto-collect by game time " + int(gameTime));
		gameSpeed = 1.0;
		return true;
	}
	return false;
}
