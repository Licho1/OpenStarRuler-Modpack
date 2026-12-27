// Staged fights between one AI empire and a human stand-in (an empire without AI). Every test is one scenario
// and needs its own game. Prints [SC] lines: strength (sum of sqrt of the fleet strength) of both sides over time and a result.
import object_creation;
import ship_groups;
import systems;
from empire import ai_full_speed, Creeps;
import void sample() from "tests.combat";
import void sendPeaceOffer(Empire& from, Empire@ to) from "influence_global";

const double SPEED = 10.0;

class Stage {
	Empire@ ai;
	Empire@ human;
	Region@ home;
	Region@ target;
	Planet@ planet;
	array<Region@> bases;
	array<Ship@> aiFleets, humanFleets;
	array<Ship@> tired; // AI fleets that are kept at half supply, so they are not ready for an attack
	array<Ship@> guests; // human fleets that come and leave during the fight
	Ship@ intruder;
	double aiStart = 0, humanStart = 0;
	double begin = -1, contact = -1, lastFight = -1, nextLog = 0, trigger = -1;
	int phase = 0;
	// What starts when all fleets are complete
	bool starting = false, startWar = false, startProvoke = false;
	double intruderUntil = -1;
	bool losePlanet = false; // the human still has to take a planet of the AI
	bool blind = false; // the AI loses sight of the target 60 seconds after the start
	bool insideAtLoad = false;
	uint loadTicks = 0;
	array<double> entered; // first time of every AI fleet in the target system
};
Stage s;

string t() { return "[SC] t="+int(gameTime); }

// Support ships of the AI that disappear without a fight. Prints one SUPPORT line for each.
class TrackedSupport {
	Ship@ ship;
	Ship@ lead;
	Region@ region;
	double hp = 1, dist = 0, ftl = -1000, combat = -1000, joined = 0, moved = 0;
	bool moving = false, jumping = false;
};
array<TrackedSupport@> supports;

void trackSupports() {
	for(uint i = 0, cnt = s.aiFleets.length; i < cnt; ++i) {
		Ship@ lead = s.aiFleets[i];
		if(lead is null || !lead.valid)
			continue;
		for(uint n = 0, ncnt = lead.supportCount; n < ncnt; ++n) {
			Ship@ sup = cast<Ship>(lead.supportShip[n]);
			bool known = sup is null;
			for(uint k = 0, kcnt = supports.length; k < kcnt && !known; ++k)
				known = supports[k].ship is sup;
			if(known)
				continue;
			TrackedSupport add;
			@add.ship = sup;
			@add.lead = lead;
			add.joined = gameTime;
			supports.insertLast(add);
		}
	}
	for(int i = int(supports.length) - 1; i >= 0; --i) {
		auto@ track = supports[i];
		Ship@ sup = track.ship, lead = track.lead;
		if(lead.inCombat || sup.inCombat)
			track.combat = gameTime;
		if(lead.inFTL || lead.isFTLing || sup.inFTL)
			track.ftl = gameTime;
		if(sup.valid && sup.Leader is lead) {
			track.hp = sup.blueprint.currentHP / sup.blueprint.design.totalHP;
			track.dist = sup.position.distanceTo(lead.position);
			@track.region = sup.region;
			track.moving = sup.isMoving;
			track.jumping = sup.inFTL;
			if(sup.velocity.length > 1.0)
				track.moved = gameTime;
			continue;
		}
		if(gameTime > track.combat + 20.0 && lead.valid)
			testLog(t()+" SUPPORT "+(!sup.valid ? "destroyed" : (sup.Leader is null ? "abandoned" : "transferred"))+" lead="+lead.id
				+" hp="+int(track.hp * 100.0)+" dist="+int(track.dist)+" now="+int(sup.position.distanceTo(lead.position))
				+" sinceFTL="+int(gameTime - track.ftl)+" region="+(lead.region is null ? "space" : lead.region.name)+"/"+(track.region is null ? "space" : track.region.name)
				+" inFleet="+int(gameTime - track.joined)+" still="+int(gameTime - track.moved)+" moving="+track.moving+" jumping="+track.jumping
				+" speed="+int(lead.velocity.length)+"/"+int(sup.velocity.length)+" orders="+lead.orderCount);
		supports.removeAt(i);
	}
}

double strength(array<Ship@>& fleets) {
	double str = 0;
	for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
		if(fleets[i] !is null && fleets[i].valid)
			str += sqrt(max(fleets[i].getFleetStrength(), 0.0));
	}
	return str;
}

double guardStrength() {
	double str = 0;
	if(s.planet !is null && s.planet.owner is s.human)
		str += sqrt(max(s.planet.getFleetStrength(), 0.0));
	return str;
}

uint alive(array<Ship@>& fleets) {
	uint num = 0;
	for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
		if(fleets[i] !is null && fleets[i].valid)
			num += 1;
	}
	return num;
}

uint present(array<Ship@>& fleets, Region@ reg) {
	uint num = 0;
	for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
		if(fleets[i].valid && fleets[i].region is reg)
			num += 1;
	}
	return num;
}

//How many of the fleets are in systems where their own empire has no planet
uint abroad(array<Ship@>& fleets) {
	uint num = 0;
	for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
		if(!fleets[i].valid)
			continue;
		Region@ reg = fleets[i].region;
		if(reg !is null && reg.PlanetsMask & fleets[i].owner.mask == 0)
			num += 1;
	}
	return num;
}

Ship@ spawn(Empire@ emp, Region@ reg, double angle, double dist = 0.5) {
	vec3d pos = reg.position + quaterniond_fromAxisAngle(vec3d_up(), angle) * vec3d_front(reg.radius * dist);
	Ship@ ship = createShip(pos, emp.getDesign("Dreadnaught"), emp, free=true);
	// Full support capacity, so the AI does not wait for more support ships. No refill, so all fleets stay equal.
	ship.autoFillSupports = false;
	const Design@ sup = emp.getDesign("Heavy Gunship");
	for(uint i = 0, cnt = uint(ship.blueprint.design.total(SV_SupportCapacity) / sup.size); i < cnt; ++i)
		createShip(pos, sup, emp, ship, free=true);
	return ship;
}

// Removes everything that would disturb the scenario: remnants, pickups and the first fleets
void clean() {
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		Region@ reg = getSystem(i).object;
		array<Object@>@ objs = findInBox(reg.position - vec3d(reg.radius), reg.position + vec3d(reg.radius), ~0);
		for(uint n = 0, ncnt = objs.length; n < ncnt; ++n) {
			Object@ obj = objs[n];
			if(!obj.valid)
				continue;
			if(obj.isPickup || (obj.isShip && obj.owner is Creeps))
				obj.destroy();
			else if(obj.isShip && obj.hasLeaderAI && obj.owner.major && obj.getFleetMaxStrength() >= 1000.0)
				obj.destroy();
		}
	}
}

Planet@ settle(Region@ reg, Empire@ emp) {
	for(uint i = 0, cnt = reg.planetCount; i < cnt; ++i) {
		Planet@ pl = reg.planets[i];
		if(pl is null || (pl.owner !is null && pl.owner.major))
			continue;
		pl.takeoverPlanet(emp, 0.0);
		pl.addPopulation(3.0);
		return pl;
	}
	return null;
}

