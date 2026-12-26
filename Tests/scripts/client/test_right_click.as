// GUI part of tests/right_click.as: right-clicks at screen positions and reads the real menus.
// The clicks go to rightClick() of right_click_target.as with a position, the mouse is not moved.
// The server test gives the view in the fraction of the camera distance (400.02 = view 2).
// When a view is finished, the game speed is set to CLIENT_DONE; the server test waits for that.
import elements.GuiContextMenu;
import elements.GuiListbox;
import tabs.Tab;
import elements.IGuiElement;
import orbitals;
from input import activeCamera, mouseToGrid;
from obj_selection import selectObject, clearSelection, findHoverObject, selectedObject;
from overlays.StationBuildMenu import StationBuildOption;
from overlays.ContextMenu import Option;
from right_click_target import rightClick, findDirectObject, getRightClickMode, RightClickMode;
from targeting.targeting import isTargeting, cancelTargeting;
from gui import getGuiFocus, setGuiAbsorb;
import systems;

const double CLIENT_DONE = 1.01;

const int VIEW_SUPPORTS = 1;
const int VIEW_STAR = 2;
const int VIEW_PLANET = 3;
const int VIEW_ICON = 4;
const int VIEW_ASTEROID = 5;
const int VIEW_STATION = 6;
const int VIEW_NO_MONEY = 7;
const int VIEW_FLEET = 8;
const int VIEW_NOTHING = 9;
const int VIEW_SELF = 10;
const int VIEW_PLATFORM = 11;

Object@ viewed;
int view = 0;
int part = 0;
double viewAt = 0;
GuiContextMenu@ menu;

void startRightClickTest(Object@ obj, double distance) {
	closeMenu();
	cancelTargeting();
	@viewed = obj;
	view = int((distance - floor(distance)) * 100.0 + 0.5);
	part = 0;
	viewAt = gameTime + 2.0;
	selectObject(playerEmpire.planetList[0]);
}

void closeMenu() {
	if(menu !is null)
		menu.remove();
	@menu = null;
	setGuiAbsorb(null);
}

//The menu opens at the mouse, which is not at the clicked place here; put it there
GuiContextMenu@ takeMenu(const vec2i& pos) {
	GuiContextMenu@ found = cast<GuiContextMenu>(getGuiFocus());
	if(found is null || found.parent is null)
		return null;
	found.origin = pos;
	int y = min(pos.y, screenSize.y - found.list.size.height - 10);
	found.list.position = vec2i(pos.x + 12, y);
	return found;
}

//A full right-click; the menu that opened is in 'menu'
void click(const vec2i& pos) {
	closeMenu();
	testCheck(rightClick(pos, true), "the press is handled");
	testCheck(rightClick(pos, false), "the release is handled");
	@menu = takeMenu(pos);
}

string item(uint index) {
	return menu is null || index >= menu.list.itemCount ? "" : menu.list.getItem(index);
}

string describe() {
	if(menu is null)
		return "no menu";
	string text;
	for(uint i = 0, cnt = min(menu.list.itemCount, 5); i < cnt; ++i)
		text += "[" + item(i) + "] ";
	return text;
}

StationBuildOption@ getBuildOption(const string& name = "") {
	if(menu is null)
		return null;
	for(uint i = 0, cnt = menu.list.itemCount; i < cnt; ++i) {
		auto@ opt = cast<StationBuildOption>(menu.list.getItemElement(i));
		if(opt !is null && (name.length == 0 || opt.text.startswith(name)))
			return opt;
	}
	return null;
}

//Chooses an entry the same way as the list does after a mouse click
void choose(int index) {
	menu.list.selected = index;
	GuiEvent evt;
	evt.type = GUI_Changed;
	@evt.caller = menu.list;
	menu.onGuiEvent(evt);
}

vec2i screenOf(const vec3d& pos) {
	return activeCamera.camera.screenPos(pos);
}

bool onScreen(const vec2i& pos) {
	return pos.x > 20 && pos.y > 110 && pos.x < screenSize.x - 20 && pos.y < screenSize.y - 20;
}

string nameOf(Object@ obj) {
	return obj is null ? "nothing" : obj.name;
}

