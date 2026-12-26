// GUI part of tests/grid_point.as: the point of the galaxy plane under a screen position, with
// different zooms and rotations of the camera. The middle column of the screen matters most: there
// the view rays are parallel to the grid of the engine while the camera is not rotated.
// The server test gives the view in the fraction of the camera distance (400.02 = view 2).
// When a view is finished, the game speed is set to CLIENT_DONE; the server test waits for that.
from input import activeCamera, mouseToGrid;
from navigation.elevation import getElevation;
from obj_selection import selectObject;
from overlays.StationBuildMenu import StationBuildOption;
from right_click_target import rightClick, findDirectObject;
from targeting.MoveTarget import targetMovement;
from targeting.TowTarget import targetTow;
import targeting.targeting;
import elements.GuiContextMenu;
import tractor_tow;
from gui import getGuiFocus, setGuiAbsorb;

const double CLIENT_DONE = 1.01;

const int VIEW_POINTS = 1;
const int VIEW_MOVE = 2;
const int VIEW_TOW = 3;
const int VIEW_BUILD = 4;

//Camera distances and rotations of the views, all combinations are used
const array<double> DISTANCES = {250.0, 900.0, 3000.0, 15000.0};
const array<double> ANGLES = {0.0, 0.6, 1.5707963267948966, 3.1415926535897931};

Object@ viewed;
int view = 0;
uint shot = 0;
bool clicked = false;
double viewAt = 0;
double turnedBy = 0;
vec3d expected;
double allowed = 0;
//Largest distance from the middle of the points of the next pixels, 1 = two pixels
double worst = 0;

void startGridPointTest(Object@ obj, double distance) {
	cancelTargeting();
	@viewed = obj;
	view = int((distance - floor(distance)) * 100.0 + 0.5);
	shot = 0;
	clicked = false;
	viewAt = gameTime + 2.0;
}

vec2i screenOf(const vec3d& pos) {
	return activeCamera.camera.screenPos(pos);
}

void setCamera(double distance, double angle) {
	activeCamera.zoomTo(viewed);
	activeCamera.camera.zoom(distance / activeCamera.distance);
	activeCamera.camera.abs_yaw(angle - turnedBy);
	activeCamera.camera.snap();
	turnedBy = angle;
}

string describeCamera(uint index) {
	return "distance " + int(activeCamera.distance) + ", turned by " + ANGLES[index % ANGLES.length];
}

//The point must be on the plane, under this pixel and between the points of the next pixels
bool checkPoint(const vec2i& pos, const vec3d& point, const string& where) {
	vec3d left = mouseToGrid(pos - vec2i(1, 0)), right = mouseToGrid(pos + vec2i(1, 0));
	vec2i back = screenOf(point);
	double height = point.y - getElevation(point.x, point.z);
	double gap = point.distanceTo((left + right) * 0.5);
	bool good = abs(height) < 1.0 && abs(back.x - pos.x) <= 2 && abs(back.y - pos.y) <= 2 && gap <= left.distanceTo(right);
	testCheck(good, "the point at pixel " + pos.x + "," + pos.y + " (" + where + ") is under the cursor: height above the plane "
		+ height + ", pixel of the point " + back.x + "," + back.y + ", distance from the points of the next pixels " + gap);
	worst = max(worst, gap / max(left.distanceTo(right), 0.0001));
	return good;
}

void checkPoints() {
	uint checked = 0, wrong = 0;
	for(uint d = 0; d < DISTANCES.length; ++d) {
		for(uint a = 0; a < ANGLES.length; ++a) {
			setCamera(DISTANCES[d], ANGLES[a]);
			for(uint row = 2; row <= 9; ++row) {
				int y = screenSize.height * row / 10;
				array<int> columns = {screenSize.width / 2 - 1, screenSize.width / 2, screenSize.width / 2 + 1, screenSize.width / 4};
				for(uint c = 0; c < columns.length; ++c) {
					vec2i pos(columns[c], y);
					++checked;
					if(!checkPoint(pos, mouseToGrid(pos), describeCamera(a)))
						++wrong;
				}
			}
		}
	}
	testLog("wrong points: " + wrong + " of " + checked + ", largest error " + worst * 2.0 + " pixels");
}

//Moves the mouse of a targeting mode to the pixel and clicks
void clickTarget(const vec2i& pos) {
	showTargeting();
	testCheck(mode !is null && mode.hover(pos), "the targeting mode accepts the point");
	targetingClick();
}

