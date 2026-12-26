// Right-click menu that builds stations and orbitals at the clicked point.
//
// Select a planet (or another object that can build orbitals) and right-click in a system
// (see right_click_target.as for the rules of the click). The menu lists the orbital modules
// and station designs the object can build at that point and the empire can pay for now
// (see shared/build_options.as). Choosing an option queues the construction at that point.

import elements.GuiContextMenu;
import elements.GuiListbox;
import orbitals;
import resources;
import build_options;
import orbital_energy;
import util.formatting;
from obj_selection import selectedObject;

class StationBuildOption : GuiContextOption {
	Object@ builder;
	Object@ constructFrom;
	const OrbitalModule@ module;
	const Design@ design;
	vec3d position;

	StationBuildOption(Object@ builder, Object@ constructFrom, const vec3d& position,
			const OrbitalModule@ module, const Design@ design) {
		@this.builder = builder;
		@this.constructFrom = constructFrom;
		@this.module = module;
		@this.design = design;
		this.position = position;
	}

	void call(GuiContextMenu@ menu) override {
		if(design !is null)
			builder.buildStation(design, position, constructFrom=constructFrom);
		else if(module !is null)
			builder.buildOrbital(module.id, position, constructFrom=constructFrom);
	}
};

string formatCost(int build, double labor) {
	string text = formatMoney(build);
	if(labor > 0)
		text += ", " + standardize(labor, true) + " " + locale::RESOURCE_LABOR;
	return text;
}

// Returns the selected orbital when it builds through its master, otherwise null.
Object@ getStationSlave() {
	Object@ sel = selectedObject;
	if(sel is null || !sel.valid || !sel.isOrbital)
		return null;
	Orbital@ orb = cast<Orbital>(sel);
	if(!orb.hasMaster())
		return null;
	Object@ master = orb.getMaster();
	if(master is null || !master.hasConstruction)
		return null;
	return sel;
}

// Returns the object that builds orbitals for the current selection, or null.
// An orbital with a master builds through its master, from its own position.
Object@ getStationBuilder() {
	Object@ sel = selectedObject;
	if(sel is null || !sel.valid || sel.owner !is playerEmpire)
		return null;

	Object@ builder = sel;
	Object@ slave = getStationSlave();
	if(slave !is null)
		@builder = cast<Orbital>(slave).getMaster();

	if(!builder.hasConstruction || !builder.canBuildOrbitals)
		return null;
	return builder;
}

bool canOpenStationBuildMenu() {
	return getStationBuilder() !is null;
}

// Finds everything that the selection can build at the point. Returns false when there is nothing.
bool findStationOptions(const vec3d& position, array<StationBuildOption@>& modules, array<StationBuildOption@>& stations) {
	Object@ builder = getStationBuilder();
	if(builder is null)
		return false;
	Object@ constructFrom = getStationSlave();

	Object@ pathFrom = constructFrom !is null ? constructFrom : builder;
	if(!canBuildOrbital(pathFrom, position, true))
		return false;

	Empire@ emp = builder.owner;

	//Orbital modules
	auto@ drydock = getOrbitalModule("DryDock");
	for(uint i = 0, cnt = getOrbitalModuleCount(); i < cnt; ++i) {
		auto@ def = getOrbitalModule(i);
		if(def is drydock)
			continue;
		if(!canOfferOrbital(builder, def, position))
			continue;

		string costs = formatCost(getOrbitalPrice(builder, def), getOrbitalLabor(builder, def));
		double energy = getOrbitalEnergy(def, getRegion(position)) * getEnergyFactor(emp);
		if(energy > 0)
			costs += format(", +$1 $2", formatRate(energy), locale::RESOURCE_ENERGY);

		StationBuildOption opt(builder, constructFrom, position, def, null);
		opt.icon = def.icon;
		opt.set(format("$1 ($2)", def.name, costs));
		modules.insertLast(opt);
	}

	//Station designs
	{
		ReadLock lock(emp.designMutex);
		for(uint i = 0, cnt = emp.designClassCount; i < cnt; ++i) {
			const DesignClass@ cls = emp.getDesignClass(i);
			for(uint j = 0, jcnt = cls.designCount; j < jcnt; ++j) {
				const Design@ dsg = cls.designs[j];
				if(!canOfferStation(builder, dsg))
					continue;

				StationBuildOption opt(builder, constructFrom, position, null, dsg);
				opt.icon = dsg.icon;
				opt.set(format("$1 ($2)", dsg.name, formatCost(getStationPrice(builder, dsg), getStationLabor(builder, dsg))));
				stations.insertLast(opt);
			}
		}
	}

	return modules.length != 0 || stations.length != 0;
}

bool hasStationBuildOptions(const vec3d& position) {
	array<StationBuildOption@> modules, stations;
	return findStationOptions(position, modules, stations);
}

bool openStationBuildMenu(const vec3d& position) {
	array<StationBuildOption@> modules, stations;
	if(!findStationOptions(position, modules, stations))
		return false;

	GuiContextMenu menu(mousePos);
	menu.addLabel(format("$1: $2", getStationBuilder().name, locale::ORBITALS));
	for(uint i = 0, cnt = modules.length; i < cnt; ++i)
		menu.addOption(modules[i]);
	if(modules.length != 0 && stations.length != 0)
		menu.addSeparator();
	for(uint i = 0, cnt = stations.length; i < cnt; ++i)
		menu.addOption(stations[i]);

	menu.updateAbsolutePosition();
	return true;
}