//Whether the body or the icon of another planet, asteroid, station or star is at this screen position
Object@ findCover(const vec2i& pos, Object@ ignore) {
	line3dd line = activeCamera.screenToRay(pos);
	array<Node@> nodes;
	nodeConeSelect(line, 0.05, nodes);
	for(uint i = 0, cnt = nodes.length; i < cnt; ++i) {
		Object@ obj = nodes[i].object;
		if(obj is null || obj is ignore || (!obj.isPlanet && !obj.isAsteroid && !obj.isOrbital && !obj.isStar))
			continue;
		//250 is the largest icon radius of an orbital, which its node does not know
		double radius = obj.isOrbital ? max(nodes[i].abs_scale, 250.0) : nodes[i].abs_scale;
		if(line.getClosestPoint(nodes[i].abs_position, true).distanceTo(nodes[i].abs_position) < radius * 1.05)
			return obj;
	}
	return null;
}

//Screen positions over support ships that the normal hover rule gives to a support ship
array<vec2i> findSupportPositions(Object& around, Empire@ owner, bool ofOwner) {
	array<vec2i> found;
	vec3d bound(300, 300, 300);
	array<Object@>@ objs = findInBox(around.position - bound, around.position + bound);
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		Object@ obj = objs[i];
		if(!obj.isShip || !obj.hasSupportAI || (obj.owner is owner) != ofOwner)
			continue;
		vec2i pos = screenOf(obj.node_position);
		Object@ hover = findHoverObject(pos, false);
		if(onScreen(pos) && hover !is null && hover.isShip && hover.hasSupportAI
				&& (hover.owner is owner) == ofOwner && findDirectObject(pos) is null)
			found.insertLast(pos);
	}
	return found;
}

void checkBuildMenu(const vec2i& pos, const string& where) {
	auto@ opt = getBuildOption();
	testCheck(opt !is null, "the build menu opens " + where + ": " + describe());
	if(opt is null)
		return;
	double gap = opt.position.distanceTo(mouseToGrid(pos));
	testCheck(gap < 0.01, "it builds exactly at the clicked point " + where + ", wrong by " + gap);
	//The points of the next pixels are independent of a wrong point at this pixel
	vec3d left = mouseToGrid(pos - vec2i(1, 0)), right = mouseToGrid(pos + vec2i(1, 0));
	gap = opt.position.distanceTo((left + right) * 0.5);
	testCheck(gap < left.distanceTo(right), "the point is between the points of the next pixels " + where + ", wrong by " + gap);
}

void checkObjectMenu(Object& obj, const string& what) {
	testCheck(menu !is null && getBuildOption() is null && item(0) == locale::BUILD_HERE,
		"the menu of " + what + " starts with Build here: " + describe());
	bool ofObject = false;
	for(uint i = 1, cnt = menu is null ? 0 : menu.list.itemCount; i < cnt; ++i) {
		auto@ opt = cast<Option>(menu.list.getItemElement(i));
		if(opt !is null && opt.clicked is obj)
			ofObject = true;
	}
	testLog(what + ": " + describe());
	testCheck(ofObject || menu is null || menu.list.itemCount == 1, "the other entries belong to " + what);
}

void checkBeside(Object& obj, const string& what) {
	@menu = takeMenu(screenOf(obj.node_position));
	auto@ opt = getBuildOption();
	testCheck(opt !is null, "Build here opens the build menu: " + describe());
	if(opt is null)
		return;
	double dist = opt.position.distanceTo(obj.position);
	testLog(what + ": radius " + obj.radius + ", build point at distance " + dist);
	testCheck(dist > obj.radius + 15.0 && dist < obj.radius + 110.0, "the point is just next to " + what);
}