// The target is next to the AI home. The bases are other systems near the home, nearest first.
bool prepare() {
	@s.human = playerEmpire;
	for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
		Empire@ emp = getEmpire(i);
		if(emp.major && emp !is playerEmpire)
			@s.ai = emp;
	}
	if(s.ai is null || s.ai.Homeworld is null)
		return false;
	@s.home = s.ai.Homeworld.region;
	clean();
	array<uint> queue = {getSystem(s.home).index};
	array<uint> seen = queue;
	while(queue.length > 0 && (s.target is null || s.bases.length < 3)) {
		const SystemDesc@ desc = getSystem(queue[0]);
		queue.removeAt(0);
		for(uint i = 0, cnt = desc.adjacent.length; i < cnt; ++i) {
			uint next = desc.adjacent[i];
			if(seen.find(next) >= 0)
				continue;
			seen.insertLast(next);
			queue.insertLast(next);
			Region@ reg = getSystem(next).object;
			if(reg.planetCount == 0 || reg.PlanetsMask != 0)
				continue;
			if(s.target is null)
				@s.target = reg;
			else if(s.bases.length < 3)
				s.bases.insertLast(reg);
		}
	}
	if(s.target is null || s.bases.length < 3)
		return false;
	for(uint i = 0, cnt = systemCount; i < cnt; ++i)
		getSystem(i).object.ExploredMask |= s.ai.mask;
	for(uint i = 0; i < 3; ++i)
		settle(s.bases[i], s.ai);
	return true;
}

void war() { s.startWar = true; }
void provoke() { s.startProvoke = true; }

void doWar() {
	s.ai.ContactMask |= s.human.mask;
	s.human.ContactMask |= s.ai.mask;
	s.ai.setHostile(s.human, true);
	s.human.setHostile(s.ai, true);
}

// The AI attacks only in a war that it calls aggressive, and that needs hate. A human ship that shows up in
// the AI home system for a few seconds gives it a reason.
void doProvoke() {
	vec3d pos = s.home.position + vec3d_front(s.home.radius * -0.95);
	@s.intruder = createShip(pos, s.human.getDesign("Dreadnaught"), s.human, free=true);
	s.intruder.setAutoMode(AM_HoldFire);
}

// The war starts when the strength of all fleets is known. On a busy computer that takes some time.
void go() {
	s.starting = true;
	s.begin = gameTime;
}

bool started() {
	if(!s.starting)
		return true;
	for(uint n = 0; n < 2; ++n) {
		array<Ship@>@ fleets = n == 0 ? s.aiFleets : s.humanFleets;
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
			if(fleets[i].valid && fleets[i].getFleetStrength() < 1000000.0 && gameTime < s.begin + 60.0)
				return false;
		}
	}
	s.starting = false;
	if(s.startWar)
		doWar();
	if(s.startProvoke)
		doProvoke();
	s.begin = gameTime;
	s.lastFight = gameTime;
	string where = "";
	for(uint i = 0; i < s.bases.length; ++i)
		where += " base"+i+"="+int(s.bases[i].position.distanceTo(s.target.position));
	testLog(t()+" START home="+int(s.home.position.distanceTo(s.target.position))+where);
	return true;
}

void drain() {
	for(uint i = 0, cnt = s.tired.length; i < cnt; ++i) {
		if(s.tired[i].valid && s.tired[i].Supply > s.tired[i].MaxSupply * 0.24)
			s.tired[i].consumeSupplyPct(0.1);
	}
}

// Loyalty that the AI still has to break, and the supplies of its fleets that are there
string siege() {
	if(s.planet is null || !s.planet.valid || s.planet.owner is s.ai)
		return "";
	string text = " loyalty="+int(s.planet.getLoyaltyFacing(s.ai))+"/"+int(s.planet.baseLoyalty)
		+" protected="+(s.planet.isProtected(s.ai) ? 1 : 0)+" supplies=";
	for(uint i = 0; i < s.aiFleets.length; ++i) {
		Ship@ ship = s.aiFleets[i];
		if(ship.valid && ship.region is s.target)
			text += int(ship.Supply)+"/"+int(ship.MaxSupply)+(ship.inOrbit ? "o " : " ");
	}
	return text;
}

// Defence stations of the AI in the system: strength, and the distance to the nearest human fleet
string aiStations() {
	string text = "";
	array<Object@>@ objs = findInBox(s.target.position - vec3d(s.target.radius), s.target.position + vec3d(s.target.radius), s.ai.mask);
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		Ship@ ship = cast<Ship>(objs[i]);
		if(ship is null || !ship.valid || !ship.isStation || ship.owner !is s.ai)
			continue;
		double near = INFINITY;
		for(uint n = 0; n < s.humanFleets.length; ++n) {
			if(s.humanFleets[n].valid)
				near = min(near, s.humanFleets[n].position.distanceTo(ship.position));
		}
		text += " station="+int(sqrt(max(ship.getFleetStrength(), 0.0)))+"/"+int(sqrt(max(ship.getFleetMaxStrength(), 0.0)))+" enemy at "+int(near)
			+" range "+int(ship.getFormationRadius())+(s.planet is null ? "" : " planet at "+int(s.planet.position.distanceTo(ship.position)));
	}
	return text;
}

// Common frame of all scenarios. Returns true when the fight is over.
bool watch(double maxTime, double quiet = 60.0) {
	if(!started())
		return false;
	// New support ships join their fleet late
	if(gameTime < s.begin + 15.0 || s.aiStart == 0) {
		s.aiStart = max(s.aiStart, strength(s.aiFleets));
		s.humanStart = max(s.humanStart, strength(s.humanFleets) + guardStrength());
	}
	if(s.intruder !is null && s.intruderUntil < 0 && (!s.intruder.valid || s.intruder.getFleetStrength() > 0))
		s.intruderUntil = gameTime + 8.0;
	if(s.intruder !is null && s.intruderUntil > 0 && gameTime > s.intruderUntil) {
		if(s.intruder.valid)
			s.intruder.destroy();
		@s.intruder = null;
	}
	if(s.blind && gameTime > s.begin + 60.0) {
		s.blind = false;
		s.target.revokeVision(s.ai);
		testLog(t()+" BLIND");
	}
	while(s.entered.length < s.aiFleets.length)
		s.entered.insertLast(0.0);
	for(uint i = 0; i < s.aiFleets.length; ++i) {
		if(s.entered[i] == 0 && s.aiFleets[i].valid && s.aiFleets[i].region is s.target)
			s.entered[i] = gameTime;
	}
	drain();
	sample();
	trackSupports();
	bool fight = false;
	for(uint i = 0; i < s.aiFleets.length; ++i) {
		if(s.aiFleets[i].valid && s.aiFleets[i].inCombat)
			fight = true;
	}
	if(fight) {
		s.lastFight = gameTime;
		if(s.contact < 0) {
			s.contact = gameTime;
			testLog(t()+" CONTACT after="+int(gameTime - s.begin));
		}
	}
	if(gameTime >= s.nextLog) {
		s.nextLog = gameTime + 10.0;
		testLog(t()+" STATE ai="+int(strength(s.aiFleets))+" aiN="+alive(s.aiFleets)+" aiThere="+present(s.aiFleets, s.target)
			+" human="+int(strength(s.humanFleets))+" humanN="+alive(s.humanFleets)+" guards="+int(guardStrength())+siege()+aiStations());
	}
	bool over = gameTime > s.begin + maxTime || (s.contact >= 0 && gameTime > s.lastFight + quiet) || alive(s.aiFleets) == 0;
	return over;
}

bool finish(const string& name) {
	double ai = strength(s.aiFleets), human = strength(s.humanFleets) + guardStrength();
	double first = INFINITY, last = 0;
	uint num = 0;
	for(uint i = 0; i < s.entered.length; ++i) {
		if(s.entered[i] == 0)
			continue;
		num += 1;
		first = min(first, s.entered[i]);
		last = max(last, s.entered[i]);
	}
	string owner = s.planet is null ? "-" : (s.planet.owner is s.ai ? "ai" : (s.planet.owner is s.human ? "human" : "none"));
	testLog(t()+" RESULT scenario="+name+" aiStart="+int(s.aiStart)+" aiLeft="+int(ai)+" aiAlive="+alive(s.aiFleets)+"/"+s.aiFleets.length
		+" humanStart="+int(s.humanStart)+" humanLeft="+int(human)+" humanAlive="+alive(s.humanFleets)+"/"+s.humanFleets.length
		+" contact="+(s.contact < 0 ? -1 : int(s.contact - s.begin))+" planet="+owner+" length="+int(gameTime - s.begin)+" entered="+num+" spread="+(num > 0 ? int(last - first) : -1));
	gameSpeed = 1.0;
	return true;
}

