// Expedition system (generated in the middle of the game): its remnant camps are
// destroyed, then every pickup and artifact in the system must stay where it is.
import hooks;
import bonus_effects;
import systems;
from empire import Creeps;

class Watched {
	Object@ obj;
	string name;
	vec3d pos;
	bool reported = false;
};

Region@ expRegion;
array<Watched@> expWatched;
double expStart = -1;
uint expBefore = 0;
double expAskedAt = -1;
double expKilledAt = -1;
double expNextLog = 0;
int expShot = 0;
double expShotAt = 0;

array<Object@>@ expObjects() {
	return findInBox(expRegion.position - vec3d(expRegion.OuterRadius), expRegion.position + vec3d(expRegion.OuterRadius), 0);
}

string nearbyShips(const vec3d& pos) {
	string s;
	array<Object@>@ objs = findInBox(pos - vec3d(300.0), pos + vec3d(300.0), 0);
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		Object@ o = objs[i];
		if(o.isShip && o.valid)
			s += " "+o.name+"("+(o.owner is null ? "none" : o.owner.name)+")";
	}
	return s;
}

bool test_expedition_objects_stay(double elapsed) {
	if(expRegion is null) {
		if(gameTime < 6.0)
			return false;
		if(expAskedAt < 0) {
			expBefore = systemCount;
			BonusEffect@ hook = cast<BonusEffect>(parseHook("GenerateSystem(ExpeditionSystem, True, True)", "bonus_effects::"));
			testCheck(hook !is null, "GenerateSystem hook parsed");
			if(hook is null)
				return true;
			hook.activate(playerEmpire.planetList[0], playerEmpire);
			expAskedAt = elapsed;
			return false;
		}
		if(systemCount == expBefore) {
			if(elapsed - expAskedAt > 30.0) {
				testFail("no system was generated");
				return true;
			}
			return false;
		}
		@expRegion = getSystem(systemCount - 1).object;
		testLog("generated "+expRegion.name);
		expStart = elapsed;
		return false;
	}
	double t = elapsed - expStart;
	if(t < 3.0)
		return false;

	if(expKilledAt < 0) {
		array<Object@>@ objs = expObjects();
		uint ships = 0;
		for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
			Object@ o = objs[i];
			if(!o.valid || o.region !is expRegion)
				continue;
			if(o.isPickup || o.isArtifact) {
				Watched w;
				@w.obj = o;
				w.name = o.name;
				w.pos = o.position;
				expWatched.insertLast(w);
				testLog("watch "+o.name+" at "+o.position
						+(o.isPickup ? ", protected="+cast<Pickup>(o).isPickupProtected : ""));
			}
		}
		for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
			Object@ o = objs[i];
			if(o.valid && o.isShip && o.owner is Creeps && o.region is expRegion) {
				o.destroy();
				++ships;
			}
		}
		testLog("destroyed "+ships+" remnant ships, watching "+expWatched.length+" objects");
		testCheck(expWatched.length > 0, "the system has pickups or artifacts");
		expKilledAt = t;
		gameSpeed = 10.0;
		return false;
	}

	if(t >= expNextLog) {
		expNextLog = t + 100.0;
		for(uint i = 0, cnt = expWatched.length; i < cnt; ++i) {
			Watched@ w = expWatched[i];
			testLog("t="+int(t - expKilledAt)+" "+w.name+" valid="+w.obj.valid+" moved="+w.obj.position.distanceTo(w.pos)
				+" fromCenter="+w.obj.position.distanceTo(expRegion.position)+" vel="+w.obj.velocity.length
				+" region="+(w.obj.region is null ? "none" : w.obj.region.name));
		}
	}
	for(uint i = 0, cnt = expWatched.length; i < cnt; ++i) {
		Watched@ w = expWatched[i];
		if(w.reported)
			continue;
		if(!w.obj.valid) {
			testFail(w.name+" disappeared "+(t - expKilledAt)+" s after the camps died; ships near:"+nearbyShips(w.pos));
			w.reported = true;
		}
		//Artifacts orbit the star, so for them only the distance to the center must stay
		else if(w.obj.isArtifact
				? abs(w.obj.position.distanceTo(expRegion.position) - w.pos.distanceTo(expRegion.position)) > 5.0
				: w.obj.position.distanceTo(w.pos) > 1.0) {
			testFail(w.name+" moved by "+w.obj.position.distanceTo(w.pos)+"; ships near:"+nearbyShips(w.pos));
			w.reported = true;
		}
	}
	if(t - expKilledAt < 300.0)
		return false;

	if(expShot == 0) {
		gameSpeed = 1.0;
		testFocusCamera(expRegion, expRegion.radius * 2.2);
		expShot = 1;
		expShotAt = t;
		return false;
	}
	if(t - expShotAt < 3.0)
		return false;
	testScreenshot("pickup_expedition_after");
	return true;
}