//Returns true when the view is finished
bool runView() {
	vec2i center = screenOf(viewed.node_position);
	switch(view) {
		case VIEW_SUPPORTS: {
			testCheck(getRightClickMode() == RCM_Build, "the selected planet is a station builder");
			array<vec2i> spots = findSupportPositions(viewed, playerEmpire, true);
			testLog("support ships under the cursor: " + spots.length);
			testCheck(spots.length >= 3, "the normal rule catches the support ships");
			for(uint i = 0, cnt = spots.length; i < cnt; ++i) {
				click(spots[i]);
				checkBuildMenu(spots[i], "over a support ship");
			}
			//Just outside the body of the planet
			vec3d side = activeCamera.camera.right;
			vec2i pos = screenOf(viewed.node_position + side * viewed.radius * 1.15);
			testCheck(findDirectObject(pos) is null, "beside the planet is nothing, not " + nameOf(findDirectObject(pos)));
			click(pos);
			checkBuildMenu(pos, "just beside the planet");
			//The middle column of the screen, where the view rays are parallel to the grid of the engine
			pos = vec2i(screenSize.width / 2, screenSize.height / 3);
			click(pos);
			checkBuildMenu(pos, "in the middle column");
			//For the screenshot: the ship furthest to the right, so the menu does not cover the others
			vec2i shown = pos;
			for(uint i = 0, cnt = spots.length; i < cnt; ++i) {
				if(spots[i].x > shown.x)
					shown = spots[i];
			}
			click(shown);
			return true;
		}
		case VIEW_STAR: {
			Object@ hover = findHoverObject(center, false);
			//The star does not move, so this is the exact middle of the screen
			testCheck(hover is viewed, "the normal rule catches the star: " + nameOf(hover));
			click(center);
			auto@ opt = getBuildOption();
			testCheck(opt !is null, "the build menu opens on a star: " + describe());
			if(opt !is null) {
				double dist = opt.position.distanceTo(viewed.position);
				testLog("star radius " + viewed.radius + ", build point at distance " + dist);
				testCheck(dist > viewed.radius + 15.0 && dist < viewed.radius + 110.0, "the point is just next to the star, distance " + dist);
			}
			return true;
		}
		case VIEW_SELF:
		case VIEW_ASTEROID:
		case VIEW_STATION:
		case VIEW_PLATFORM:
		case VIEW_PLANET: {
			string what = view == VIEW_SELF ? "the selected planet" : view == VIEW_ASTEROID ? "an asteroid"
				: view == VIEW_STATION ? "a station" : view == VIEW_PLATFORM ? "a defense platform" : "another planet";
			if(part == 0) {
				testCheck(findDirectObject(center) is viewed, "the cursor is on " + what + ": " + nameOf(findDirectObject(center)));
				click(center);
				checkObjectMenu(viewed, what);
				if(menu is null)
					return true;
				//Time for the screenshot of the server test
				viewAt = gameTime + 2.0;
				part = 1;
				return false;
			}
			if(part == 1) {
				choose(0);
				checkBeside(viewed, what);
				viewAt = gameTime + 0.5;
				part = 2;
				return false;
			}
			testCheck(menu !is null && menu.parent !is null && getGuiFocus() is menu, "the build menu stays open");
			if(view != VIEW_SELF && menu !is null) {
				auto@ opt = getBuildOption(getOrbitalModule("Shipyard").name);
				testCheck(opt !is null, "a shipyard can be built next to " + what);
				if(opt !is null) {
					for(uint i = 0, cnt = menu.list.itemCount; i < cnt; ++i) {
						if(menu.list.getItemElement(i) is opt) {
							choose(i);
							break;
						}
					}
				}
			}
			closeMenu();
			return true;
		}
		case VIEW_ICON: {
			//Far away: the icon counts with the size that is drawn
			double radius = 0;
			array<Node@> nodes;
			nodeConeSelect(activeCamera.screenToRay(center), 0.0, nodes);
			for(uint i = 0, cnt = nodes.length; i < cnt; ++i) {
				if(nodes[i].object is viewed && cast<PlanetIconNode>(nodes[i]) !is null)
					radius = nodes[i].abs_scale;
			}
			testCheck(radius > viewed.radius * 2.0, "the icon is much larger than the planet: " + radius);
			//Icons of other planets can lie over this one, so look for a side where none does
			vec2i inside, outside;
			Object@ cover;
			for(uint i = 0; i < 16; ++i) {
				double angle = twopi * double(i) / 16.0;
				vec3d side = activeCamera.camera.right * cos(angle) + activeCamera.camera.up * sin(angle);
				inside = screenOf(viewed.node_position + side * radius * 0.8);
				outside = screenOf(viewed.node_position + side * radius * 1.3);
				@cover = findCover(inside, viewed);
				if(cover is null)
					@cover = findCover(outside, viewed);
				if(cover is null)
					break;
			}
			testCheck(cover is null, "one side of the icon is free, the last one is under " + nameOf(cover));
			testLog("icon at " + center.x + "," + center.y + ", inside " + inside.x + "," + inside.y + ", outside " + outside.x + "," + outside.y);
			testCheck(findDirectObject(inside) is viewed, "the edge of the icon is the planet, not " + nameOf(findDirectObject(inside)));
			testCheck(findDirectObject(outside) is null, "beside the icon is nothing, not " + nameOf(findDirectObject(outside)));
			click(outside);
			checkBuildMenu(outside, "beside the icon");
			click(inside);
			checkObjectMenu(viewed, "a planet icon");
			return true;
		}
		case VIEW_NO_MONEY: {
			array<vec2i> spots = findSupportPositions(viewed, playerEmpire, true);
			testLog("support ships under the cursor: " + spots.length);
			testCheck(spots.length >= 3, "the normal rule catches the support ships");
			for(uint i = 0, cnt = spots.length; i < cnt; ++i) {
				click(spots[i]);
				testCheck(getBuildOption() is null, "no build menu without money");
				for(uint n = 0, ncnt = menu is null ? 0 : menu.list.itemCount; n < ncnt; ++n) {
					auto@ opt = cast<Option>(menu.list.getItemElement(n));
					testCheck(opt is null || opt.clicked is null || !opt.clicked.isShip || !opt.clicked.hasSupportAI,
						"no menu of an own support ship: " + item(n));
				}
			}
			click(center);
			testLog("no money, on the planet: " + describe());
			testCheck(menu !is null && item(0) != locale::BUILD_HERE, "the menu of the planet opens without Build here");
			return true;
		}
		case VIEW_FLEET: {
			//'viewed' is an own flagship; an enemy fleet is next to it
			selectObject(viewed);
			testCheck(getRightClickMode() == RCM_Fleet, "the selected fleet can move");
			array<vec2i> own = findSupportPositions(viewed, playerEmpire, true);
			array<vec2i> enemy = findSupportPositions(viewed, playerEmpire, false);
			testLog("own support ships under the cursor: " + own.length + ", of the enemy: " + enemy.length);
			testCheck(own.length != 0 && enemy.length != 0, "support ships of both are under the cursor");
			uint moves = 0;
			for(uint i = 0, cnt = own.length; i < cnt; ++i) {
				closeMenu();
				Object@ target = findHoverObject(own[i], true);
				testCheck(target is null || !target.hasSupportAI || target.owner !is playerEmpire, "the own support ship is skipped");
				testCheck(rightClick(own[i], true), "the press is handled");
				testCheck(isTargeting() == (target is null), "without another object the fleet gets a move order");
				if(isTargeting())
					++moves;
				cancelTargeting();
			}
			testLog("clicks over own support ships that start a move order: " + moves);
			testCheck(moves != 0, "at least one click over an own support ship starts a move order");
			for(uint i = 0, cnt = enemy.length; i < cnt; ++i) {
				Object@ target = findHoverObject(enemy[i], false);
				testCheck(findHoverObject(enemy[i], true) is target, "the enemy support ship is not skipped");
				click(enemy[i]);
				testCheck(!isTargeting() && menu !is null, "the menu of the enemy support ship opens");
				auto@ opt = menu is null ? null : cast<Option>(menu.list.getItemElement(0));
				testCheck(opt !is null && opt.clicked is target, "the menu belongs to the enemy support ship: " + describe());
			}
			return true;
		}
		case VIEW_NOTHING: {
			clearSelection();
			testCheck(getRightClickMode() == RCM_Normal, "nothing selected: normal rules");
			testCheck(!rightClick(center, true) && !rightClick(center, false), "nothing selected: the click is not changed");
			//A planet of nobody cannot build
			Region@ reg = viewed.region;
			for(uint i = 0, cnt = reg.planetCount; i < cnt; ++i) {
				if(reg.planets[i].owner is playerEmpire)
					continue;
				selectObject(reg.planets[i]);
				testCheck(getRightClickMode() == RCM_Normal, "a selected planet of nobody: normal rules");
				break;
			}
			return true;
		}
	}
	testFail("unknown view " + view);
	return true;
}

void tick(double time) {
	if(!isTestRun || viewed is null || gameTime < viewAt)
		return;
	if(runView()) {
		@viewed = null;
		gameSpeed = CLIENT_DONE;
	}
}
