// Threat map
// ----------
// Follows the enemy fleets that we can see and works out which of our systems they fly to. Interception.as does the calculations.
// Uses only what a player can see too: position, movement and strength of visible fleets.
//

import empire_ai.weasel.WeaselAI;
import empire_ai.weasel.Intelligence;
import empire_ai.weasel.Systems;
import empire_ai.weasel.Interception;

import systems;

final class SeenFleet {
	Object@ obj;
	FleetTrack track;

	void save(SaveFile& file) {
		file << obj;
		track.save(file);
	}

	void load(SaveFile& file) {
		file >> obj;
		track.load(file);
	}
};

final class SystemThreat {
	Region@ region;
	Threat threat;
	//When a fleet probably flew here for the last time
	double lastSeen = 0;

	void save(SaveFile& file) {
		file << region;
		threat.save(file);
		file << lastSeen;
	}

	void load(SaveFile& file) {
		file >> region;
		threat.load(file);
		file >> lastSeen;
	}
};

final class ThreatMap {
	array<SeenFleet@> fleets;
	array<SystemThreat@> threats;
	double nextUpdate = 0;

	//All systems of the galaxy, by their index
	array<FlightTarget@> spots;
	array<FlightForecast@> flights;

	void save(SaveFile& file) {
		uint cnt = fleets.length;
		file << cnt;
		for(uint i = 0; i < cnt; ++i)
			fleets[i].save(file);
		cnt = threats.length;
		file << cnt;
		for(uint i = 0; i < cnt; ++i)
			threats[i].save(file);
	}

	void load(SaveFile& file) {
		uint cnt = 0;
		file >> cnt;
		for(uint i = 0; i < cnt; ++i) {
			SeenFleet fleet;
			fleet.load(file);
			if(fleet.obj !is null)
				fleets.insertLast(fleet);
		}
		file >> cnt;
		for(uint i = 0; i < cnt; ++i) {
			SystemThreat threat;
			threat.load(file);
			if(threat.region !is null)
				threats.insertLast(threat);
		}
	}

	//The active threat for a system, or null
	Threat@ get(Region@ region) {
		for(uint i = 0, cnt = threats.length; i < cnt; ++i) {
			if(threats[i].region is region && threats[i].threat.active)
				return threats[i].threat;
		}
		return null;
	}

	SystemThreat@ find(Region@ region, bool create) {
		for(uint i = 0, cnt = threats.length; i < cnt; ++i) {
			if(threats[i].region is region)
				return threats[i];
		}
		if(!create)
			return null;
		SystemThreat threat;
		@threat.region = region;
		threats.insertLast(threat);
		return threat;
	}

	void watch(AI& ai, Object@ obj) {
		if(!obj.valid || !ai.empire.isHostile(obj.owner) || !obj.isVisibleTo(ai.empire))
			return;
		SeenFleet@ fleet;
		for(uint i = 0, cnt = fleets.length; i < cnt; ++i) {
			if(fleets[i].obj is obj) {
				@fleet = fleets[i];
				break;
			}
		}
		if(fleet is null) {
			@fleet = SeenFleet();
			@fleet.obj = obj;
			fleets.insertLast(fleet);
		}
		fleet.track.see(ai.behavior.combat, obj.position, obj.velocity, obj.acceleration, sqrt(max(obj.getFleetStrength(), 0.0)));
	}

	//ourStrength: sum of the strengths of our fleets
	void update(AI& ai, Intelligence& intelligence, Systems& systems, double ourStrength, bool log) {
		if(gameTime < nextUpdate)
			return;
		nextUpdate = gameTime + 1.0;
		auto@ rules = ai.behavior.combat;

		//The game can create new systems
		if(spots.length != systemCount) {
			spots.length = 0;
			for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
				FlightTarget spot;
				spot.position = getSystem(i).position;
				spot.radius = getSystem(i).radius;
				spots.insertLast(spot);
			}
		}

		for(uint i = 0, cnt = intelligence.intel.length; i < cnt; ++i) {
			auto@ intel = intelligence.intel[i];
			if(intel is null || !ai.empire.isHostile(intel.empire))
				continue;
			for(uint n = 0, ncnt = intel.fleets.length; n < ncnt; ++n)
				watch(ai, intel.fleets[n].obj);
		}

		flights.length = 0;
		for(int i = int(fleets.length) - 1; i >= 0; --i) {
			auto@ fleet = fleets[i];
			bool seenNow = fleet.track.seen >= gameTime;
			//We saw how it was destroyed, there is peace, or we do not know for a long time where it is
			if((!seenNow && !fleet.obj.valid && gameTime < fleet.track.seen + 5.0) || !ai.empire.isHostile(fleet.obj.owner)
					|| gameTime > fleet.track.seen + rules.threatForget) {
				fleets.removeAt(i);
				continue;
			}
			//In a system we see it without this map
			if(seenNow && fleet.obj.region !is null) {
				auto@ here = find(fleet.obj.region, false);
				if(here !is null)
					here.threat.entered(fleet.track);
			}
			//A fleet that stands somewhere threatens only the system it is in
			if(!fleet.track.moving || fleet.track.strength <= 0)
				continue;
			FlightForecast flight;
			@flight.track = fleet.track;
			forecast(rules, fleet.track, spots, flight.shares, flight.arrivals);
			flights.insertLast(flight);
		}
		for(uint i = 0, cnt = flights.length; i < cnt; ++i) {
			auto@ flight = flights[i];
			for(uint n = 0, ncnt = systems.owned.length; n < ncnt; ++n) {
				Region@ region = systems.owned[n].obj;
				uint index = systems.owned[n].desc.index;
				if(index >= flight.arrivals.length)
					continue;
				if(flight.arrivals[index] == INFINITY || flight.track.position.distanceTo(spots[index].position) < spots[index].radius)
					continue;
				double share = groupShare(rules, flights, i, index, spots[index]);
				if(share < rules.threatKeepShare)
					continue;
				auto@ threat = find(region, share >= rules.threatShare);
				if(threat is null)
					continue;
				threat.threat.add(rules, flight.track, share, flight.arrivals[index]);
				threat.lastSeen = gameTime;
			}
		}

		for(int i = int(threats.length) - 1; i >= 0; --i) {
			auto@ threat = threats[i];
			if(threat.region.ContestedMask & ai.mask != 0)
				threat.threat.arrived();
			bool before = threat.threat.active;
			bool now = threat.threat.decide(rules, ourStrength);
			if(log && now != before)
				ai.print(now ? "THREAT: strength "+int(threat.threat.strength)+" comes in "+int(threat.threat.arrival - gameTime)+"s" : "THREAT: over", threat.region);
			if(!now && gameTime > threat.lastSeen + rules.threatForget)
				threats.removeAt(i);
		}
	}
};