// Phase 0: build the map. Phase 1: wait until the new owners are known. Returns true when the fleets can be created.
bool ready(double elapsed) {
	if(s.phase == 0) {
		if(gameTime < 3.0)
			return false;
		ai_full_speed.value = 1.0;
		gameSpeed = SPEED;
		if(!prepare()) {
			testFail("no suitable systems on this map");
			s.phase = -1;
			return false;
		}
		s.phase = 1;
		// In the first 3 minutes the AI also uses combat fleets as scouts
		s.trigger = 190.0;
		return false;
	}
	if(s.phase == 1 && gameTime >= s.trigger) {
		s.phase = 2;
		// A first fleet whose strength was not known at the start
		clean();
		return true;
	}
	return false;
}

// The human declared war and holds a system next to the AI home with one fleet. The AI has three fleets there.
bool test_counterattack(double elapsed) { return counterattack(elapsed, 0, "counterattack"); }
// The same, but one fleet does not carry enough supplies to take the planet
bool test_loyal(double elapsed) { return counterattack(elapsed, 5, "loyal"); }
bool counterattack(double elapsed, int loyalty, const string& name) {
	if(s.phase < 2) {
		if(ready(elapsed)) {
			@s.planet = settle(s.target, s.human);
			if(loyalty > 0)
				s.human.GlobalLoyalty += loyalty;
			s.target.grantVision(s.ai);
			for(uint i = 0; i < 3; ++i)
				s.aiFleets.insertLast(spawn(s.ai, s.home, i * 0.5));
			s.humanFleets.insertLast(spawn(s.human, s.target, 0.0));
			war();
			go();
		}
		return s.phase < 0;
	}
	return watch(loyalty > 0 ? 900.0 : 600.0, loyalty > 0 ? 300.0 : 150.0) && finish(name);
}

// Four equal AI fleets, the target is held by two such fleets. apart: the fleets start in four systems,
// otherwise all start at home next to the target.
bool fourAgainstTwo(double elapsed, bool apart, const string& name) {
	if(s.phase < 2) {
		if(ready(elapsed)) {
			@s.planet = settle(s.target, s.human);
			s.target.grantVision(s.ai);
			s.aiFleets.insertLast(spawn(s.ai, s.home, 0.0));
			for(uint i = 0; i < 3; ++i)
				s.aiFleets.insertLast(apart ? spawn(s.ai, s.bases[i], 0.0) : spawn(s.ai, s.home, (i + 1) * 0.3));
			for(uint i = 0; i < 2; ++i)
				s.humanFleets.insertLast(spawn(s.human, s.target, i * 0.5));
			war();
			provoke();
			go();
		}
		return s.phase < 0;
	}
	return watch(600.0, 150.0) && finish(name);
}

// The first AI fleet that attacks is at the target: it waits outside or is already in the system
bool attackBegins() {
	for(uint i = 0, cnt = s.aiFleets.length; i < cnt; ++i) {
		Ship@ ship = s.aiFleets[i];
		if(!ship.valid)
			continue;
		if(ship.region is s.target)
			return true;
		if(ship.velocity.length < 1.0 && ship.position.distanceTo(s.target.position) < s.target.radius + 2000.0
				&& ship.region !is s.home && gameTime > s.begin + 30.0)
			return true;
	}
	return false;
}

// Like piecemeal, but six more human fleets arrive when the first AI fleet is at the target. They leave after 200 seconds.
bool test_calloff(double elapsed) { return calloff(elapsed, "calloff"); }
bool calloff(double elapsed, const string& name) {
	if(s.phase < 2)
		return fourAgainstTwo(elapsed, true, name);
	if(s.phase == 2 && attackBegins()) {
		s.phase = 3;
		s.trigger = gameTime + 200.0;
		for(uint i = 0; i < 6; ++i)
			s.guests.insertLast(spawn(s.human, s.target, pi + i * 0.3));
		testLog(t()+" REINFORCED");
	}
	if(s.phase == 3 && gameTime > s.trigger) {
		s.phase = 4;
		for(uint i = 0; i < s.guests.length; ++i) {
			if(s.guests[i].valid)
				s.guests[i].destroy();
		}
		testLog(t()+" GUESTS LEFT ai="+int(strength(s.aiFleets))+" aiN="+alive(s.aiFleets));
	}
	return watch(900.0, 250.0) && finish(name);
}

// Like piecemeal, but the game is saved when the first AI fleet is at the target. run.ps1 then loads it and runs "loaded".
bool test_save(double elapsed) {
	if(s.phase < 2)
		return fourAgainstTwo(elapsed, true, "save");
	watch(600.0, 150.0);
	if(s.phase == 2 && attackBegins()) {
		s.phase = 3;
		s.trigger = gameTime + 20.0;
		testLog(t()+" SAVE inside="+present(s.aiFleets, s.target));
		testFocusCamera(s.target);
	}
	if(s.phase == 3)
		return gameTime > s.trigger;
	if(gameTime > s.begin + 600.0) {
		testFail("the AI did not attack");
		return true;
	}
	return false;
}

// Like defend_weak, but the game is saved while the AI gathers its fleets to relieve the planet
bool test_save_defend(double elapsed) {
	if(s.phase < 2) {
		if(ready(elapsed))
			siege(2);
		return s.phase < 0;
	}
	orderSiege();
	watch(600.0, 150.0);
	if(s.phase == 2 && gameTime > s.begin + 110.0) {
		s.phase = 3;
		s.trigger = gameTime + 20.0;
		testLog(t()+" SAVE inside="+present(s.aiFleets, s.target));
		testFocusCamera(s.target);
	}
	return s.phase == 3 && gameTime > s.trigger;
}

// Continues the save of test_save or test_save_defend. The fleets are found again in the loaded game.
bool test_loaded(double elapsed) {
	if(s.phase == 0) {
		ai_full_speed.value = 1.0;
		@s.human = playerEmpire;
		s.aiFleets.length = 0;
		s.humanFleets.length = 0;
		for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
			Empire@ emp = getEmpire(i);
			if(emp.major && emp !is playerEmpire)
				@s.ai = emp;
		}
		for(uint n = 0; n < 2; ++n) {
			Empire@ emp = n == 0 ? s.ai : s.human;
			for(uint i = 0, cnt = emp.fleetCount; i < cnt; ++i) {
				Ship@ ship = cast<Ship>(emp.fleets[i]);
				if(ship is null || ship.isStation || ship.getFleetMaxStrength() < 100000.0)
					continue;
				if(n == 0)
					s.aiFleets.insertLast(ship);
				else {
					s.humanFleets.insertLast(ship);
					@s.target = ship.region;
				}
			}
		}
		// The strength of the fleets is known after some ticks. That took up to 5 seconds, 2000 ticks are about 30.
		s.loadTicks += 1;
		if((s.aiFleets.length < 4 || s.humanFleets.length < 2) && s.loadTicks < 2000)
			return false;
		s.phase = 1;
		gameSpeed = SPEED;
		if(s.target is null) {
			testFail("no human fleet in the save");
			return true;
		}
		for(uint i = 0, cnt = s.target.planetCount; i < cnt; ++i) {
			if(s.target.planets[i].owner is s.human)
				@s.planet = s.target.planets[i];
		}
		testCheck(s.aiFleets.length == 4, "AI fleets in the save: "+s.aiFleets.length);
		testCheck(s.humanFleets.length == 2, "human fleets in the save: "+s.humanFleets.length);
		s.begin = gameTime;
		s.lastFight = gameTime;
		s.insideAtLoad = present(s.aiFleets, s.target) != 0;
		testLog(t()+" LOADED inside="+present(s.aiFleets, s.target));
	}
	if(!watch(600.0, 150.0))
		return false;
	finish("loaded");
	// A save during the gathering: all fleets must still enter together
	if(!s.insideAtLoad) {
		// The AI can keep a fleet at home, so count only those that came
		double first = INFINITY, last = 0;
		uint came = 0;
		for(uint i = 0; i < s.entered.length; ++i) {
			if(s.entered[i] <= 0)
				continue;
			came += 1;
			first = min(first, s.entered[i]);
			last = max(last, s.entered[i]);
		}
		testCheck(came >= 2 && last - first < 30.0, came+" fleets entered together: "+first+" to "+last);
	}
	return true;
}

