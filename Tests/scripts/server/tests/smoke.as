// Basic checks that a new game starts correctly.
// Test functions: "void test_x()" runs once, "bool test_x(double elapsed)"
// runs every frame until it returns true. See tools/run-tests.ps1.
import systems;

void test_galaxy_generated() {
	testCheck(systemCount > 0, "galaxy has systems, count=" + systemCount);
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		SystemDesc@ sys = getSystem(i);
		testCheck(sys !is null && sys.object !is null, "system " + i + " has a region object");
	}
}

void test_empires_exist() {
	testCheck(playerEmpire !is null && playerEmpire.valid, "player empire exists");
	uint major = 0;
	for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
		if(getEmpire(i).major)
			++major;
	}
	testCheck(major >= 2, "at least two major empires, count=" + major);
}

bool test_player_has_homeworld(double elapsed) {
	// The empire's planet list fills in after the first ticks
	if(playerEmpire.planetCount == 0 && elapsed < 5.0)
		return false;
	testCheck(playerEmpire.planetCount > 0, "player owns a planet");
	return true;
}
