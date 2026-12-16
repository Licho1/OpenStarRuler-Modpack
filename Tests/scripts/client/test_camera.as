// Client side of the test helpers: moves the galaxy camera to the object that a
// server test passed to testFocusCamera(). Only used by the test engine.
//
// Showcase tests (filter names "showcase", see tests/showcase.as) also select the
// focused object when the player owns it. For a planet, the station build menu
// opens next to it one second later.
from tabs.tabbar import ActiveTab;
from tabs.GalaxyTab import GalaxyTab;
from obj_selection import selectObject;
import bool openStationBuildMenu(const vec3d& position) from "overlays.StationBuildMenu";
import bool canOpenStationBuildMenu() from "overlays.StationBuildMenu";
from obj_selection import get_selectedObject;
import elements.GuiContextMenu;
from gui import getGuiFocus;

Object@ menuPlanet;
GuiContextMenu@ shownMenu;
double menuAt = 0.0;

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

	double distance = 0;
	Object@ obj = testTakeCameraFocus(distance);
	if(obj is null)
		return;
	// Close the menu of an earlier showcase
	if(shownMenu !is null) {
		shownMenu.remove();
		@shownMenu = null;
	}
	GalaxyTab@ tab = cast<GalaxyTab>(ActiveTab);
	if(tab is null) {
		testLog("camera: the active tab is not a galaxy tab");
		return;
	}
	tab.zoomTo(obj);
	if(distance > 0 && tab.cam.distance > 0)
		tab.cam.camera.zoom(distance / tab.cam.distance);

	if(testFilter.findFirst("showcase") >= 0 && obj.owner is playerEmpire) {
		selectObject(obj);
		if(obj.isPlanet) {
			@menuPlanet = obj;
			menuAt = gameTime + 1.0;
		}
	}
}
