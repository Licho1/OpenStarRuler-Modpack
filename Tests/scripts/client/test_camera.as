// Client side of the test helpers: moves the galaxy camera to the object that a
// server test passed to testFocusCamera(). Only used by the test engine.
//
// Showcase tests (filter names "showcase", see tests/showcase.as) also select the
// focused object when the player owns it. For a planet, the station build menu
// opens next to it one second later. For a ship, the tooltip of its Auto-collect
// button is shown one second later (a tooltip box at the button, because the test
// does not move the mouse).
from tabs.tabbar import ActiveTab;
from tabs.GalaxyTab import GalaxyTab;
from obj_selection import selectObject;
import bool openStationBuildMenu(const vec3d& position) from "overlays.StationBuildMenu";
import bool canOpenStationBuildMenu() from "overlays.StationBuildMenu";
from obj_selection import get_selectedObject;
import elements.GuiContextMenu;
import elements.IGuiElement;
import elements.BaseGuiElement;
import elements.GuiSkinElement;
import elements.GuiMarkupText;
from overlays.ShipInfoBar import AutoCollectAction;
from targeting.TowTarget import TowToAction, targetTow;
from targeting.targeting import cancelTargeting, isTargeting;
from gui import getGuiFocus, getRootGuiElement;
from obj_selection import clearSelection;
from overlays.ContextMenu import openContextMenu;
from tabs.tabbar import newTab, switchToTab, findTab;
import tabs.Tab;
from test_build_menu import startBuildMenuTest, isBuildMenuView;
import tow_territory;
from test_right_click import startRightClickTest;
from test_grid_point import startGridPointTest;
from test_order_size import startOrderSizeTest, startOrderSizeShowcase;
from tabs.PlanetsTab import PlanetsTab, createPlanetsTab, PlanetModes;

Object@ menuPlanet;
GuiContextMenu@ shownMenu;
double menuAt = 0.0;
Object@ tipShip;
double tipAt = 0.0;
Object@ defensePlanet;
double defenseAt = 0.0;
GuiSkinElement@ shownTip;

Object@ forbiddenObj;
double forbiddenAt = 0.0;

Object@ towObj;
double towAt = 0.0;

// Finds a visible "Tow to..." button in the GUI tree
IGuiElement@ findTowTo(IGuiElement@ elem) {
	if(elem is null || !elem.visible)
		return null;
	if(cast<TowToAction>(elem) !is null)
		return elem;
	for(uint i = 0, cnt = elem.childCount; i < cnt; ++i) {
		IGuiElement@ found = findTowTo(elem.getChild(i));
		if(found !is null)
			return found;
	}
	return null;
}

// Finds the visible Auto-collect button of the ship info bar in the GUI tree
IGuiElement@ findAutoCollect(IGuiElement@ elem) {
	if(elem is null || !elem.visible)
		return null;
	if(cast<AutoCollectAction>(elem) !is null)
		return elem;
	for(uint i = 0, cnt = elem.childCount; i < cnt; ++i) {
		IGuiElement@ found = findAutoCollect(elem.getChild(i));
		if(found !is null)
			return found;
	}
	return null;
}

void showButtonTooltip() {
	IGuiElement@ btn = findAutoCollect(getRootGuiElement());
	if(btn is null) {
		testLog("showcase: Auto-collect button not found");
		return;
	}
	// Same look as the button's tooltip: SS_Tooltip background, width 400, 10 padding
	@shownTip = GuiSkinElement(null, recti_area(vec2i(), vec2i(400, 100)), SS_Tooltip);
	GuiMarkupText txt(shownTip, recti_area(vec2i(10, 10), vec2i(380, 20)), locale::TT_TOW_AUTO_COLLECT);
	recti bpos = btn.absolutePosition;
	int height = txt.size.height + 20;
	shownTip.size = vec2i(400, height);
	shownTip.position = vec2i(bpos.topLeft.x, bpos.topLeft.y - height - 6);
}

