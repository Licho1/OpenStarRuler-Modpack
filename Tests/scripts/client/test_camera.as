// Client side of the test helpers: moves the galaxy camera to the object that a
// server test passed to testFocusCamera(). Only used by the test engine.
from tabs.tabbar import ActiveTab;
from tabs.GalaxyTab import GalaxyTab;

void tick(double time) {
	if(!isTestRun)
		return;
	double distance = 0;
	Object@ obj = testTakeCameraFocus(distance);
	if(obj is null)
		return;
	GalaxyTab@ tab = cast<GalaxyTab>(ActiveTab);
	if(tab is null) {
		testLog("camera: the active tab is not a galaxy tab");
		return;
	}
	tab.zoomTo(obj);
	if(distance > 0 && tab.cam.distance > 0)
		tab.cam.camera.zoom(distance / tab.cam.distance);
}
