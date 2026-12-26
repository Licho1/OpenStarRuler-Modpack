// Decides what a right-click in the galaxy view is meant for.
//
// - Only objects that build stations are selected (a planet for example): the click means the
//   point under the cursor, and the station build menu opens for it. Ships, stars, artifacts and
//   other objects near the cursor do not matter. Only when the cursor is directly on the drawn
//   body or icon of a planet, an asteroid or a station, the menu of that object opens. That menu
//   starts with "Build here...", which builds just next to the object.
// - A fleet of the player is selected: the player's own support ships are skipped.
// - Everything else works like the normal hover target (obj_selection.as).
//
// The functions take a screen position, so the tests can use them without a mouse.
import elements.GuiContextMenu;
import tabs.Tab;
import orbitals;
import systems;
import icons;
from input import activeCamera, mouseToGrid;

import Tab@ get_ActiveTab() from "tabs.tabbar";
import bool canMove(Object& obj) from "targeting.MoveTarget";
import void targetMovement() from "targeting.MoveTarget";
import array<Object@>@ get_selectedObjects() from "obj_selection";
import Object@ findHoverObject(const vec2i& pos, bool skipOwnSupports) from "obj_selection";
import void clearHoveredObject() from "obj_selection";
import bool canOpenStationBuildMenu() from "overlays.StationBuildMenu";
import bool hasStationBuildOptions(const vec3d& position) from "overlays.StationBuildMenu";
import bool openStationBuildMenu(const vec3d& position) from "overlays.StationBuildMenu";
import bool getPlanetIconsShown() from "nodes.PlanetIcon";
import bool getStrategicIconsShown() from "nodes.StrategicIcon";
import bool getFleetIconsShown() from "nodes.FleetPlane";

enum RightClickMode {
	RCM_Normal,
	RCM_Build,
	RCM_Fleet,
};

RightClickMode getRightClickMode() {
	array<Object@>@ selection = selectedObjects;
	bool movable = false, ownFleet = false;
	for(uint i = 0, cnt = selection.length; i < cnt; ++i) {
		Object@ obj = selection[i];
		if(!canMove(obj))
			continue;
		movable = true;
		if(obj.owner.controlled && !obj.hasSupportAI)
			ownFleet = true;
	}
	if(movable)
		return ownFleet ? RCM_Fleet : RCM_Normal;
	if(selection.length != 0 && canOpenStationBuildMenu())
		return RCM_Build;
	return RCM_Normal;
}

// {{{ Object directly under the cursor
const double MAX_DIRECT_DIST = 52000.0;
//Icons are faded out below these distances (nodes/PlanetIcon.as and nodes/StrategicIcon.as)
const double PLANET_ICON_DIST = 2550.0;
const double STRATEGIC_ICON_DIST = 775.0;
//Wide enough to find the icon that an orbital draws itself, which is larger than its node
const double DIRECT_CONE_SLOPE = 0.05;

array<Node@> directNodes;

bool isDirectTarget(Object& obj) {
	if(obj.isPlanet || obj.isAsteroid || obj.isOrbital)
		return true;
	Ship@ ship = cast<Ship>(obj);
	return ship !is null && ship.isStation && !ship.hasSupportAI;
}

//Radius of what the node draws now, 0 when it draws nothing.
double getDrawnRadius(Node& node, Object& obj) {
	double dist = node.sortDistance * config::GFX_DISTANCE_MOD;
	if(cast<PlanetIconNode>(node) !is null)
		return getPlanetIconsShown() && dist > PLANET_ICON_DIST ? node.abs_scale : 0.0;
	if(cast<StrategicIconNode>(node) !is null)
		return getStrategicIconsShown() && dist > STRATEGIC_ICON_DIST ? node.abs_scale * 0.5 : 0.0;
	if(cast<FleetPlaneNode>(node) !is null)
		return getFleetIconsShown() && node.sortDistance > 660.0 * obj.radius ? node.abs_scale : 0.0;

	double radius = node.abs_scale;
	Orbital@ orb = cast<Orbital>(obj);
	if(orb !is null && node.sortDistance > 600.0) {
		//Same size as in nodes/OrbitalNode.as
		auto@ def = getOrbitalModule(orb.coreModule);
		if(def !is null && def.distantIcon.valid)
			radius = max(radius, min(obj.radius * def.iconSize * node.sortDistance * 0.09, 500.0) * 0.5);
	}
	return radius;
}

