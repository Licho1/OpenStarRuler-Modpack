// Flagship orders in another size (util.design_resize, Construction.buildFlagshipSized).
// Run it with: .\tools\run-tests.ps1 -Filter "order_ship_size.*"
// The GUI part (build list icon, dialog) is in Tests/scripts/client/test_order_size.as
// and only runs when the filter names "order_ship_size".
import util.design_export;
import util.design_resize;
import design_settings;
import resources;

const int BUDGET = 1000000;

Planet@ getShipyard() {
	if(playerEmpire.planetCount == 0)
		return null;
	Planet@ home = playerEmpire.planetList[0];
	return home !is null && home.canBuildShips ? home : null;
}

//Hides the test designs, so that later tests do not find them
void retireTestDesigns() {
	for(uint i = 0, cnt = playerEmpire.designCount; i < cnt; ++i) {
		const Design@ design = playerEmpire.designs[i];
		if(design !is null && design.name.startswith("Resize "))
			design.setObsolete(true);
	}
}

void clearQueue(Object& yard) {
	while(yard.constructionCount != 0)
		yard.cancelConstruction(yard.constructionID[0]);
}

//Orders the design and returns what the shipyard will build, or null when it refused
const Design@ order(Object& yard, const Design@ design, int size) {
	clearQueue(yard);
	yard.buildFlagshipSized(design, size);
	return yard.constructionDesign;
}

//Adds a copy of a default design with its own name
const Design@ addCopy(const string& source, const string& name, int size = 0) {
	const Design@ orig = playerEmpire.getDesign(source);
	DesignDescriptor desc;
	resizeDesign(orig, size == 0 ? int(orig.size) : size, desc);
	desc.name = name;
	const Design@ copy = makeDesign(desc);
	testCheck(playerEmpire.addDesign(orig.cls, copy), "design " + name + " added");
	return copy;
}

//Saves the layout of another design over this one, like the design editor does
const Design@ editDesign(const Design@ design, const string& layoutFrom) {
	DesignDescriptor desc;
	describeDesign(playerEmpire.getDesign(layoutFrom), desc);
	desc.name = design.name;
	const Design@ edited = makeDesign(desc);
	testCheck(playerEmpire.changeDesign(design, edited, design.cls), "design " + design.name + " edited");
	return edited;
}

bool isListed(const Design@ design) {
	for(uint i = 0, cnt = design.cls.designCount; i < cnt; ++i) {
		const Design@ other = design.cls.designs[i];
		if(other is design)
			return !other.obsolete;
	}
	return false;
}

bool test_variant_lifecycle(double elapsed) {
	Planet@ yard = getShipyard();
	if(yard is null) {
		if(elapsed > 30.0) {
			testFail("no planet that can build ships");
			return true;
		}
		return false;
	}
	playerEmpire.modTotalBudget(+BUDGET, MoT_Misc);

	const Design@ source = addCopy("Battleship", "Resize A");
	const Design@ small = order(yard, source, 100);
	testCheck(small !is null, "order of size 100 is queued");
	if(small is null)
		return true;
	testCheck(small.size == 100 && small.name == "Resize A (100)", "variant is " + small.name + " size " + small.size);
	testCheck(small.obsolete && isListed(source), "variant is hidden, the design is still listed");
	testCheck(getDesignTitle(small) == "Resize A (100)" && getDesignTitle(source) == "Resize A (200)",
		"titles name the size once: " + getDesignTitle(small) + ", " + getDesignTitle(source));
	testCheck(getBuildCost(small) < getBuildCost(source), "smaller ship costs less");

	uint count = playerEmpire.designCount;
	testCheck(order(yard, source, 100) is small, "second order uses the same variant");
	testCheck(order(yard, source, 200) is source, "order of the original size uses the design itself");
	testCheck(playerEmpire.designCount == count, "no new design for repeated orders");

	const Design@ big = order(yard, source, 1000);
	testCheck(big !is null && big.size == 1000 && big !is small, "bigger size gets its own variant");

	//Only the size of the design changes: the variant stays the same
	DesignDescriptor desc;
	resizeDesign(source, 300, desc);
	const Design@ resized = makeDesign(desc);
	testCheck(playerEmpire.changeDesign(source, resized, source.cls), "design resized to 300");
	testCheck(order(yard, source, 100) is small, "a new size of the design does not change the variant");
	testCheck(order(yard, source, 300) is resized, "an order that still has the old version uses the current one");

	//The layout changes: the next order updates the variant
	const Design@ edited = editDesign(resized, "Dreadnaught");
	const Design@ updated = order(yard, source, 100);
	testCheck(updated !is null && updated !is small, "edited design gives a new version of the variant");
	if(updated !is null) {
		testCheck(updated.name == "Resize A (100)" && updated.obsolete, "new version is " + updated.name + ", hidden");
		testCheck(small.newest() is updated, "ships of the old variant can be retrofitted to the new one");
		testCheck(updated.subsystemCount == edited.subsystemCount, "new version has the new layout");
		testCheck(order(yard, edited, 100) is updated, "next order uses the new version again");
	}

	//Retired design: the variants stay hidden, and the queue keeps the order
	edited.setObsolete(true);
	testCheck(!isListed(edited) && !isListed(updated), "retired design and its variants are not listed");
	testCheck(yard.constructionCount == 1, "order of a design that is retired later stays in the queue");

	clearQueue(yard);
	retireTestDesigns();
	playerEmpire.modTotalBudget(-BUDGET, MoT_Misc);
	return true;
}

