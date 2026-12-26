// GUI part of tests/grid_point.as: the point of the galaxy plane under a screen position, with
// different zooms and rotations of the camera. The middle column of the screen matters most: there
// the view rays are parallel to the grid of the engine while the camera is not rotated.
// The server test gives the view in the fraction of the camera distance (400.02 = view 2).
// When a view is finished, the game speed is set to CLIENT_DONE; the server test waits for that.
from input import activeCamera, mouseToGrid;
import systems;
from navigation.elevation import getElevation, getElevationIntersect, recalculateElevation, emap;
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
const int VIEW_SYSTEMS = 5;
const int VIEW_ROUNDED = 6;
const int VIEW_UNDER = 7;
const int VIEW_SKY = 8;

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

string num(double value) {
	return toString(value, 6);
}

string num(const vec3d& v) {
	return num(v.x) + "," + num(v.y) + "," + num(v.z);
}

//What the lookup of the plane works with, to find the cause of a wrong point
string describeLine(const line3dd& line, const vec3d& point) {
	vec3d hit;
	bool found = emap.getClosestPoint(line, hit);
	double top = -INFINITY, highest = -INFINITY;
	for(int x = 0; x < emap.gridResolution.x; ++x) {
		for(int y = 0; y < emap.gridResolution.y; ++y)
			top = max(top, emap.lookup(x, y));
	}
	for(uint i = 0, cnt = systemCount; i < cnt; ++i)
		highest = max(highest, getSystem(i).position.y);
	int x = int(floor((point.x - emap.gridStart.x) / emap.gridInterval.x));
	int y = int(floor((point.z - emap.gridStart.z) / emap.gridInterval.y));
	return " (engine lookup " + (found ? "finds " + num(hit) : "finds nothing") + ", point " + num(point) + ", line from " + num(line.start) + ", "
		+ num(line.start.y - getElevation(line.start.x, line.start.z)) + " above the plane, direction " + num(line.direction)
		+ ", grid cell " + x + "," + y + " with heights " + num(emap.lookup(x, y)) + " " + num(emap.lookup(x + 1, y)) + " " + num(emap.lookup(x, y + 1)) + " " + num(emap.lookup(x + 1, y + 1))
		+ ", highest point of the grid " + num(top) + ", highest system " + num(highest) + ", average " + num(emap.gridStart.y) + ")";
}

//Height of the system that is nearest to the place where the line meets this height
double getNearestHeight(const line3dd& line) {
	double best = INFINITY, height = -INFINITY;
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		vec3d pos = getSystem(i).position;
		double along = (pos.y - line.start.y) / line.direction.y;
		double dist = (line.start + line.direction * along).distanceTo(pos);
		if(along >= 0 && dist < best) {
			best = dist;
			height = pos.y;
		}
	}
	return height;
}

//The point must be on the plane. A line that starts under the plane can miss it, then the point is at
//the height of the nearest system.
double getHeightError(const line3dd& line, const vec3d& point) {
	double error = point.y - getElevation(point.x, point.z);
	if(abs(error) >= 1.0 && line.start.y < getElevation(line.start.x, line.start.z))
		error = point.y - getNearestHeight(line);
	return error;
}

