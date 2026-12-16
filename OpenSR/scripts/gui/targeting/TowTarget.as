// "Tow to...": pick a destination for an asteroid or artifact.
// The own tractor ship that brings it there fastest gets the tow order.
import targeting.PointTarget;
import tractor_tow;
import elements.GuiContextMenu;
import overlays.InfoBar;
from obj_selection import hoveredObject, selectedObject;

//Find the own tractor ship that brings the cargo to the destination fastest.
//Only ships without orders that do not tow anything are used.
Object@ findTowShip(Object@ cargo, const vec3d& dest) {
	if(cargo is null)
		return null;
	double cargoMass = getTowCargoMass(cargo);
	double cargoDist = cargo.position.distanceTo(dest);
	Object@ best;
	double bestTime = INFINITY;

	DataList@ objs = playerEmpire.getFlagships();
	Object@ obj;
	while(receive(objs, obj)) {
		if(obj is null || !obj.valid || !obj.hasLeaderAI || !obj.hasMover)
			continue;
		if(obj.hasOrders)
			continue;
		int ablId = getTractorAbilityId(obj);
		if(ablId == -1)
			continue;
		bool disabled = false;
		if(getTractorHeld(obj, ablId, disabled) !is null || disabled)
			continue;
		double towAccel = getTowAccel(obj, cargoMass);
		if(towAccel < TOW_MIN_ACCEL)
			continue;
		double time = getTowTravelTime(obj.position.distanceTo(cargo.position), obj.maxAcceleration)
			+ getTowTravelTime(cargoDist, towAccel);
		if(time < bestTime) {
			bestTime = time;
			@best = obj;
		}
	}
	return best;
}

//Destination point for a click: next to the hovered object, or the clicked point in space.
vec3d getTowClickDest(Object@ cargo, const vec3d& point) {
	Object@ hov = hoveredObject;
	if(hov !is null && hov !is cargo)
		return getTowDropPoint(hov, cargo.position);
	return point;
}

class TowTargeting : PointTargeting {
	Object@ cargo;
	Object@ tower;

	TowTargeting(Object@ cargo) {
		@this.cargo = cargo;
		@tower = findTowShip(cargo, cargo.position);
		auto@ type = getAbilityType(TOW_ABILITY);
		if(type !is null)
			icon = type.icon;
	}

	bool valid(const vec3d& pos) override {
		return tower !is null && cargo !is null && cargo.valid;
	}

	string message(const vec3d& pos, bool valid) override {
		if(tower is null)
			return locale::TOW_HERE_NONE;
		return format(locale::TOW_TO_SHIP, cargo.name, tower.name);
	}

	void call(const vec3d& pos) override {
		if(cargo is null || !cargo.valid)
			return;
		vec3d dest = getTowClickDest(cargo, pos);
		Object@ ship = findTowShip(cargo, dest);
		if(ship is null)
			@ship = tower;
		if(ship is null)
			return;
		ship.addTowOrder(cargo, dest, shiftKey);
		sound::order_move.play(priority=true);
	}
};

void targetTow(Object@ cargo) {
	if(cargo is null)
		return;
	targetPoint(TowTargeting(cargo));
}

//Right-click on empty space with an asteroid or artifact selected:
//a menu that tows it to the clicked point.
class TowPointOption : GuiContextOption {
	Object@ tower;
	Object@ cargo;
	vec3d dest;

	TowPointOption(Object@ tower, Object@ cargo, const vec3d& dest) {
		@this.tower = tower;
		@this.cargo = cargo;
		this.dest = dest;
	}

	void call(GuiContextMenu@ menu) override {
		if(tower is null || cargo is null)
			return;
		tower.addTowOrder(cargo, dest, shiftKey);
		sound::order_move.play(priority=true);
	}
};

bool canOpenTowPointMenu() {
	Object@ sel = selectedObject;
	return sel !is null && isTowable(sel);
}

bool openTowPointMenu(const vec3d& position) {
	Object@ cargo = selectedObject;
	if(cargo is null || !isTowable(cargo))
		return false;
	GuiContextMenu menu(mousePos);
	Object@ tower = findTowShip(cargo, position);
	GuiContextOption@ opt;
	if(tower !is null) {
		@opt = TowPointOption(tower, cargo, position);
		opt.text = format(locale::TOW_TO_SHIP, cargo.name, tower.name);
		opt.icon = Sprite(spritesheet::ContextIcons, 0, Color(0x8bb800ff));
	}
	else {
		@opt = GuiContextOption();
		opt.text = locale::TOW_HERE_NONE;
	}
	menu.addOption(opt);
	menu.updateAbsolutePosition();
	return true;
}

//Info bar button "Tow to..." for a selected asteroid or artifact.
class TowToAction : BarAction {
	void init() override {
		auto@ type = getAbilityType(TOW_ABILITY);
		if(type !is null)
			icon = type.icon;
		tooltip = locale::TT_TOW_TO;
	}

	void call() override {
		targetTow(obj);
	}
};
