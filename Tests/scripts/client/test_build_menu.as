// GUI part of tests/build_menu.as: opens the real menus and panels and reads their text.
// The server test chooses the view with the distance that it passes to testFocusCamera().
import elements.GuiContextMenu;
import elements.IGuiElement;
import orbitals;
import orbital_energy;
import build_options;
import util.formatting;
from obj_selection import selectObject, clearSelection;
from overlays.StationBuildMenu import openStationBuildMenu;
from overlays.ContextMenu import openContextMenu;
from overlays.Construction import OrbitalTarget;
from overlays.OrbitalInfoBar import OrbitalInfoBar;
from overlays.OrbitalPopup import OrbitalPopup;
from gui import getGuiFocus, getRootGuiElement;

const double VIEW_ENGINE_OFFERED = 201.0;
const double VIEW_ENGINE_HIDDEN = 202.0;
const double VIEW_NO_MENU = 203.0;
const double VIEW_ENERGY = 204.0;
const double VIEW_BASE_OFFERED = 205.0;
const double VIEW_BASE_HIDDEN = 206.0;
const double VIEW_IN_DEBT = 207.0;

//Another test in the same run can also move the camera
bool isBuildMenuView(double distance) {
	return distance >= VIEW_ENGINE_OFFERED && distance <= VIEW_IN_DEBT && distance == floor(distance);
}

Object@ viewed;
double view = 0;
double viewAt = 0;
GuiContextMenu@ menu;
OrbitalPopup@ popup;

void startBuildMenuTest(Object@ obj, double distance) {
	if(menu !is null) {
		menu.remove();
		@menu = null;
	}
	if(popup !is null) {
		popup.remove();
		@popup = null;
	}
	@viewed = obj;
	view = distance;
	viewAt = gameTime + 1.0;
	selectObject(view == VIEW_ENERGY ? obj : playerEmpire.planetList[0]);
}

//The menu opens at the mouse, which is at 0,0 here; put it next to the object
void placeMenu() {
	@menu = cast<GuiContextMenu>(getGuiFocus());
	if(menu is null) {
		testFail("the menu has no focus");
		return;
	}
	menu.origin = vec2i(screenSize.x / 2 + 90, screenSize.y / 2 - 200);
	menu.list.position = menu.origin;
}

int findItem(const string& start) {
	for(uint i = 0, cnt = menu.list.itemCount; i < cnt; ++i) {
		if(menu.list.getItem(i).startswith(start))
			return i;
	}
	return -1;
}

OrbitalInfoBar@ findInfoBar(IGuiElement@ elem) {
	if(elem is null || !elem.visible)
		return null;
	auto@ bar = cast<OrbitalInfoBar>(elem);
	if(bar !is null)
		return bar;
	for(uint i = 0, cnt = elem.childCount; i < cnt; ++i) {
		@bar = findInfoBar(elem.getChild(i));
		if(bar !is null)
			return bar;
	}
	return null;
}

void checkStationMenu() {
	Object@ home = viewed;
	vec3d pos = home.position + vec3d(home.radius * 4.0, 0, 0);
	bool opened = openStationBuildMenu(pos);
	if(view == VIEW_NO_MENU) {
		testCheck(!opened, "without money the station menu does not open");
		if(opened)
			placeMenu();
		return;
	}
	testCheck(opened, "the station menu opens");
	if(!opened)
		return;
	placeMenu();
	if(menu is null)
		return;

	if(view == VIEW_IN_DEBT) {
		testCheck(playerEmpire.RemainingBudget == -1000, "the empire is in debt: " + playerEmpire.RemainingBudget);
		testCheck(findItem(getOrbitalModule("Shipyard").name) != -1, "the menu offers a shipyard to an empire in debt");
		return;
	}

	auto@ engine = getOrbitalModule("SolarOrbital");
	int index = findItem(engine.name);

	//The construction tab places the orbital with this target
	OrbitalTarget target(home, engine);
	bool valid = target.valid(pos);
	testCheck(valid == (view == VIEW_ENGINE_OFFERED), "the construction tab agrees with the menu");
	if(!valid)
		testCheck(target.desc(pos, false) == locale::OERR_LIMIT, "the construction tab gives the reason: " + target.desc(pos, false));
	if(view == VIEW_ENGINE_OFFERED) {
		testCheck(index != -1, "the menu offers " + engine.name);
		if(index != -1) {
			string rate = formatRate(getOrbitalEnergy(engine, home.region) * getEnergyFactor(playerEmpire));
			testLog("menu: " + menu.list.getItem(index));
			testCheck(menu.list.getItem(index).findFirst("+" + rate) != -1, "the menu shows the expected energy " + rate);
		}
	}
	else {
		testCheck(index == -1, "the menu does not offer a second " + engine.name);
		testCheck(findItem(getOrbitalModule("TradeOutpost").name) != -1, "the menu still offers other orbitals");
	}
}

void checkEnergy() {
	string rate = "+" + formatRate(getOrbitalEnergy(cast<Orbital>(viewed)) * getEnergyFactor(playerEmpire));
	auto@ bar = findInfoBar(getRootGuiElement());
	testCheck(bar !is null, "the info bar of the engine is open");
	if(bar !is null) {
		string text = bar.getModuleText(getOrbitalModule(cast<Orbital>(viewed).coreModule));
		testCheck(text.findFirst(rate) != -1, "the info bar shows " + rate + ": " + text);
	}

	@popup = OrbitalPopup(null);
	popup.set(viewed);
	popup.update();
	popup.objLinked = false;
	popup.position = vec2i(screenSize.x / 2 + 90, screenSize.y / 2 - 80);
	testCheck(popup.energy.visible && popup.energy.text == rate, "the popup shows " + rate + ": " + popup.energy.text);
}

void checkAsteroidMenu() {
	bool opened = openContextMenu(viewed);
	if(opened)
		placeMenu();
	bool found = false;
	if(menu !is null) {
		Asteroid@ roid = cast<Asteroid>(viewed);
		for(uint i = 0, cnt = roid.getAvailableCount(); i < cnt; ++i) {
			//The menu also has "Queue import of ...", so the name of the resource is not enough
			string name = format(locale::BUILD_ASTEROID, getResource(roid.getAvailable(i)).name);
			for(uint n = 0, ncnt = menu.list.itemCount; n < ncnt; ++n) {
				if(menu.list.getItem(n).findFirst(name) != -1)
					found = true;
			}
		}
	}
	string items;
	if(menu !is null) {
		for(uint n = 0, ncnt = menu.list.itemCount; n < ncnt; ++n)
			items += "[" + menu.list.getItem(n) + "] ";
	}
	testLog("asteroid menu: " + items + "queued: " + isMiningBaseQueued(playerEmpire, cast<Asteroid>(viewed))
			+ ", in the queue of the homeworld: " + playerEmpire.planetList[0].constructionCount);
	testCheck(found == (view == VIEW_BASE_OFFERED), view == VIEW_BASE_OFFERED
		? "the asteroid menu offers a mining base" : "a queued mining base hides the option");
}

void tick(double time) {
	if(!isTestRun || viewed is null || gameTime < viewAt)
		return;
	if(view == VIEW_ENERGY)
		checkEnergy();
	else if(viewed.isAsteroid)
		checkAsteroidMenu();
	else
		checkStationMenu();
	@viewed = null;
}