//The point must be on the plane, under this pixel and between the points of the next pixels
bool checkPoint(const vec2i& pos, const vec3d& point, const string& where) {
	vec3d left = mouseToGrid(pos - vec2i(1, 0)), right = mouseToGrid(pos + vec2i(1, 0));
	vec2i back = screenOf(point);
	line3dd line = activeCamera.screenToRay(pos);
	double height = getHeightError(line, point);
	double gap = point.distanceTo((left + right) * 0.5);
	bool good = abs(height) < 1.0 && abs(back.x - pos.x) <= 2 && abs(back.y - pos.y) <= 2 && gap <= left.distanceTo(right);
	testCheck(good, "the point at pixel " + pos.x + "," + pos.y + " (" + where + ") is under the cursor: height above the plane "
		+ height + ", pixel of the point " + back.x + "," + back.y + ", distance from the points of the next pixels " + gap + (good ? "" : describeLine(line, point)));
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

uint lookups = 0;
uint misses = 0;
uint startsUnder = 0;
uint startsUnderFound = 0;

//How far the line is under the plane between its start and the point. The point must be the first
//place where the line meets the plane, not a slope far behind it.
double getDepth(const line3dd& line, const vec3d& point) {
	if(line.start.y < getElevation(line.start.x, line.start.z))
		return 0;
	double depth = 0;
	for(uint i = 1; i < 30; ++i) {
		vec3d at = line.start.interpolate(point, double(i) / 30.0);
		depth = max(depth, getElevation(at.x, at.z) - at.y);
	}
	return depth;
}

//The point of one line must be on the plane, or at the height of the nearest system
void checkLine(const line3dd& line, const vec3d& point, const string& where) {
	++lookups;
	if(line.start.y < getElevation(line.start.x, line.start.z)) {
		vec3d hit;
		++startsUnder;
		if(emap.getClosestPoint(line, hit))
			++startsUnderFound;
	}
	double error = getHeightError(line, point);
	double depth = getDepth(line, point);
	if(abs(error) < 1.0 && depth < 1.0)
		return;
	//All lines of a system can fail, so only the first ones are printed
	if(misses++ < 10)
		testFail("the point is on the plane (" + where + "): height above the plane " + num(error) + ", the line was under the plane before by " + num(depth) + describeLine(line, point));
}

//Pixels all over the screen, with the camera at this system
void checkSystem(uint index) {
	for(uint d = 0; d < DISTANCES.length; ++d) {
		for(uint a = 0; a < ANGLES.length; ++a) {
			setCamera(DISTANCES[d], ANGLES[a]);
			activeCamera.zoomTo(getSystem(index).position);
			activeCamera.camera.snap();
			for(uint row = 2; row <= 9; ++row) {
				for(uint column = 1; column <= 9; column += 2) {
					vec2i pos(screenSize.width * column / 10, screenSize.height * row / 10);
					checkLine(activeCamera.screenToRay(pos), mouseToGrid(pos), "system " + index + ", pixel " + pos.x + "," + pos.y + ", " + describeCamera(a));
				}
			}
		}
	}
}

void reportMisses() {
	testLog("wrong points: " + misses + " of " + lookups + ", lines that start under the plane: " + startsUnder + ", the engine finds a point for " + startsUnderFound);
	testCheck(lookups > 0 && misses == 0, "all points are right, wrong are " + misses + " of " + lookups);
	lookups = 0;
	misses = 0;
	startsUnder = 0;
	startsUnderFound = 0;
}

//The heights of the grid are floats. Gives the highest system a height with a float that is 0.0003
//higher. In a normal game it depends on the map whether the highest system has such a height.
void checkRoundedHeight() {
	uint index = 0;
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		if(getSystem(i).position.y > getSystem(index).position.y)
			index = i;
	}
	SystemDesc@ sys = getSystem(index);
	double height = sys.position.y;
	//Between 8192 and 16384 the floats are 0.00098 apart, and whole numbers are floats
	double whole = ceil(max(height, 9000.0));
	sys.position.y = whole - 0.0003;
	float rounded = sys.position.y;
	testCheck(double(rounded) - sys.position.y > 0.0002, "the float of the height is higher");
	recalculateElevation();
	//The camera can not go up to this height, so the lines are made here
	for(int x = -4; x <= 4; ++x) {
		for(int z = -4; z <= 4; ++z) {
			vec3d target = sys.position + vec3d(double(x), 0, double(z)) * sys.radius * 0.15;
			for(uint slope = 0; slope < 6; ++slope) {
				double angle = double(x * 9 + z) + double(slope);
				vec3d start = target + vec3d(cos(angle), 0.4 * double(slope + 1), sin(angle)) * 1000.0;
				line3dd line(start, start + (target - start) * 100.0);
				vec3d point;
				bool found = getElevationIntersect(line, point);
				checkLine(line, found ? point : vec3d(), "highest system " + index + ", slope " + slope);
			}
		}
	}
	sys.position.y = height;
	recalculateElevation();
	reportMisses();
}

//The camera is under the plane when it looks at a low system next to a high one
void checkUnderThePlane() {
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		vec3d start = getSystem(i).position - vec3d(0, 100.0, 0);
		for(uint a = 0; a < 8; ++a) {
			double angle = twopi * double(a) / 8.0 + 0.1;
			vec3d dir = vec3d(cos(angle), -2.0, sin(angle)).normalized();
			line3dd line(start, start + dir * 100000.0);
			vec3d point;
			bool found = getElevationIntersect(line, point);
			//The lowest system has no other system under it
			if(getNearestHeight(line) == -INFINITY)
				continue;
			checkLine(line, found ? point : vec3d(), "under system " + i);
		}
	}
	reportMisses();
}

//Lines that go up or level, and lines from above the plane that go down only a little. The result must
//be the one of the engine: when it finds nothing, there is no point.
void checkSky() {
	array<double> slopes = {1.0, 0.1, 0.001, 0.0, -0.0001, -0.01};
	uint nothing = 0;
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		for(uint s = 0; s < slopes.length; ++s) {
			for(uint a = 0; a < 8; ++a) {
				double angle = twopi * double(a) / 8.0 + 0.1;
				vec3d start = getSystem(i).position + vec3d(0, 100.0, 0);
				line3dd line(start, start + vec3d(cos(angle), slopes[s], sin(angle)).normalized() * 1000000.0);
				vec3d point, hit;
				bool found = getElevationIntersect(line, point);
				bool engineFound = emap.getClosestPoint(line, hit);
				if(!engineFound)
					++nothing;
				testCheck(found == engineFound && (!found || point.distanceTo(hit) < 0.001), "the point is the one of the engine (system " + i + ", slope " + slopes[s] + ", found " + found + describeLine(line, point));
			}
		}
	}
	testLog("lines without a point: " + nothing);
	testCheck(nothing > 0, "some lines go to the sky");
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

//Some systems in each frame. Returns true at the end.
bool checkNextSystems() {
	for(uint n = 0; n < 5 && shot < systemCount; ++n)
		checkSystem(shot++);
	if(shot < systemCount)
		return false;
	reportMisses();
	return true;
}

void tick(double time) {
	if(!isTestRun || viewed is null || gameTime < viewAt)
		return;
	bool done = true;
	if(view == VIEW_POINTS)
		checkPoints();
	else if(view == VIEW_SYSTEMS)
		done = checkNextSystems();
	else if(view == VIEW_ROUNDED)
		checkRoundedHeight();
	else if(view == VIEW_UNDER)
		checkUnderThePlane();
	else if(view == VIEW_SKY)
		checkSky();
	else
		done = runClicks();
	if(done) {
		setCamera(900.0, 0.0);
		@viewed = null;
		gameSpeed = CLIENT_DONE;
	}
}
