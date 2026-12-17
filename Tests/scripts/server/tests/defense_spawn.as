// Empire defense (generateDefense) must not create support ships where they have
// no room: such a ship gets no leader and is destroyed after a few minutes.
// Order of targets: places set to defend, the capital, then the planet closest
// to the capital with room. If no place has room, the ship waits.
import object_creation;
import systems;
import ship_groups;

//Defense ships are supports without maintenance cost (see getDefenseDesign).
bool isDefenseDesign(const Design@ dsg) {
	return dsg !is null && dsg.hasTag(ST_Support) && !dsg.hasTag(ST_HasMaintenanceCost);
}

//Defense ships of a leader. Other tests may give it other supports.
uint defenseCount(Object@ leader) {
	array<GroupData> groups;
	groups.syncFrom(leader.getSupportGroups());
	uint total = 0;
	for(uint i = 0, cnt = groups.length; i < cnt; ++i) {
		if(isDefenseDesign(groups[i].dsg))
			total += groups[i].amount;
	}
	return total;
}

//A free planet in the capital's system, so the player gets no new system
//(other tests look at the player's systems).
Planet@ findOtherPlanet(Planet@ home) {
	Region@ reg = home.region;
	for(uint n = 0, pcnt = reg.planetCount; n < pcnt; ++n) {
		Planet@ pl = reg.planets[n];
		if(pl !is null && pl !is home && !pl.owner.valid)
			return pl;
	}
	return null;
}

//Defense ships at all planets of the player.
uint allDefenseCount() {
	uint total = 0;
	for(uint i = 0, cnt = playerEmpire.planetCount; i < cnt; ++i) {
		Planet@ pl = playerEmpire.planetList[i];
		if(pl !is null)
			total += defenseCount(pl);
	}
	return total;
}

//Defense ships of the player near obj that have no leader.
uint countOrphans(Object@ obj) {
	vec3d ext(2000.0);
	array<Object@>@ objs = findInBox(obj.position - ext, obj.position + ext, playerEmpire.mask);
	uint count = 0;
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		Ship@ ship = cast<Ship>(objs[i]);
		if(ship !is null && ship.valid && ship.hasSupportAI && ship.Leader is null
				&& isDefenseDesign(ship.blueprint.design)) {
			count += 1;
			if(count <= 3)
				testLog("  without leader: " + ship.name + " size " + ship.blueprint.design.size + " id " + ship.id
					+ " in " + (ship.region is null ? "space" : ship.region.name)
					+ " dist " + int(ship.position.distanceTo(obj.position)));
		}
	}
	return count;
}

//New support ships without leader near the capital and the other planet (same
//system or close): other tests may have left some before.
uint newOrphans(DefenseScenario@ sc) {
	uint now = countOrphans(sc.capital);
	return now > sc.orphansStart ? now - sc.orphansStart : 0;
}

//Defense is given in small parts every frame for a few seconds, like the empire
//tick does. A very large amount at once makes getDefenseDesign find no design.
const double FEED_PER_FRAME = 30.0;

void makeFull(Object@ obj) {
	obj.modSupplyCapacity(int(obj.SupplyUsed) - int(obj.SupplyCapacity));
}

class DefenseScenario {
	uint phase = 0;
	double waitUntil = 0;
	Planet@ capital;
	Planet@ other;
	uint capitalStart = 0;
	uint otherStart = 0;
	uint orphansStart = 0;
	uint allStart = 0;
	double feedUntil = 0;
};

