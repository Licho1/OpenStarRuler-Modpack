// Reactions
// ---------
// The AI does not react to a sudden event at once, but after a delay that depends on its difficulty, like a human
// player who has to notice it first. The delays are in AIBehavior (reactionDelay, reactionSpread).
//

import empire_ai.weasel.WeaselAI;

final class Reaction {
	//Time when we may react, negative while nothing happens
	double due = -1;

	void save(SaveFile& file) {
		file << due;
	}

	void load(SaveFile& file) {
		file >> due;
	}

	//Call this regularly. Returns true when the event goes on and we have had the time to react to it.
	bool ready(AI& ai, bool happening) {
		if(!happening) {
			due = -1;
			return false;
		}
		if(due < 0) {
			double spread = ai.behavior.reactionSpread;
			due = gameTime + ai.behavior.reactionDelay * randomd(1.0 - spread, 1.0 + spread);
		}
		return gameTime >= due;
	}
};