// The same fights, but the AI loses sight of the target before the attack
bool test_blind_piecemeal(double elapsed) {
	s.blind = s.blind || s.phase == 0;
	return fourAgainstTwo(elapsed, true, "blind_piecemeal");
}
bool test_blind_calloff(double elapsed) {
	s.blind = s.blind || s.phase == 0;
	return calloff(elapsed, "blind_calloff");
}

bool test_piecemeal(double elapsed) { return fourAgainstTwo(elapsed, true, "piecemeal"); }
bool test_together(double elapsed) { return fourAgainstTwo(elapsed, false, "together"); }

// Two AI fleets at home, the target is held by five such fleets. Six more AI fleets in the bases are out of supply:
// the empire as a whole is stronger than the enemy, the fleets that are ready are not.
bool test_fortress(double elapsed) { return fortress(elapsed, false, "fortress"); }
// The same, but the human fleets leave the target after 60 seconds and come back 60 seconds later
bool test_away(double elapsed) { return fortress(elapsed, true, "away"); }
bool fortress(double elapsed, bool away, const string& name) {
	if(s.phase < 2) {
		if(ready(elapsed)) {
			@s.planet = settle(s.target, s.human);
			s.target.grantVision(s.ai);
			for(uint i = 0; i < 6; ++i)
				s.tired.insertLast(spawn(s.ai, s.bases[i % 3], i * 0.5));
			s.trigger = gameTime + 10.0;
		}
		return s.phase < 0;
	}
	if(s.phase == 2) {
		drain();
		if(gameTime < s.trigger)
			return false;
		s.phase = 3;
		for(uint i = 0; i < 2; ++i)
			s.aiFleets.insertLast(spawn(s.ai, s.home, i * 0.5));
		for(uint i = 0; i < 5; ++i)
			s.humanFleets.insertLast(spawn(s.human, s.target, i * 0.3));
		war();
		provoke();
		go();
	}
	if(away && started()) {
		if(s.phase == 3 && gameTime > s.begin + 60.0) {
			s.phase = 4;
			vec3d dir = (s.target.position - s.home.position).normalized();
			for(uint i = 0; i < s.humanFleets.length; ++i)
				s.humanFleets[i].addMoveOrder(s.target.position + dir * (s.target.radius + 1500.0 + i * 200.0));
			testLog(t()+" AWAY");
		}
		else if(s.phase == 4 && gameTime > s.begin + 120.0) {
			s.phase = 5;
			for(uint i = 0; i < s.humanFleets.length; ++i) {
				vec3d pos = s.target.position + quaterniond_fromAxisAngle(vec3d_up(), i * 0.3) * vec3d_front(s.target.radius * 0.5);
				s.humanFleets[i].addMoveOrder(pos);
			}
			testLog(t()+" BACK there="+present(s.humanFleets, s.target));
		}
	}
	return watch(400.0) && finish(name);
}

// near, far1 and far2: number of AI fleets at home and in two other systems
void siege(uint fleets, uint near = 2, uint far1 = 1, uint far2 = 1) {
	@s.target = s.bases[0];
	for(uint i = 0, cnt = s.target.planetCount; i < cnt; ++i) {
		if(s.target.planets[i].owner is s.ai)
			@s.planet = s.target.planets[i];
	}
	for(uint i = 0; i < near; ++i)
		s.aiFleets.insertLast(spawn(s.ai, s.home, i * 0.5));
	for(uint i = 0; i < far1; ++i)
		s.aiFleets.insertLast(spawn(s.ai, s.bases[1], i * 0.5));
	for(uint i = 0; i < far2; ++i)
		s.aiFleets.insertLast(spawn(s.ai, s.bases[2], i * 0.5));
	for(uint i = 0; i < fleets; ++i) {
		Ship@ ship = spawn(s.human, s.target, i * 0.4, 0.6);
		s.humanFleets.insertLast(ship);
	}
	war();
	go();
}

void orderSiege() {
	if(s.starting)
		return;
	if(s.trigger > 0 && gameTime > s.begin + 3.0) {
		s.trigger = -1;
		for(uint i = 0; i < s.humanFleets.length; ++i)
			s.humanFleets[i].addCaptureOrder(s.planet);
	}
}

// The human attacks an AI planet without a fleet nearby, with half of the AI strength.
bool test_defend_weak(double elapsed) {
	if(s.phase < 2) {
		if(ready(elapsed))
			siege(2);
		return s.phase < 0;
	}
	orderSiege();
	return watch(500.0) && finish("defend_weak");
}

// The same attack with two times the AI strength.
bool test_defend_strong(double elapsed) {
	if(s.phase < 2) {
		if(ready(elapsed))
			siege(8);
		return s.phase < 0;
	}
	orderSiege();
	return watch(500.0) && finish("defend_strong");
}

// Three human fleets attack. The two AI fleets nearby lose alone, together with the three fleets from far away they win.
bool test_defend_second(double elapsed) {
	if(s.phase < 2) {
		if(ready(elapsed))
			siege(3, 2, 0, 3);
		return s.phase < 0;
	}
	orderSiege();
	return watch(500.0) && finish("defend_second");
}

void setResource(Planet@ pl, const string& ident) {
	int id = getResourceID(ident);
	testCheck(id >= 0, "resource "+ident);
	pl.terraformTo(id);
}

// The besieged planet: a level 0 food planet, or a planet of level 3 that has everything it needs
void makeFood(Planet@ pl) { setResource(pl, "Grain"); }
void makeValuable(Planet@ pl) {
	setResource(pl, "Supercarbons");
	array<string> needs = {"Grain", "Grain", "Grain", "Water", "Electronics", "Textiles"};
	for(uint i = 0; i < needs.length; ++i) {
		int id = pl.addResource(getResourceID(needs[i]));
		// The AI must not send them to other planets
		pl.setResourceLocked(id, true);
	}
	pl.addPopulation(12.0);
}

