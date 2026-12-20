// Choice of the next support ship design for a fleet or planet: keeps the money
// invested in each design in use even. Used by auto-buy and by defense.
import resources;
import cargo;
import ship_groups;

class SupportBalance {
	array<const Design@> designs;
	array<int> costs;
	array<int> invested;

	//freeOnly: only designs that defense can build (no maintenance cost).
	SupportBalance(Empire& owner, bool freeOnly) {
		ReadLock lock(owner.designMutex);
		for(uint i = 0, cnt = owner.designCount; i < cnt; ++i) {
			const Design@ dsg = owner.designs[i];
			if(dsg.obsolete || dsg.newest() !is dsg || !dsg.hasTag(ST_Support))
				continue;
			if(freeOnly && dsg.hasTag(ST_HasMaintenanceCost))
				continue;
			//Extra costs (ore, influence, energy, FTL) may be impossible to pay.
			//Such an order would wait forever and block auto-buy.
			if(hasDesignCosts(dsg))
				continue;
			designs.insertLast(dsg);
			costs.insertLast(max(getBuildCost(dsg), 1));
			invested.insertLast(0);
		}
	}

	//Counts ships that the fleet already has.
	void add(const Design@ dsg, uint amount = 1) {
		const Design@ updated = dsg.mostUpdated();
		for(uint i = 0, cnt = designs.length; i < cnt; ++i) {
			if(designs[i].mostUpdated() is updated) {
				invested[i] += costs[i] * int(amount);
				return;
			}
		}
	}

	void addFleet(Object& leader) {
		array<GroupData> groups;
		groups.syncFrom(leader.getSupportGroups());
		for(uint i = 0, cnt = groups.length; i < cnt; ++i)
			add(groups[i].dsg, groups[i].amount + groups[i].ordered);
	}

	//The design with the lowest investment after one more ship, or null.
	//Negative limits are not checked.
	const Design@ pick(int room = -1, int money = -1, double labor = -1.0) {
		int best = -1;
		for(uint i = 0, cnt = designs.length; i < cnt; ++i) {
			if(room >= 0 && int(designs[i].size) > room)
				continue;
			if(money >= 0 && costs[i] > money)
				continue;
			if(labor >= 0 && getLaborCost(designs[i], 1) > labor)
				continue;
			if(best == -1 || invested[i] + costs[i] < invested[best] + costs[best])
				best = i;
		}
		if(best == -1)
			return null;
		return designs[best];
	}
};

//The smallest design that defense can build, or null.
const Design@ getSmallestDefenseDesign(Empire& owner) {
	SupportBalance balance(owner, freeOnly=true);
	const Design@ found;
	for(uint i = 0, cnt = balance.designs.length; i < cnt; ++i) {
		if(found is null || balance.designs[i].size < found.size)
			@found = balance.designs[i];
	}
	return found;
}