void tick(double time) {
	if(!isTestRun)
		return;

	if(menuPlanet !is null && gameTime >= menuAt) {
		vec3d pos = menuPlanet.position + vec3d(menuPlanet.radius * 4.0, 0, 0);
		if(openStationBuildMenu(pos)) {
			// The menu opens at the mouse, which is at 0,0 here; put it next to the planet
			GuiContextMenu@ menu = cast<GuiContextMenu>(getGuiFocus());
			if(menu !is null) {
				menu.origin = vec2i(screenSize.x / 2 + 90, screenSize.y / 2 - 120);
				menu.list.position = menu.origin;
				@shownMenu = menu;
			}
		}
		else
			testLog("showcase: station build menu did not open, selected=" + (selectedObject is null ? "none" : selectedObject.name)
				+ " canOpen=" + canOpenStationBuildMenu() + " construction=" + menuPlanet.hasConstruction + " orbitals=" + menuPlanet.canBuildOrbitals);
		@menuPlanet = null;
	}

	// Right-click menu of an own planet while the planet is not selected
	// (tests/defense_menu.as): it must offer "Start using defense"
	if(defensePlanet !is null && gameTime >= defenseAt) {
		clearSelection();
		if(openContextMenu(defensePlanet)) {
			GuiContextMenu@ menu = cast<GuiContextMenu>(getGuiFocus());
			if(menu !is null) {
				menu.origin = vec2i(screenSize.x / 2 + 90, screenSize.y / 2 - 120);
				menu.list.position = menu.origin;
				@shownMenu = menu;
				string want = format(locale::DEFENSE_ON_OPTION, defensePlanet.name);
				bool found = false;
				for(uint i = 0, cnt = menu.list.itemCount; i < cnt; ++i) {
					if(menu.list.getItem(i) == want)
						found = true;
				}
				testCheck(found, "context menu of an unselected own planet has '" + want + "'");
			}
			else
				testFail("context menu of the planet has no focus");
		}
		else
			testFail("context menu of the planet did not open");
		@defensePlanet = null;
	}

	// Right-click menu of an artifact in the system of another empire (tests/tow_territory.as):
	// one line says why it cannot be towed
	if(forbiddenObj !is null && gameTime >= forbiddenAt) {
		clearSelection();
		Empire@ blocker = getTowBlocker(playerEmpire, forbiddenObj);
		GuiContextMenu@ menu;
		if(openContextMenu(forbiddenObj))
			@menu = cast<GuiContextMenu>(getGuiFocus());
		if(blocker is null || menu is null)
			testFail("no owner of the artifact (" + (blocker is null) + ") or no menu (" + (menu is null) + ")");
		else {
			menu.origin = vec2i(screenSize.x / 2 + 40, screenSize.y / 2 - 60);
			menu.list.position = menu.origin;
			@shownMenu = menu;
			bool found = false, offered = false;
			for(uint i = 0, cnt = menu.list.itemCount; i < cnt; ++i) {
				string text = menu.list.getItem(i);
				if(text == format(locale::TOW_FORBIDDEN, blocker.name))
					found = true;
				if(text.startswith("Tow "))
					offered = true;
			}
			testCheck(found, "the menu says that the artifact belongs to " + blocker.name);
			testCheck(!offered, "the menu does not offer a tow");
		}
		@forbiddenObj = null;
	}

	// Selected artifact or asteroid (tests/tow_button.as): the info bar has "Tow to..."
	if(towObj !is null && gameTime >= towAt) {
		testCheck(findTowTo(getRootGuiElement()) !is null, "info bar of the selected " + towObj.name + " has the Tow to... button");
		@towObj = null;
	}

	if(tipShip !is null && gameTime >= tipAt) {
		showButtonTooltip();
		@tipShip = null;
	}

	// test_save.as uses the request
	if(testFilter.findFirst("autoexplore_save") >= 0 || testFilter.findFirst("ai_last_seen") >= 0 || testFilter.findFirst("ai_planned_defences") >= 0
			|| testFilter.findFirst("ai_speed") >= 0)
		return;

	double distance = 0;
	Object@ obj = testTakeCameraFocus(distance);
	if(obj is null)
		return;
	// Close the menu of an earlier showcase
	if(shownMenu !is null) {
		shownMenu.remove();
		@shownMenu = null;
	}
	if(shownTip !is null) {
		shownTip.remove();
		@shownTip = null;
	}
	GalaxyTab@ tab = cast<GalaxyTab>(ActiveTab);
	if(tab is null) {
		testLog("camera: the active tab is not a galaxy tab");
		return;
	}
	tab.zoomTo(obj);
	if(distance > 0 && tab.cam.distance > 0)
		tab.cam.camera.zoom(distance / tab.cam.distance);

	// Build menus and energy display (tests/build_menu.as)
	if(testFilter.findFirst("build_menu") >= 0 && isBuildMenuView(distance)) {
		startBuildMenuTest(obj, distance);
		return;
	}

	// Workshop picture of the size dialog (tests/showcase_order_size.as)
	if(testFilter.findFirst("showcase_order_size") >= 0) {
		startOrderSizeShowcase(obj);
		return;
	}

	// Build list and size dialog (tests/order_ship_size.as)
	if(testFilter.findFirst("order_ship_size") >= 0) {
		startOrderSizeTest(obj);
		return;
	}

	// Targets of right-clicks (tests/right_click.as)
	if(testFilter.findFirst("right_click") >= 0) {
		startRightClickTest(obj, distance);
		return;
	}

	// Point under the cursor (tests/grid_point.as)
	if(testFilter.findFirst("grid_point") >= 0) {
		startGridPointTest(obj, distance);
		return;
	}

	// Planets tab in production mode (tests/planets_tab.as)
	if(testFilter.findFirst("planets_tab") >= 0) {
		PlanetsTab@ ptab = cast<PlanetsTab>(findTab(TC_Planets));
		if(ptab is null) {
			@ptab = cast<PlanetsTab>(createPlanetsTab());
			newTab(ptab);
		}
		switchToTab(ptab);
		ptab.switchMode(PM_PRODUCTION);
		return;
	}

	// Lines of a tow (tests/tow_autocollect.as); distance 1501: while the drop point is picked
	if(testFilter.findFirst("tow_autocollect") >= 0) {
		cancelTargeting();
		selectObject(obj);
		if(distance == 1501.0) {
			targetTow(obj);
			testCheck(isTargeting(), "picking a drop point has started");
		}
		return;
	}

	if(testFilter.findFirst("tow_territory") >= 0 && obj.isArtifact) {
		@forbiddenObj = obj;
		forbiddenAt = gameTime + 0.5;
		return;
	}

	if(testFilter.findFirst("tow_button") >= 0 && (obj.isArtifact || obj.isAsteroid)) {
		selectObject(obj);
		@towObj = obj;
		towAt = gameTime + 1.0;
	}
	else if(testFilter.findFirst("defense_menu") >= 0 && obj.isPlanet && obj.owner is playerEmpire) {
		@defensePlanet = obj;
		defenseAt = gameTime + 0.5;
	}
	else if(testFilter.findFirst("showcase") >= 0 && obj.owner is playerEmpire) {
		selectObject(obj);
		if(obj.isPlanet) {
			@menuPlanet = obj;
			menuAt = gameTime + 1.0;
		}
		else if(obj.isShip) {
			@tipShip = obj;
			tipAt = gameTime + 1.0;
		}
	}
}
