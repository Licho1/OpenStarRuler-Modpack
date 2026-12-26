// "Tow to...": pick a destination for an asteroid or artifact.
// The own tractor ship that brings it there fastest gets the tow order.
import targeting.PointTarget;
import tractor_tow;
import tow_territory;
import elements.GuiContextMenu;
import overlays.InfoBar;
from obj_selection import hoveredObject, selectedObject;

Object@ findTowShip(Object@ cargo, const vec3d& dest) {
	return findTowShip(playerEmpire, cargo, dest);
}

//Why the player cannot tow the object, or an empty text.
string getTowRefusal(Object@ cargo) {
	Empire@ blocker = getTowBlocker(playerEmpire, cargo);
	if(blocker is null)
		return "";
	//An own ship that holds the object already can bring it somewhere else
	vec3d dest;
	Object@ ship = findTowOf(playerEmpire, cargo, dest);
	if(ship !is null && canTakeCargo(ship, cargo))
		return "";
	return format(locale::TOW_FORBIDDEN, blocker.name);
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
	string refusal;

	TowTargeting(Object@ cargo) {
		@this.cargo = cargo;
		refusal = getTowRefusal(cargo);
		@tower = findTowShip(cargo, cargo.position);
		auto@ type = getAbilityType(TOW_ABILITY);
		if(type !is null)
			icon = type.icon;
	}

	bool valid(const vec3d& pos) override {
		return tower !is null && cargo !is null && cargo.valid && refusal.length == 0;
	}

	string message(const vec3d& pos, bool valid) override {
		if(refusal.length != 0)
			return refusal;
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

//Lines from the ship to the cargo and from the cargo to the point under the mouse.
class TowTargetDisplay : PointTargetDisplay {
	TowTargeting@ tow;
	BeamNode@ toCargo;
	BeamNode@ toDest;
	double nextSearch = 0;

	TowTargetDisplay(TowTargeting@ tow) {
		@this.tow = tow;
		@targ = tow;
		@toCargo = makeBeam();
		@toDest = makeBeam();
	}

	~TowTargetDisplay() {
		toCargo.visible = false;
		toCargo.markForDeletion();
		toDest.visible = false;
		toDest.markForDeletion();
	}

	BeamNode@ makeBeam() {
		BeamNode@ beam = BeamNode(material::MoveBeam, 0.002f, vec3d(), vec3d(), true);
		beam.color = TOW_BEAM_COLOR;
		beam.visible = false;
		return beam;
	}

	void show(BeamNode@ beam, const vec3d& from, const vec3d& to) {
		beam.position = from;
		beam.rebuildTransform();
		beam.endPosition = to;
		beam.visible = true;
	}

	void render(TargetMode@ mode) override {
		PointTargetMode@ point = cast<PointTargetMode>(mode);
		if(point is null || tow.cargo is null || !tow.cargo.valid) {
			toCargo.visible = false;
			toDest.visible = false;
			return;
		}
		vec3d dest = getTowClickDest(tow.cargo, point.hovered);
		if(frameTime >= nextSearch) {
			//The best ship depends on the point
			nextSearch = frameTime + 0.25;
			@tow.tower = findTowShip(tow.cargo, dest);
			tow.refusal = getTowRefusal(tow.cargo);
		}
		show(toDest, tow.cargo.node_position, dest);
		if(tow.tower !is null)
			show(toCargo, tow.tower.node_position, tow.cargo.node_position);
		else
			toCargo.visible = false;
	}
};

void targetTow(Object@ cargo) {
	if(cargo is null)
		return;
	TowTargeting targ(cargo);
	targetPoint(targ);
	//Same display, plus the lines of the tow
	startTargeting(mode, TowTargetDisplay(targ), cb);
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
	string refusal = getTowRefusal(cargo);
	GuiContextOption@ opt;
	if(refusal.length != 0) {
		@opt = GuiContextOption();
		opt.text = refusal;
	}
	else if(tower !is null) {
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