//The planet, asteroid or station whose drawn body or icon is at this screen position.
Object@ findDirectObject(const vec2i& pos) {
	if(activeCamera is null)
		return null;
	line3dd line = activeCamera.screenToRay(pos);
	nodeConeSelect(line, DIRECT_CONE_SLOPE, directNodes);

	Object@ best;
	double bestDist = INFINITY;
	for(uint i = 0, cnt = directNodes.length; i < cnt; ++i) {
		Node@ node = directNodes[i];
		Object@ obj = node.object;
		if(obj is null || !isDirectTarget(obj))
			continue;
		double dist = node.abs_position.distanceTo(line.start);
		if(dist >= bestDist || dist * config::GFX_DISTANCE_MOD > MAX_DIRECT_DIST)
			continue;
		if(line.getClosestPoint(node.abs_position, true).distanceTo(node.abs_position) >= getDrawnRadius(node, obj))
			continue;
		@best = obj;
		bestDist = dist;
	}
	directNodes.length = 0;
	return best;
}
// }}}

// {{{ Free point next to an object
//Room for the new station, and free space between it and other objects.
const double BUILD_ROOM = 20.0;
const double BUILD_GAP = 5.0;
//Distance between the edge of the object and the center of the new station.
const double BUILD_BESIDE = 35.0;
const double BUILD_STEP = 30.0;

vec3d turnAround(const vec3d& center, const vec3d& offset, double angle) {
	double c = cos(angle), s = sin(angle);
	return center + vec3d(offset.x * c - offset.z * s, 0, offset.x * s + offset.z * c);
}

vec3d flat(const vec3d& v) {
	return vec3d(v.x, 0, v.z);
}

bool isObstacle(Object& obj) {
	return obj.isStar || obj.isArtifact || obj.isAnomaly || obj.isPickup || isDirectTarget(obj);
}

bool isFreeBuildPoint(const vec3d& point, array<Object@>& objs, Region@ region) {
	if(getRegion(point) !is region)
		return false;
	for(uint i = 0, cnt = objs.length; i < cnt; ++i) {
		Object@ obj = objs[i];
		if(obj is null || !obj.valid || !isObstacle(obj))
			continue;
		if(flat(obj.position - point).length < obj.radius + BUILD_ROOM + BUILD_GAP)
			return false;
	}
	return true;
}

//A free point just next to the object, if possible on the side of the 'towards' point.
bool getPointBeside(Object& obj, const vec3d& towards, vec3d& point) {
	Region@ region = obj.region;
	if(region is null)
		return false;
	vec3d center = obj.position;
	double beside = obj.radius + BUILD_BESIDE;
	vec3d bound(beside + 300.0, 500.0, beside + 300.0);
	array<Object@>@ objs = findInBox(center - bound, center + bound);

	vec3d dir = flat(towards - center);
	if(dir.length < 0.01)
		dir = flat(center - region.position);
	if(dir.length < 0.01)
		dir = vec3d(1, 0, 0);
	dir.normalize();

	//Asteroids and stations move around a star or a planet. A point on the same orbit moves
	//at the same speed, so the new station stays next to the object.
	if(!obj.isPlanet && !obj.isStar) {
		Object@ planet = region.getOrbitObject(center);
		vec3d middle = planet is null ? region.position : planet.position;
		vec3d offset = flat(center - middle);
		middle.y = center.y;
		if(offset.length > beside) {
			double side = dir.dot(vec3d(-offset.z, 0, offset.x)) >= 0 ? 1.0 : -1.0;
			for(uint i = 0; i < 6; ++i) {
				double chord = beside + BUILD_STEP * double(i / 2);
				double angle = 2.0 * asin(min(chord / (2.0 * offset.length), 1.0));
				point = turnAround(middle, offset, i % 2 == 0 ? angle * side : -angle * side);
				if(isFreeBuildPoint(point, objs, region))
					return true;
			}
		}
	}

	//Circles around the object. Next to a planet the point stays in the gravity well, so the
	//new station moves together with the planet.
	for(uint ring = 0; ring < 3; ++ring) {
		double dist = beside + BUILD_STEP * double(ring);
		if(obj.isPlanet && dist > cast<Planet>(obj).OrbitSize - BUILD_GAP)
			break;
		for(uint i = 0; i < 24; ++i) {
			double angle = double((i + 1) / 2) * twopi / 24.0;
			point = turnAround(center, dir * dist, i % 2 == 0 ? angle : -angle);
			if(isFreeBuildPoint(point, objs, region))
				return true;
		}
	}
	return false;
}