// Equal strength on both sides, so the AI has to pay for the planet with its fleets.
//supply: defense income in labor per minute, and a full reserve of one barracks. fleets, near, far: like in siege()
bool defendPlanet(double elapsed, bool valuable, const string& name, double supply = 0, uint fleets = 4, uint near = 2, uint far = 1) {
	if(s.phase < 2) {
		bool start = ready(elapsed);
		// The planet needs time to reach its level
		if(s.phase == 1 && s.planet is null) {
			for(uint i = 0, cnt = s.bases[0].planetCount; i < cnt; ++i) {
				if(s.bases[0].planets[i].owner is s.ai)
					@s.planet = s.bases[0].planets[i];
			}
			if(s.planet !is null) {
				if(valuable)
					makeValuable(s.planet);
				else
					makeFood(s.planet);
			}
		}
		if(start) {
			siege(fleets, near, far, far);
			if(supply > 0) {
				s.ai.modDefenseStorage(15.0);
				s.ai.generateDefense(s.ai.globalDefenseStorage);
				s.ai.modDefenseRate(supply / 60.0);
			}
			testLog(t()+" PLANET level="+s.planet.level+" income="+s.planet.income+" pop="+int(s.planet.population));
		}
		return s.phase < 0;
	}
	orderSiege();
	return watch(500.0) && finish(name);
}
bool test_defend_food(double elapsed) { return defendPlanet(elapsed, false, "defend_food"); }
bool test_defend_chain(double elapsed) { return defendPlanet(elapsed, true, "defend_chain"); }
// Two fleets besiege a valuable planet. No AI fleet is near, but the empire makes free support ships.
bool test_supply_late(double elapsed) { return defendPlanet(elapsed, true, "supply_late", 25.0, 2, 0, 1); }
// The same with twice the attackers, and not enough support ships.
bool test_supply_strong(double elapsed) { return defendPlanet(elapsed, true, "supply_strong", 25.0, 4, 0, 1); }

// Three AI fleets attack one fleet. 10 seconds after the first contact eight human fleets arrive.
bool test_retreat(double elapsed) {
	if(s.phase < 2) {
		if(ready(elapsed)) {
			@s.planet = settle(s.target, s.human);
			s.target.grantVision(s.ai);
			for(uint i = 0; i < 3; ++i)
				s.aiFleets.insertLast(spawn(s.ai, s.home, i * 0.5));
			s.humanFleets.insertLast(spawn(s.human, s.target, 0.0));
			war();
			provoke();
			go();
		}
		return s.phase < 0;
	}
	if(s.contact >= 0 && s.trigger > 0 && gameTime > s.contact + 10.0) {
		s.trigger = -1;
		for(uint i = 0; i < 8; ++i)
			s.humanFleets.insertLast(spawn(s.human, s.target, pi + i * 0.3, 0.8));
		testLog(t()+" REINFORCED");
	}
	if(s.trigger < 0 && gameTime < s.contact + 25.0)
		s.humanStart = max(s.humanStart, strength(s.humanFleets));
	return watch(600.0) && finish("retreat");
}

// The human offers peace 30 seconds after the start of the war. lost: the human has just taken a planet of the AI.
// The result is one [PEACE] line. Meant for -Behavior Default, because an aggressive war has other peace rules.
bool peace(double elapsed, bool lost, uint aiFleets, uint humanFleets, const string& name) {
	if(s.phase < 2) {
		if(ready(elapsed)) {
			@s.planet = settle(s.target, s.human);
			s.target.grantVision(s.ai);
			for(uint i = 0; i < aiFleets; ++i)
				s.aiFleets.insertLast(spawn(s.ai, s.home, i * 0.5));
			for(uint i = 0; i < humanFleets; ++i)
				s.humanFleets.insertLast(spawn(s.human, s.target, i * 0.3));
			war();
			go();
			s.losePlanet = lost;
		}
		return s.phase < 0;
	}
	if(!started())
		return false;
	// The AI counts losses only in a war that it has noticed, so the planet falls some seconds after the start
	if(s.losePlanet && gameTime > s.begin + 10.0) {
		s.losePlanet = false;
		for(uint i = 0, cnt = s.bases[2].planetCount; i < cnt; ++i) {
			if(s.bases[2].planets[i].owner is s.ai)
				s.bases[2].planets[i].takeoverPlanet(s.human, 0.0);
		}
	}
	if(s.trigger > 0 && gameTime > s.begin + 30.0) {
		s.trigger = -1;
		sendPeaceOffer(s.human, s.ai);
	}
	if(!s.ai.isHostile(s.human) || gameTime > s.begin + 90.0) {
		testLog(t()+" PEACE scenario="+name+" accepted="+(s.ai.isHostile(s.human) ? "no" : "yes")+" after="+int(gameTime - s.begin));
		gameSpeed = 1.0;
		return true;
	}
	return false;
}

bool test_peace_lost(double elapsed) { return peace(elapsed, true, 3, 1, "peace_lost"); }
bool test_peace_weak(double elapsed) { return peace(elapsed, true, 1, 3, "peace_weak"); }
bool test_peace_calm(double elapsed) { return peace(elapsed, false, 3, 1, "peace_calm"); }

// Human fleets that fly to an AI planet from another system. The AI can see the system where they start and all fleets on the way,
// except in the scenario hidden.
enum Course { C_Attack, C_Pass, C_Feint };
Region@ origin;
array<vec3d> lastPlace;
double flown = 0, nextFeint = -1;
uint feintsLeft = 3;
bool feintOut = false;

void travel(uint fleets, uint near, uint far1, uint far2, bool seen) {
	siege(0, near, far1, far2);
	// The nearest system that is not one of ours
	double best = INFINITY;
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		Region@ reg = getSystem(i).object;
		if(reg is s.home || reg is s.target || s.bases.find(reg) >= 0)
			continue;
		double dist = reg.position.distanceTo(s.target.position);
		if(dist < best) {
			best = dist;
			@origin = reg;
		}
	}
	for(uint i = 0; i < fleets; ++i)
		s.humanFleets.insertLast(spawn(s.human, origin, i * 0.3));
	if(seen)
		origin.grantVision(s.ai);
	testLog(t()+" ORIGIN distance="+int(best)+" home="+int(origin.position.distanceTo(s.home.position)));
}

vec3d besideTarget() {
	vec3d line = (s.target.position - origin.position).normalized();
	return s.target.position + line * 9000.0 + line.cross(vec3d_up()).normalized(s.target.radius * 1.3);
}

void orderTravel(uint course) {
	if(s.starting)
		return;
	if(s.trigger > 0 && gameTime > s.begin + 3.0) {
		s.trigger = -1;
		testLog(t()+" LEAVE");
		for(uint i = 0; i < s.humanFleets.length; ++i) {
			if(course == C_Attack)
				s.humanFleets[i].addCaptureOrder(s.planet);
			else if(course == C_Pass)
				s.humanFleets[i].addMoveOrder(besideTarget());
		}
		nextFeint = gameTime;
	}
	if(course == C_Feint && s.trigger < 0 && gameTime >= nextFeint && (feintsLeft > 0 || feintOut)) {
		feintOut = !feintOut;
		if(feintOut)
			feintsLeft -= 1;
		nextFeint = gameTime + (feintOut ? 45.0 : 75.0);
		testLog(t()+(feintOut ? " FEINT" : " BACK"));
		for(uint i = 0; i < s.humanFleets.length; ++i)
			s.humanFleets[i].addMoveOrder(feintOut ? s.target.position + vec3d_front(s.target.radius * 0.5) : origin.position + vec3d_front(origin.radius * 0.5));
	}
	// How far the AI fleets fly in total
	while(lastPlace.length < s.aiFleets.length)
		lastPlace.insertLast(s.aiFleets[lastPlace.length].position);
	for(uint i = 0; i < s.aiFleets.length; ++i) {
		if(!s.aiFleets[i].valid)
			continue;
		flown += s.aiFleets[i].position.distanceTo(lastPlace[i]);
		lastPlace[i] = s.aiFleets[i].position;
	}
}