bool test_player_design_with_variant_name(double elapsed) {
	Planet@ yard = getShipyard();
	if(yard is null)
		return elapsed > 30.0;
	playerEmpire.modTotalBudget(+BUDGET, MoT_Misc);

	const Design@ source = addCopy("Battleship", "Resize B");
	const Design@ own = addCopy("Dreadnaught", "Resize B (100)", 100);
	const Design@ sized = order(yard, source, 100);
	testCheck(sized !is null && sized !is own, "the player's own design is not ordered by mistake");
	testCheck(playerEmpire.getDesign("Resize B (100)") is own && isListed(own) && own.newer is null,
		"the player's own design is not changed");
	if(sized !is null) {
		testCheck(sized.name.startswith("Resize B (100) "), "variant has another name: " + sized.name);
		testCheck(order(yard, source, 100) is sized, "second order finds the variant with the other name");
	}

	//Order of a variant in yet another size does not stack the sizes in the name
	if(sized !is null) {
		const Design@ first = order(yard, source, 150);
		const Design@ second = order(yard, first, 160);
		testCheck(second !is null && second.name == "Resize B (160)", "size of a variant is replaced: " + (second is null ? "null" : second.name));
	}

	clearQueue(yard);
	retireTestDesigns();
	playerEmpire.modTotalBudget(-BUDGET, MoT_Misc);
	return true;
}

bool test_refused_orders(double elapsed) {
	Planet@ yard = getShipyard();
	if(yard is null)
		return elapsed > 30.0;
	playerEmpire.modTotalBudget(+BUDGET, MoT_Misc);

	const Design@ source = addCopy("Battleship", "Resize C");
	uint count = playerEmpire.designCount;
	array<int> sizes = {-100, 0, 1, 15, MAX_ORDER_SIZE + 1, 0x7fffffff};
	for(uint i = 0; i < sizes.length; ++i)
		testCheck(order(yard, source, sizes[i]) is null, "size " + sizes[i] + " is refused");
	testCheck(order(yard, playerEmpire.getDesign("Gunship"), 20) is null, "support ship is refused");
	testCheck(order(yard, playerEmpire.getDesign("Defense Platform"), 300) is null, "station is refused");
	testCheck(order(yard, null, 100) is null, "missing design is refused");
	for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
		Empire@ other = getEmpire(i);
		if(other is playerEmpire || !other.major || other.designCount == 0)
			continue;
		uint otherCount = other.designCount;
		const Design@ foreign;
		for(uint n = 0; n < otherCount && foreign is null; ++n) {
			if(canOrderInSize(other.designs[n]))
				@foreign = other.designs[n];
		}
		if(foreign is null)
			continue;
		testCheck(order(yard, foreign, int(foreign.size) * 2) is null, "design of another empire is refused");
		break;
	}
	testCheck(playerEmpire.designCount == count, "refused orders create no design");

	const Design@ smallest = order(yard, source, 16);
	testCheck(smallest !is null && smallest.size == 16, "smallest flagship size 16 is accepted");
	clearQueue(yard);
	retireTestDesigns();
	playerEmpire.modTotalBudget(-BUDGET, MoT_Misc);
	return true;
}

//Every default flagship in many sizes: the order succeeds exactly when the design is valid
bool test_all_default_designs(double elapsed) {
	Planet@ yard = getShipyard();
	if(yard is null)
		return elapsed > 30.0;
	playerEmpire.modTotalBudget(+BUDGET * 10, MoT_Misc);
	array<string> names = {"Battleship", "Dreadnaught", "Heavy Carrier", "Scout", "Tractor", "Miner"};
	array<int> sizes = {16, 33, 128, 777, 3000};
	for(uint i = 0; i < names.length; ++i) {
		const Design@ source = playerEmpire.getDesign(names[i]);
		if(source is null)
			continue;
		for(uint n = 0; n < sizes.length; ++n) {
			bool valid = !makeSizedDesign(source, sizes[n], "check").hasFatalErrors();
			const Design@ sized = order(yard, source, sizes[n]);
			testCheck((sized !is null) == valid, names[i] + " size " + sizes[n] + (valid ? " is built" : " is refused"));
			if(sized !is null)
				testCheck(int(sized.size) == sizes[n], names[i] + " has size " + sized.size);
		}
	}
	clearQueue(yard);
	retireTestDesigns();
	playerEmpire.modTotalBudget(-BUDGET * 10, MoT_Misc);
	return true;
}