//Whether a tow order drops its cargo exactly at the point. Near a planet or the orbit of one, the
//order moves the drop point onto that orbit (server/orders/tow_spots.as).
bool isFreeDrop(const vec3d& point) {
	Region@ reg = getRegion(point);
	if(reg is null)
		return true;
	double dist = flat(point - reg.position).length;
	for(uint i = 0, cnt = reg.planetCount; i < cnt; ++i) {
		Planet@ pl = reg.planets[i];
		if(pl is null)
			continue;
		if(abs(flat(pl.position - reg.position).length - dist) < pl.radius + 80.0)
			return false;
		if(flat(pl.position - point).length < pl.OrbitSize + 80.0)
			return false;
	}
	return true;
}

//Whether a right-click at the pixel opens the build menu for exactly this point: in the system of the
//selected planet, not on a planet, an asteroid or a station (they have their own menu), and not at
//the star, where the station goes beside it.
bool isFreeBuild(const vec2i& pos, const vec3d& point) {
	Region@ reg = getRegion(point);
	if(reg is null || reg !is viewed.region || findDirectObject(pos) !is null)
		return false;
	for(uint i = 0, cnt = reg.starCount; i < cnt; ++i) {
		if(flat(reg.stars[i].position - point).length < reg.stars[i].radius + 100.0)
			return false;
	}
	return true;
}

vec3d flat(const vec3d& v) {
	return vec3d(v.x, 0, v.z);
}

//One click with every combination of the first three distances and the rotations. Returns true at the end.
bool runClicks() {
	string where = describeCamera(shot);
	if(!clicked) {
		setCamera(DISTANCES[shot / ANGLES.length], ANGLES[shot % ANGLES.length]);
		where = describeCamera(shot);
		vec2i pos(screenSize.width / 2, 0);
		vec3d left, right;
		bool free = false;
		for(uint row = 0; row < 24 && !free; ++row) {
			//From 70% of the height down to 90%, then up from 70% to 40%
			pos.y = screenSize.height * (row < 10 ? 70 + int(row) * 2 : 70 - int(row - 9) * 2) / 100;
			left = mouseToGrid(pos - vec2i(1, 0));
			right = mouseToGrid(pos + vec2i(1, 0));
			expected = (left + right) * 0.5;
			free = view == VIEW_TOW ? isFreeDrop(expected) : view == VIEW_BUILD ? isFreeBuild(pos, expected) : true;
		}
		testCheck(free, "a free point for the click is in the middle column (" + where + ")");
		allowed = left.distanceTo(right);
		if(view == VIEW_BUILD) {
			selectObject(viewed);
			rightClick(pos, true);
			rightClick(pos, false);
			GuiContextMenu@ menu = cast<GuiContextMenu>(getGuiFocus());
			StationBuildOption@ opt;
			for(uint i = 0, cnt = menu is null ? 0 : menu.list.itemCount; i < cnt && opt is null; ++i)
				@opt = cast<StationBuildOption>(menu.list.getItemElement(i));
			testCheck(opt !is null, "the build menu opens at pixel " + pos.x + "," + pos.y + " (" + where + ")");
			if(opt !is null)
				checkTarget(opt.position, "the station", where);
			if(menu !is null)
				menu.remove();
			setGuiAbsorb(null);
			return ++shot >= ANGLES.length * 3;
		}
		if(view == VIEW_MOVE) {
			selectObject(viewed);
			targetMovement();
		}
		else {
			targetTow(viewed);
		}
		clickTarget(pos);
		clicked = true;
		//The order goes to the server
		viewAt = gameTime + 0.5;
		return false;
	}
	clicked = false;
	if(view == VIEW_MOVE) {
		checkTarget(viewed.finalMoveDestination, "the fleet", where);
	}
	else {
		vec3d dest;
		Object@ ship = findTowOf(playerEmpire, viewed, dest);
		testCheck(ship !is null, "a ship tows the asteroid (" + where + ")");
		if(ship !is null)
			checkTarget(dest, "the asteroid", where);
	}
	return ++shot >= ANGLES.length * 3;
}

void checkTarget(const vec3d& point, const string& what, const string& where) {
	//A tow order moves the drop point up or down into the plane of the system
	double gap = view == VIEW_TOW ? flat(point - expected).length : point.distanceTo(expected);
	testCheck(gap <= allowed + 0.1, what + " goes to the clicked point (" + where + "), wrong by " + gap
		+ ": " + toString(point.x, 1) + "," + toString(point.y, 1) + "," + toString(point.z, 1)
		+ " instead of " + toString(expected.x, 1) + "," + toString(expected.y, 1) + "," + toString(expected.z, 1));
}

void tick(double time) {
	if(!isTestRun || viewed is null || gameTime < viewAt)
		return;
	bool done = true;
	if(view == VIEW_POINTS)
		checkPoints();
	else
		done = runClicks();
	if(done) {
		setCamera(900.0, 0.0);
		@viewed = null;
		gameSpeed = CLIENT_DONE;
	}
}