bool travelTo(double elapsed, uint fleets, bool valuable, uint course, bool seen, const string& name) {
	if(s.phase < 2) {
		bool start = ready(elapsed);
		if(valuable && s.phase == 1 && s.planet is null) {
			for(uint i = 0, cnt = s.bases[0].planetCount; i < cnt; ++i) {
				if(s.bases[0].planets[i].owner is s.ai)
					@s.planet = s.bases[0].planets[i];
			}
			if(s.planet !is null)
				makeValuable(s.planet);
		}
		if(start)
			travel(fleets, 2, valuable ? 1 : 0, valuable ? 1 : 3, seen);
		return s.phase < 0;
	}
	orderTravel(course);
	if(!watch(course == C_Attack ? 600.0 : 420.0))
		return false;
	testLog(t()+" FLOWN ai="+int(flown));
	return finish(name);
}
// The same fleets as in defend_second and in defend_chain, but they have to fly to the planet first
bool test_travel(double elapsed) { return travelTo(elapsed, 3, false, C_Attack, true, "travel"); }
bool test_chain_travel(double elapsed) { return travelTo(elapsed, 4, true, C_Attack, true, "chain_travel"); }
// Without vision outside its own systems
bool test_hidden(double elapsed) { return travelTo(elapsed, 3, false, C_Attack, false, "hidden"); }
// Three fleets fly past the system
bool test_pass(double elapsed) { return travelTo(elapsed, 3, false, C_Pass, true, "pass"); }
// Three fleets fly towards the system for 45 seconds and back again, three times
bool test_feint(double elapsed) { return travelTo(elapsed, 3, false, C_Feint, true, "feint"); }

// No fight: one fleet for each kind of flight. Logs every second what an enemy sees of them. Bench/harness replays these flights.
array<Ship@> flyers;
array<vec3d> flightGoals;
array<double> flightEnds;
double flightLog = 0;
bool turnedBack = false;

string dec(double v, int digits) { return ""+(round(v * digits) / digits); }
string exact(const vec3d& v, int digits) { return dec(v.x, digits)+" "+dec(v.y, digits)+" "+dec(v.z, digits); }
string place(const vec3d& v) { return int(v.x)+" "+int(v.y)+" "+int(v.z); }

void fly(Region@ from, Region@ to, double angle, uint kind) {
	Ship@ ship = spawn(s.human, from, angle);
	vec3d goal = to.position + quaterniond_fromAxisAngle(vec3d_up(), angle) * vec3d_front(to.radius * 0.4);
	flyers.insertLast(ship);
	flightGoals.insertLast(goal);
	flightEnds.insertLast(0);
	if(kind == 1)
		ship.addHyperdriveOrder(goal);
	else
		ship.addMoveOrder(goal);
	testLog(t()+" FLIGHT id="+(flyers.length-1)+" kind="+kind+" from="+from.name+" to="+to.name+" distance="+int(ship.position.distanceTo(goal)));
}

bool test_flights(double elapsed) {
	if(s.phase < 2) {
		if(ready(elapsed)) {
			for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
				Region@ reg = getSystem(i).object;
				testLog(t()+" SYSTEM name="+reg.name+" pos="+place(reg.position)+" radius="+int(reg.radius));
			}
			s.human.modFTLCapacity(100000);
			s.human.modFTLStored(100000);
			fly(s.home, s.target, 0.0, 0);
			fly(s.bases[0], s.target, 1.0, 0);
			fly(s.bases[1], s.target, 2.0, 0);
			fly(s.bases[2], s.home, 3.0, 0);
			fly(s.target, s.bases[2], 4.0, 0);
			fly(s.bases[1], s.target, 5.0, 1);
			fly(s.bases[2], s.target, 0.5, 1);
			// Turns back after 40 seconds
			fly(s.bases[1], s.target, 1.5, 2);
			fly(s.target, s.target, 2.5, 0);
			s.begin = gameTime;
		}
		return s.phase < 0;
	}
	if(!turnedBack && gameTime > s.begin + 40.0) {
		turnedBack = true;
		flightGoals[7] = s.bases[1].position + vec3d_front(s.bases[1].radius * 0.4);
		flyers[7].addMoveOrder(flightGoals[7]);
	}
	if(gameTime < flightLog)
		return false;
	flightLog = gameTime + 1.0;
	bool all = true;
	for(uint i = 0, cnt = flyers.length; i < cnt; ++i) {
		Ship@ ship = flyers[i];
		if(!ship.valid || flightEnds[i] > 0)
			continue;
		testLog("[SC] F "+i+" "+dec(gameTime, 100)+" "+exact(ship.position, 10)+" "+exact(ship.velocity, 100)+" "+exact(ship.acceleration, 1000)
			+" "+(ship.isFTLing ? 1 : 0)+" "+place(flightGoals[i]));
		if(ship.position.distanceTo(flightGoals[i]) < 40.0 && ship.velocity.length < 1.0) {
			flightEnds[i] = gameTime;
			testLog(t()+" ARRIVED id="+i+" after="+int(gameTime - s.begin));
		}
		else
			all = false;
	}
	return all || gameTime > s.begin + 700.0;
}

// The human holds a cheap planet next to the AI home without a fleet, and a valuable planet behind it with one fleet.
// The main force of the human (seven fleets) is far away or next to the valuable planet. The AI has six fleets and sees everything.
Region@ front, rear, mainBase;
Planet@ frontPlanet;
enum MainForce { MF_Away, MF_Home, MF_Return, MF_Strike, MF_Bluff };
// A valuable planet of the AI that the main force (three fleets) attacks while the fleets of the AI are away
Region@ treasure;
Planet@ treasurePlanet;
double nextBluff = 0;
uint bluffs = 0;