//Point of the galaxy grid at a screen position.
vec3d getGridPoint(const vec2i& pos) {
	vec3d point = mouseToGrid(pos);
	//The grid lookup of the engine misses when the view ray is exactly parallel to a grid line.
	//That is the middle column of the screen while the camera is not rotated. The next pixel works.
	if(getRegion(point) is null)
		point = mouseToGrid(pos + vec2i(1, 0));
	return point;
}

//The clicked point, or a point just next to the star when the click is inside a star.
vec3d getBuildPoint(const vec3d& clicked) {
	Region@ region = getRegion(clicked);
	if(region is null)
		return clicked;
	for(uint i = 0, cnt = region.starCount; i < cnt; ++i) {
		Star@ star = region.stars[i];
		if(star is null || flat(clicked - star.position).length >= star.radius + BUILD_ROOM)
			continue;
		vec3d point;
		if(getPointBeside(star, clicked, point))
			return point;
	}
	return clicked;
}
// }}}

// {{{ "Build here..." in the menu of an object
//Object that was clicked directly while a station builder is selected, only during that click.
Object@ buildBeside;
vec3d buildTowards;

class BuildHereOption : GuiContextOption {
	vec3d position;

	BuildHereOption(const vec3d& position) {
		this.position = position;
		icon = icons::Labor;
		set(locale::BUILD_HERE);
	}

	//The menu of the object removes itself after this. The new menu does not depend on it.
	void call(GuiContextMenu@ menu) override {
		if(!openStationBuildMenu(position))
			sound::error.play(priority=true);
	}
};

//Called by openContextMenu() before it adds the other options.
void addBuildHereOption(GuiContextMenu@ menu, Object@ clicked) {
	if(clicked is null || clicked !is buildBeside)
		return;
	vec3d point;
	if(getPointBeside(clicked, buildTowards, point) && hasStationBuildOptions(point))
		menu.addOption(BuildHereOption(point));
}
// }}}

bool buildPressed = false;

//Handles a right-click at a screen position. Returns false when the normal rules apply.
bool rightClick(const vec2i& pos, bool pressed) {
	bool wasBuildPressed = buildPressed;
	buildPressed = false;
	if(activeCamera is null)
		return false;
	RightClickMode mode = getRightClickMode();
	if(mode == RCM_Normal)
		return false;

	if(pressed) {
		if(mode == RCM_Build)
			buildPressed = true;
		else if(findHoverObject(pos, true) is null)
			targetMovement();
		return true;
	}

	Object@ target;
	if(mode == RCM_Build) {
		@target = findDirectObject(pos);
		if(target !is null) {
			@buildBeside = target;
			buildTowards = getGridPoint(pos);
		}
		else if(wasBuildPressed && openStationBuildMenu(getBuildPoint(getGridPoint(pos)))) {
			clearHoveredObject();
			return true;
		}
	}
	//Nothing can be built at the point, or a fleet is selected: the nearest object, but never
	//a support ship of the player
	if(target is null)
		@target = findHoverObject(pos, true);

	Tab@ tab = ActiveTab;
	if(tab !is null && target !is null)
		tab.objectInteraction(target, 1, false);
	@buildBeside = null;
	return true;
}
