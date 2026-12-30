// The AI makes the same number of decisions per game minute at every game speed, in a new game and in a
// loaded save. tools/run-tests.ps1 starts these two games one after another, with the same profile folder:
// @run save
// @run loaded -LoadSave ai_speed
// In one game with other tests (-OneGame) both tests do nothing.
import empire_ai.weasel.WeaselAI;
import settings.game_settings;
from empire import ai_full_speed;

final class StepCounter : AIComponent {
	uint steps = 0;
	void focusTick(double time) override {
		steps += 1;
	}
};

// Decisions of the real AI in 10 game seconds, when every call covers this much game time
uint decisions(double timePerCall) {
	AI ai;
	EmpireSettings settings;
	ai.init(playerEmpire, settings);
	StepCounter counter;
	ai.components.length = 0;
	ai.add(counter);
	ai.tick(playerEmpire, 0.0); // Only starts the components
	counter.steps = 0;
	for(uint i = 0, cnt = uint(10.0 / timePerCall + 0.5); i < cnt; ++i)
		ai.tick(playerEmpire, timePerCall);
	return counter.steps;
}

void check(const string& label) {
	testCheck(ai_full_speed.value == 1.0, label + ": the AI runs at full speed by default");
	uint slow = decisions(0.25), fast = decisions(2.5);
	testLog(label + ": decisions in 10 game seconds: " + slow + " at speed 1, " + fast + " at speed 10");
	testCheck(slow > 0 && fast == slow, label + ": as many decisions at speed 10 as at speed 1");
}

bool skip(bool loaded) {
	return testFilter.findFirst("ai_speed") < 0 || isLoadedSave != loaded;
}

double savedAt = -1;
bool test_save(double elapsed) {
	if(skip(false) || (savedAt >= 0 && elapsed > savedAt + 5.0))
		return true;
	if(savedAt >= 0 || elapsed < 2.0)
		return false;
	check("new game");
	// The player can switch it off
	ai_full_speed.value = 0.0;
	testCheck(decisions(2.5) < decisions(0.25), "switched off: fewer decisions at speed 10");
	testFocusCamera(playerEmpire.Homeworld); // scripts/client/test_save.as saves the game now
	savedAt = elapsed;
	return false;
}

bool test_loaded(double elapsed) {
	if(testFilter.findFirst("ai_speed.loaded") >= 0 && !isLoadedSave) {
		testFail("the save of the first game is missing");
		return true;
	}
	if(skip(true))
		return true;
	if(elapsed < 2.0)
		return false;
	check("loaded save");
	return true;
}