bool raid(double elapsed, uint force, const string& name) {
	if(s.phase < 2) {
		bool start = ready(elapsed);
		// The game needs a moment to give the planets in the bases to the AI
		if(s.phase == 1 && force >= MF_Strike) {
			for(uint n = 0; n < s.bases.length && treasurePlanet is null; ++n) {
				@treasure = s.bases[n];
				for(uint i = 0, cnt = treasure.planetCount; i < cnt; ++i) {
					if(treasure.planets[i] !is null && treasure.planets[i].owner is s.ai)
						@treasurePlanet = treasure.planets[i];
				}
			}
			if(treasurePlanet is null) {
				if(start) {
					testFail("the AI has no second planet");
					s.phase = -1;
				}
				return s.phase < 0;
			}
		}
		if(s.phase == 1 && s.planet is null) {
			@front = s.target;
			@frontPlanet = settle(front, s.human);
			// The nearest free system behind the border, seen from the home of the AI
			double best = INFINITY;
			for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
				Region@ reg = getSystem(i).object;
				if(reg is s.home || reg is front || s.bases.find(reg) >= 0 || reg.planetCount == 0 || reg.PlanetsMask != 0)
					continue;
				double dist = reg.position.distanceTo(front.position);
				if(dist < best && reg.position.distanceTo(s.home.position) > front.position.distanceTo(s.home.position) + 3000.0) {
					best = dist;
					@rear = reg;
				}
			}
			if(rear is null) {
				testFail("no system behind the border");
				s.phase = -1;
				return true;
			}
			@s.planet = settle(rear, s.human);
			bool strikes = force >= MF_Strike;
			//A strike has to be worth more than the attack that it interrupts
			if(force != MF_Strike)
				makeValuable(s.planet);
			if(strikes) {
				makeValuable(treasurePlanet);
			}
			best = force == MF_Home || strikes ? INFINITY : 0.0;
			for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
				Region@ reg = getSystem(i).object;
				if(reg is s.home || reg is front || reg is rear || s.bases.find(reg) >= 0 || reg.PlanetsMask != 0)
					continue;
				double dist = reg.position.distanceTo(strikes ? treasure.position : rear.position);
				if(strikes && (dist < 5000.0 || reg.position.distanceTo(s.home.position) < 5000.0))
					continue;
				if(force == MF_Home || strikes ? dist < best : (dist > best && dist < 90000.0)) {
					best = dist;
					@mainBase = reg;
				}
			}
			@s.target = rear;
			front.grantVision(s.ai);
			rear.grantVision(s.ai);
			mainBase.grantVision(s.ai);
		}
		if(start) {
			for(uint i = 0; i < 6; ++i)
				s.aiFleets.insertLast(spawn(s.ai, s.home, i * 0.4));
			s.humanFleets.insertLast(spawn(s.human, rear, 0.0));
			for(uint i = 0, cnt = force >= MF_Strike ? 3 : 7; i < cnt; ++i)
				s.humanFleets.insertLast(spawn(s.human, mainBase, i * 0.3));
			war();
			provoke();
			go();
			testLog(t()+" RAID level="+s.planet.level+" loyalty="+int(s.planet.baseLoyalty)+" front="+int(front.position.distanceTo(s.home.position))
				+" rear="+int(rear.position.distanceTo(s.home.position))+" main="+int(mainBase.position.distanceTo(rear.position)));
		}
		return s.phase < 0;
	}
	// The main force comes back when the first fleet of the AI is at one of the two planets, and strikes when most fleets of the AI are away
	if(force != MF_Away && s.phase == 2 && !s.starting) {
		bool atRear = present(s.aiFleets, rear) != 0, atFront = present(s.aiFleets, front) != 0;
		if(atRear || atFront || (force >= MF_Strike && abroad(s.aiFleets) >= 3)) {
			s.phase = 3;
			Region@ to = force >= MF_Strike ? treasure : (atRear ? rear : front);
			for(uint i = 1; i < s.humanFleets.length; ++i)
				s.humanFleets[i].addMoveOrder(to.position + vec3d_front(to.radius * (0.3 + i * 0.05)));
			nextBluff = gameTime + 40.0;
			testLog(t()+" RETURN to "+(force >= MF_Strike ? "treasure" : (atRear ? "rear" : "front")));
		}
	}
	// Turns back before it arrives, and comes again, three times
	if(force == MF_Bluff && s.phase == 3 && bluffs < 5 && gameTime > nextBluff) {
		nextBluff = gameTime + (bluffs % 2 == 0 ? 90.0 : 40.0);
		Region@ to = bluffs % 2 == 0 ? mainBase : treasure;
		bluffs += 1;
		for(uint i = 1; i < s.humanFleets.length; ++i)
			s.humanFleets[i].addMoveOrder(to.position + vec3d_front(to.radius * (0.3 + i * 0.05)));
		testLog(t()+" BLUFF "+(to is mainBase ? "back" : "again"));
	}
	bool over = force >= MF_Strike ? watch(1000.0, 400.0) : watch(700.0, 200.0);
	if(!over)
		return false;
	testLog(t()+" RAIDED front="+(frontPlanet.owner is s.ai ? "ai" : "human")+" rear="+(s.planet.owner is s.ai ? "ai" : "human")
		+(treasurePlanet is null ? "" : " treasure="+(treasurePlanet.owner is s.ai ? "ai" : "human")));
	return finish(name);
}
bool test_raid_away(double elapsed) { return raid(elapsed, MF_Away, "raid_away"); }
bool test_raid_home(double elapsed) { return raid(elapsed, MF_Home, "raid_home"); }
bool test_raid_return(double elapsed) { return raid(elapsed, MF_Return, "raid_return"); }
bool test_recall_strike(double elapsed) { return raid(elapsed, MF_Strike, "recall_strike"); }
bool test_recall_bluff(double elapsed) { return raid(elapsed, MF_Bluff, "recall_bluff"); }

// The human attacks several systems of the AI at the same moment, each with a group that is weaker than all six fleets of the AI together
// but stronger than half of them. Three fleets of the AI wait at home, three in a system far away. Counts how often every fleet gets another goal.
class Front {
	Region@ region;
	Planet@ planet;
	array<Ship@> fleets;
	double fell = -1;
	// Income at the start, and how long the AI owned the planet (in seconds)
	double income = 0, owned = 0;
};
array<Front@> fronts;
Region@ yard;
array<int> goals;
uint goalChanges = 0;
double lastOwned = -1;

// For paired fights: the game is saved when all fleets are there and before the war starts. paired.ps1 loads it once for every version of the AI
bool saveOnly = false, wasLoaded = false;
string multiName;
double multiLoyalty = 15;

void writeShips(SaveFile& file, array<Ship@>& ships) {
	uint cnt = ships.length;
	file << cnt;
	for(uint i = 0; i < cnt; ++i)
		file << ships[i];
}

void readShips(SaveFile& file, array<Ship@>& ships) {
	uint cnt = 0;
	file >> cnt;
	ships.length = cnt;
	for(uint i = 0; i < cnt; ++i)
		file >> ships[i];
}

void save(SaveFile& file) {
	file << saveOnly;
	if(!saveOnly)
		return;
	file << multiName;
	file << s.ai;
	file << s.home;
	file << yard;
	for(uint i = 0; i < 3; ++i)
		file << s.bases[i];
	writeShips(file, s.aiFleets);
	writeShips(file, s.humanFleets);
	uint cnt = fronts.length;
	file << cnt;
	for(uint i = 0; i < cnt; ++i) {
		file << fronts[i].region;
		file << fronts[i].planet;
		file << fronts[i].income;
		writeShips(file, fronts[i].fleets);
	}
}

void load(SaveFile& file) {
	file >> wasLoaded;
	if(!wasLoaded)
		return;
	file >> multiName;
	file >> s.ai;
	file >> s.home;
	file >> yard;
	s.bases.length = 3;
	for(uint i = 0; i < 3; ++i)
		file >> s.bases[i];
	readShips(file, s.aiFleets);
	readShips(file, s.humanFleets);
	uint cnt = 0;
	file >> cnt;
	fronts.length = cnt;
	for(uint i = 0; i < cnt; ++i) {
		@fronts[i] = Front();
		file >> fronts[i].region;
		file >> fronts[i].planet;
		file >> fronts[i].income;
		readShips(file, fronts[i].fleets);
	}
}

// Continues a game of saveMulti()
bool test_multi_loaded(double elapsed) {
	if(s.phase < 2) {
		if(!wasLoaded) {
			testFail("no staged fight in the save");
			return true;
		}
		ai_full_speed.value = 1.0;
		gameSpeed = SPEED;
		@s.human = playerEmpire;
		@s.target = fronts[0].region;
		@s.planet = fronts[0].planet;
		goals.length = s.aiFleets.length;
		for(uint i = 0; i < goals.length; ++i)
			goals[i] = -1;
		s.phase = 2;
		s.trigger = 1.0;
		war();
		go();
		testLog(t()+" LOADED "+multiName+" fronts="+fronts.length+" aiFleets="+alive(s.aiFleets)+" humanFleets="+alive(s.humanFleets)+" loyalty="+int(s.ai.GlobalLoyalty.value));
	}
	array<uint> none;
	return multi(elapsed, none, false, 0, multiName);
}

// levels: 0 food planet, 1 a planet of level 1, 3 a planet of level 3
void upgrade(Planet@ pl, uint level) {
	if(level == 0)
		makeFood(pl);
	else if(level == 3)
		makeValuable(pl);
	else {
		setResource(pl, "Supercarbons");
		pl.setResourceLocked(pl.addResource(getResourceID("Grain")), true);
		pl.setResourceLocked(pl.addResource(getResourceID("Water")), true);
		pl.addPopulation(4.0);
	}
}