DefenseScenario scen;
bool test_defense_goes_where_there_is_room(double elapsed) {
	DefenseScenario@ sc = scen;
	if(elapsed < sc.feedUntil)
		playerEmpire.generateDefense(FEED_PER_FRAME);
	if(elapsed < sc.waitUntil)
		return false;

	if(sc.phase == 0) {
		@sc.capital = playerEmpire.Homeworld;
		testCheck(sc.capital !is null, "player has a capital");
		if(sc.capital is null)
			return true;
		@sc.other = findOtherPlanet(sc.capital);
		testCheck(sc.other !is null, "there is a free planet in the capital's system");
		if(sc.other is null)
			return true;
		sc.other.takeoverPlanet(playerEmpire, 0.0);
		//Earlier tests may have left supports on order at the capital (auto-buy).
		//Stop that, so only defense adds ships during the test.
		sc.capital.autoBuySupports = false;
		//Earlier tests may have set places to defend; this test checks the fallback.
		array<Object@> defending;
		{
			DataList@ objs = playerEmpire.getDefending();
			Object@ obj;
			while(receive(objs, obj))
				defending.insertLast(obj);
		}
		for(uint i = 0, cnt = defending.length; i < cnt; ++i)
			playerEmpire.setDefending(defending[i], false);
		testLog("cleared " + defending.length + " places to defend");
		//Fill the defense storage, so the next defense makes ships.
		playerEmpire.modDefenseStorage(-playerEmpire.globalDefenseStorage);
		sc.phase = 1;
		sc.waitUntil = elapsed + 2.0;
		return false;
	}

	if(sc.phase == 1) {
		//Wait until supports ordered by earlier tests are finished.
		if(sc.capital.hasOrderedSupports || sc.capital.constructingSupport) {
			if(elapsed > 200.0) {
				testFail("the capital still builds supports from earlier tests");
				return true;
			}
			return false;
		}
		testCheck(sc.other.owner is playerEmpire, "second planet belongs to the player");
		makeFull(sc.capital);
		sc.other.modSupplyCapacity(+300);
		sc.phase = 2;
		sc.waitUntil = elapsed + 1.0;
		return false;
	}

	if(sc.phase == 2) {
		testLog("capital " + sc.capital.name + " supply " + sc.capital.SupplyUsed + "/" + sc.capital.SupplyCapacity
			+ ", other " + sc.other.name + " supply " + sc.other.SupplyUsed + "/" + sc.other.SupplyCapacity
			+ ", orphans " + countOrphans(sc.capital));
		sc.capitalStart = defenseCount(sc.capital);
		sc.otherStart = defenseCount(sc.other);
		sc.orphansStart = countOrphans(sc.capital);
		sc.feedUntil = elapsed + 4.0;
		sc.phase = 3;
		sc.waitUntil = elapsed + 6.0;
		return false;
	}

	if(sc.phase == 3) {
		uint capitalNew = defenseCount(sc.capital) - sc.capitalStart;
		uint otherNew = defenseCount(sc.other) - sc.otherStart;
		testLog("other supply " + sc.other.SupplyUsed + "/" + sc.other.SupplyCapacity + " supports " + sc.other.supportCount
			+ ", dist capital-other " + int(sc.capital.position.distanceTo(sc.other.position)));
		testLog("full capital: capital got " + capitalNew + ", other planet got " + otherNew
			+ ", new ships without leader " + newOrphans(sc));
		testCheck(capitalNew == 0, "full capital got no defense ships");
		testCheck(otherNew > 0, "the closest planet with room got the defense ships");
		testCheck(newOrphans(sc) == 0, "no defense ship without leader");
		
		//Now no place has room.
		makeFull(sc.other);
		sc.phase = 4;
		sc.waitUntil = elapsed + 1.0;
		return false;
	}

	if(sc.phase == 4) {
		sc.capitalStart = defenseCount(sc.capital);
		sc.otherStart = defenseCount(sc.other);
		sc.feedUntil = elapsed + 4.0;
		sc.phase = 5;
		sc.waitUntil = elapsed + 6.0;
		return false;
	}

	if(sc.phase == 5) {
		testCheck(defenseCount(sc.capital) == sc.capitalStart, "no ship added to the full capital");
		testCheck(defenseCount(sc.other) == sc.otherStart, "no ship added to the full planet");
		testCheck(newOrphans(sc) == 0, "all full: no defense ship without leader");
		
		//Room again: the waiting ship goes to the other planet, or to another
		//planet of the player that has room.
		sc.other.modSupplyCapacity(+300);
		sc.phase = 6;
		sc.waitUntil = elapsed + 1.0;
		return false;
	}

	if(sc.phase == 6) {
		sc.allStart = allDefenseCount();
		playerEmpire.generateDefense(1.0);
		sc.phase = 7;
		sc.waitUntil = elapsed + 3.0;
		return false;
	}

	uint otherNew = defenseCount(sc.other) - sc.otherStart;
	uint allNew = allDefenseCount() - sc.allStart;
	testLog("room again: other planet got " + otherNew + ", all planets " + allNew);
	testCheck(allNew >= 1, "the waiting defense ship went to a planet that has room again");
	testCheck(newOrphans(sc) == 0, "room again: no defense ship without leader");
	return true;
}

//Labor of all defense ships at the player's planets.
double allDefenseLabor() {
	double total = 0;
	for(uint i = 0, cnt = playerEmpire.planetCount; i < cnt; ++i) {
		Planet@ pl = playerEmpire.planetList[i];
		if(pl is null)
			continue;
		array<GroupData> groups;
		groups.syncFrom(pl.getSupportGroups());
		for(uint n = 0, gcnt = groups.length; n < gcnt; ++n) {
			if(isDefenseDesign(groups[n].dsg))
				total += double(groups[n].amount) * getLaborCost(groups[n].dsg, 1);
		}
	}
	return total;
}

//A one-time gift of defense (research, creep camp reward) that is worth many
//ships must become ships at once, not only one of them.
class GiftScenario {
	uint phase = 0;
	double waitUntil = 0;
	double startLabor = 0;
	double gift = 0;
};
GiftScenario gift;
bool test_defense_gift_becomes_ships(double elapsed) {
	GiftScenario@ sc = gift;
	if(elapsed < sc.waitUntil)
		return false;
	if(sc.phase == 0) {
		Planet@ capital = playerEmpire.Homeworld;
		testCheck(capital !is null, "player has a capital");
		if(capital is null)
			return true;
		capital.modSupplyCapacity(+5000);
		playerEmpire.modDefenseStorage(-playerEmpire.globalDefenseStorage);
		sc.phase = 1;
		sc.waitUntil = elapsed + 2.0;
		return false;
	}
	if(sc.phase == 1) {
		sc.startLabor = allDefenseLabor();
		sc.gift = 200.0;
		playerEmpire.generateDefense(sc.gift);
		sc.phase = 2;
		sc.waitUntil = elapsed + 3.0;
		return false;
	}
	double got = allDefenseLabor() - sc.startLabor;
	Planet@ capital = playerEmpire.Homeworld;
	testLog("capital supply " + capital.SupplyUsed + "/" + capital.SupplyCapacity);
	testLog("gift " + int(sc.gift) + " labor of defense, ships worth " + int(got) + " labor were created");
	//The last ship may be only partly paid; it waits for more defense.
	double maxCost = 0;
	for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
		const Design@ dsg = playerEmpire.designs[i];
		if(!dsg.obsolete && isDefenseDesign(dsg))
			maxCost = max(maxCost, getLaborCost(dsg, 1));
	}
	testCheck(got + maxCost >= sc.gift - 0.01, "the gift became defense ships, except the last ship that is not fully paid (largest "
		+ int(maxCost) + " labor)");
	testCheck(countOrphans(playerEmpire.Homeworld) == 0, "gift: no defense ship without leader");
	return true;
}