class BuildRun {
	uint phase = 0;
	const Design@ ship;
};
BuildRun run;

Ship@ findFleet(const Design@ design) {
	for(uint i = 0, cnt = playerEmpire.fleetCount; i < cnt; ++i) {
		Ship@ ship = cast<Ship>(playerEmpire.fleets[i]);
		if(ship !is null && ship.blueprint.design !is null && ship.blueprint.design.base() is design.base())
			return ship;
	}
	return null;
}

//The shipyard finishes a resized ship, and a fully paid dry dock too
bool test_builds_ship_and_dry_dock(double elapsed) {
	Planet@ yard = getShipyard();
	if(yard is null)
		return elapsed > 30.0;
	if(run.phase == 0) {
		playerEmpire.modTotalBudget(+BUDGET, MoT_Misc);
		yard.modLaborIncome(+10.0);
		const Design@ source = addCopy("Battleship", "Resize D");
		@run.ship = order(yard, source, 64);
		if(run.ship is null) {
			testFail("order of size 64 is not queued");
			return true;
		}
		gameSpeed = 5.0;
		run.phase = 1;
	}
	else if(run.phase == 1) {
		Ship@ ship = findFleet(run.ship);
		if(ship !is null) {
			testCheck(ship.blueprint.design.size == 64, "built ship has size " + ship.blueprint.design.size);
			//The budget of the first phase is gone when a new budget cycle started
			playerEmpire.addBonusBudget(BUDGET);
			yard.buildDryDockSized(playerEmpire.getDesign("Resize D"), 90, 1.0f);
			run.phase = 2;
		}
	}
	else {
		const Design@ design = playerEmpire.getDesign("Resize D (90)");
		Ship@ ship = design is null ? null : findFleet(design);
		if(ship !is null) {
			testCheck(ship.blueprint.design.size == 90, "dry dock built size " + ship.blueprint.design.size);
			testCheck(design.obsolete, "dry dock design is hidden");
			run.phase = 3;
		}
	}
	if(run.phase < 3 && elapsed < 200.0)
		return false;
	testCheck(run.phase == 3, "ship and dry dock done, phase " + run.phase);
	gameSpeed = 1.0;
	clearQueue(yard);
	retireTestDesigns();
	yard.modLaborIncome(-10.0);
	playerEmpire.modTotalBudget(-BUDGET, MoT_Misc);
	return true;
}

uint guiStep = 0;
double guiStepAt = 0.0;
const array<string> GUI_SHOTS = {"order_size_list", "order_size_tooltip", "order_size_dialog", "order_size_too_small",
	"order_size_after_order", "order_size_drydock_menu", "order_size_drydock_dialog"};

//Build list and dialog. The client opens them at fixed times after the camera focus.
bool test_gui(double elapsed) {
	if(testFilter.findFirst("order_ship_size") < 0)
		return true;
	Planet@ yard = getShipyard();
	if(yard is null)
		return elapsed > 30.0;
	if(guiStep == 0) {
		clearQueue(yard);
		playerEmpire.modTotalBudget(+5000, MoT_Misc);
		testFocusCamera(yard, yard.radius * 8.0);
		guiStepAt = elapsed;
		guiStep = 1;
		return false;
	}
	//Client actions are at 2, 4, 6, ... seconds; pictures one second later
	if(guiStep <= GUI_SHOTS.length) {
		if(elapsed - guiStepAt >= 1.0 + 2.0 * guiStep) {
			testScreenshot(GUI_SHOTS[guiStep - 1]);
			guiStep += 1;
		}
		return false;
	}
	if(elapsed - guiStepAt < 19.0)
		return false;
	const Design@ design = yard.constructionDesign;
	testCheck(yard.constructionCount == 2, "dialogs put two orders in the queue, not " + yard.constructionCount);
	testCheck(design !is null && design.size == 120, "dialog ordered size " + (design is null ? 0.0 : design.size));
	const Design@ docked = playerEmpire.getDesign("Battleship (240)");
	testCheck(docked !is null && docked.obsolete, "dry dock menu ordered a hidden variant of size 240");
	testCheck(yard.constructionCount == 2 && yard.constructionName[1] == format(locale::BUILD_DRY_DOCK, "-"),
		"second order is the dry dock, not " + (yard.constructionCount > 1 ? yard.constructionName[1] : "missing"));
	clearQueue(yard);
	retireTestDesigns();
	playerEmpire.modTotalBudget(-5000, MoT_Misc);
	return true;
}