// near: the other three fleets are not far away, so all six can save a planet before it falls
bool multi(double elapsed, const array<uint>& levels, bool atHome, uint each, const string& name, bool near = false) {
	if(s.phase < 2) {
		bool start = ready(elapsed);
		if(s.phase == 1 && fronts.length == 0) {
			for(uint i = 0; i < levels.length; ++i) {
				Front f;
				@f.region = atHome && i == 0 ? s.home : s.bases[i];
				if(f.region is s.home)
					@f.planet = s.ai.Homeworld;
				for(uint n = 0, cnt = f.region.planetCount; n < cnt && f.planet is null; ++n) {
					if(f.region.planets[n].owner is s.ai)
						@f.planet = f.region.planets[n];
				}
				if(f.planet is null) {
					// The game needs a moment to give the planets in the bases to the AI
					fronts.length = 0;
					return false;
				}
				if(f.region !is s.home)
					upgrade(f.planet, levels[i]);
				fronts.insertLast(f);
			}
			double best = INFINITY;
			if(near)
				@yard = s.bases[2];
			for(uint i = 0, cnt = near ? 0 : systemCount; i < cnt; ++i) {
				Region@ reg = getSystem(i).object;
				double dist = reg.position.distanceTo(s.home.position);
				if(reg is s.home || s.bases.find(reg) >= 0 || reg.planetCount == 0 || reg.PlanetsMask != 0 || dist < 14000.0 || dist > best)
					continue;
				best = dist;
				@yard = reg;
			}
			if(yard is null) {
				testFail("no system for the other fleets");
				s.phase = -1;
				return true;
			}
			if(!near)
				settle(yard, s.ai);
		}
		if(start) {
			// Loyal planets hold for about 4 minutes, so that the fleets can come in time
			s.ai.GlobalLoyalty += multiLoyalty;
			@s.target = fronts[0].region;
			@s.planet = fronts[0].planet;
			for(uint i = 0; i < 3; ++i)
				s.aiFleets.insertLast(spawn(s.ai, atHome ? s.bases[2] : s.home, i * 0.5));
			for(uint i = 0; i < 3; ++i)
				s.aiFleets.insertLast(spawn(s.ai, yard, i * 0.5));
			goals.length = s.aiFleets.length;
			string text;
			for(uint i = 0; i < fronts.length; ++i) {
				auto@ f = fronts[i];
				f.income = f.planet.income;
				for(uint n = 0; n < each; ++n) {
					Ship@ ship = spawn(s.human, f.region, n * 0.4, 0.6);
					f.fleets.insertLast(ship);
					s.humanFleets.insertLast(ship);
				}
				text += " "+f.region.name+" level="+f.planet.level+" income="+f.planet.income+" home="+int(f.region.position.distanceTo(s.home.position))
					+" yard="+int(f.region.position.distanceTo(yard.position));
			}
			for(uint i = 0; i < goals.length; ++i)
				goals[i] = -1;
			war();
			go();
			testLog(t()+" FRONTS"+text);
		}
		return s.phase < 0;
	}
	if(saveOnly) {
		if(s.phase == 2 && gameTime > s.begin + 15.0) {
			s.phase = 3;
			s.trigger = gameTime + 20.0;
			multiName = name;
			testFocusCamera(s.target);
		}
		return s.phase == 3 && gameTime > s.trigger;
	}
	if(!s.starting && s.trigger > 0 && gameTime > s.begin + 3.0) {
		s.trigger = -1;
		for(uint i = 0; i < fronts.length; ++i) {
			for(uint n = 0; n < fronts[i].fleets.length; ++n)
				fronts[i].fleets[n].addCaptureOrder(fronts[i].planet);
		}
	}
	while(lastPlace.length < s.aiFleets.length)
		lastPlace.insertLast(s.aiFleets[lastPlace.length].position);
	for(uint i = 0; i < s.aiFleets.length; ++i) {
		Ship@ ship = s.aiFleets[i];
		if(!ship.valid)
			continue;
		flown += ship.position.distanceTo(lastPlace[i]);
		lastPlace[i] = ship.position;
		if(s.starting || !ship.isMoving)
			continue;
		// The attacked system that the fleet flies to. It also gathers near this system
		int goal = -1;
		double best = 9000.0;
		for(uint n = 0; n < fronts.length; ++n) {
			double dist = ship.computedDestination.distanceTo(fronts[n].region.position);
			if(dist < best) {
				best = dist;
				goal = n;
			}
		}
		if(goal < 0 || goal == goals[i])
			continue;
		if(goals[i] >= 0) {
			goalChanges += 1;
			testLog(t()+" GOAL fleet="+i+" from="+goals[i]+" to="+goal);
		}
		goals[i] = goal;
	}
	string held;
	uint count = 0;
	double income = 0, kept = 0;
	double step = s.starting || lastOwned < 0 ? 0.0 : gameTime - lastOwned;
	lastOwned = gameTime;
	for(uint i = 0; i < fronts.length; ++i) {
		auto@ f = fronts[i];
		bool ours = f.planet.valid && f.planet.owner is s.ai;
		if(!ours && f.fell < 0) {
			f.fell = gameTime - s.begin;
			testLog(t()+" FELL front="+i+" after="+int(f.fell));
		}
		count += ours ? 1 : 0;
		if(ours)
			f.owned += step;
		income += f.income * (gameTime - s.begin);
		kept += f.income * f.owned;
		held += (i == 0 ? "" : ",") + (ours ? "ai" : "human") + ":" + int(f.fell);
	}
	// Always the same length, so that the time of the planets can be compared
	if(!watch(1000.0, 1000.0))
		return false;
	testLog(t()+" MULTI held="+count+"/"+fronts.length+" planets="+held+" changes="+goalChanges+" flown="+int(flown)+" income="+int(kept / income * 100.0));
	return finish(name);
}
// Two planets of level 3 and 1
bool test_multi_two(double elapsed) { array<uint> l = {3, 1}; return multi(elapsed, l, false, 4, "multi_two"); }
// Three planets of level 1, 3 and 1
bool test_multi_three(double elapsed) { array<uint> l = {1, 3, 1}; return multi(elapsed, l, false, 4, "multi_three"); }
// The home planet and a planet of level 3
bool test_multi_home(double elapsed) { array<uint> l = {3, 3}; return multi(elapsed, l, true, 4, "multi_home"); }
// Two weak groups: half of the fleets are enough for each of them
bool test_multi_split(double elapsed) { array<uint> l = {3, 3}; return multi(elapsed, l, false, 2, "multi_split"); }
// A planet of level 1 and one of level 3, with all fleets nearby
bool test_multi_near(double elapsed) { array<uint> l = {1, 3}; return multi(elapsed, l, false, 4, "multi_near", true); }
bool test_save_multi_two(double elapsed) { saveOnly = true; return test_multi_two(elapsed); }
bool test_save_multi_three(double elapsed) { saveOnly = true; return test_multi_three(elapsed); }
bool test_save_multi_home(double elapsed) { saveOnly = true; return test_multi_home(elapsed); }
bool test_save_multi_split(double elapsed) { saveOnly = true; return test_multi_split(elapsed); }
bool test_save_multi_near(double elapsed) { saveOnly = true; return test_multi_near(elapsed); }
// One attacked planet of level 3
bool test_multi_one(double elapsed) { array<uint> l = {3}; return multi(elapsed, l, false, 4, "multi_one"); }
// One attacked planet of level 1 or 3 that holds for a short or a long time
bool test_multi_any(double elapsed) {
	if(s.phase == 0)
		multiLoyalty = int(randomd(5.0, 19.0));
	array<uint> l = {randomd() < 0.5 ? 1 : 3};
	return multi(elapsed, l, false, 4, "multi_any");
}
bool test_save_multi_any(double elapsed) { saveOnly = true; return test_multi_any(elapsed); }
bool test_save_multi_one(double elapsed) { saveOnly = true; return test_multi_one(elapsed); }
