// Which asteroids and artifacts belong to another empire, so they cannot be towed away in peace.
// Used by the tow order, the tractor beam ability, the AI and the GUI.
//
// A system belongs to another empire when that empire has a planet or an outpost there and we
// have no planet there. Without any planets, a system where we also have an outpost is shared.
// Only major empires claim systems, not Remnants or pirates.

//The other empire that the system belongs to, or null. With peaceOnly, empires we are at war with do not count.
Empire@ getTerritoryOwner(Empire@ emp, Region@ reg, bool peaceOnly) {
	if(emp is null || reg is null)
		return null;
	//Planets and outposts. The mask with only planets is not sent to clients.
	uint others = reg.TradeMask & ~emp.mask;
	if(others == 0)
		return null;
	bool hasPlanet = false;
	for(uint i = 0, cnt = reg.planetCount; i < cnt; ++i) {
		Planet@ pl = reg.planets[i];
		if(pl is null)
			continue;
		Empire@ owner = pl.owner;
		if(owner is emp)
			return null;
		if(owner !is null && owner.valid && owner.major)
			hasPlanet = true;
	}
	if(!hasPlanet && reg.TradeMask & emp.mask != 0)
		return null;
	for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
		Empire@ other = getEmpire(i);
		if(other is emp || !other.major || other.mask & others == 0)
			continue;
		if(!peaceOnly || !emp.isHostile(other))
			return other;
	}
	return null;
}

//The empire because of which emp cannot take the asteroid or artifact with a tractor beam, or null.
//An object that is already on the beam can be carried on.
Empire@ getTowBlocker(Empire@ emp, Object@ cargo) {
	if(emp is null || !emp.major || cargo is null || !(cargo.isAsteroid || cargo.isArtifact))
		return null;
	if(cargo.isAsteroid) {
		//An asteroid with a mining base belongs to the owner of the base everywhere
		Empire@ owner = cargo.owner;
		if(owner !is null && owner.valid && owner.major && owner !is emp && !emp.isHostile(owner))
			return owner;
	}
	return getTerritoryOwner(emp, cargo.region, true);
}
