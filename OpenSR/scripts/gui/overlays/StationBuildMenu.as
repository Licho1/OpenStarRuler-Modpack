// Right-click menu on empty space that builds stations and orbitals at the clicked point.
//
// Select a planet (or another object that can build orbitals) and right-click on empty
// space in a system. The menu lists the orbital modules and station designs the object
// can build at that point. Choosing an option queues the construction at that point.

import elements.GuiContextMenu;
import elements.GuiListbox;
import orbitals;
import resources;
import util.formatting;
from obj_selection import selectedObject;

class StationBuildOption : GuiContextOption {
	Object@ builder;
	Object@ constructFrom;
	const OrbitalModule@ module;
	const Design@ design;
	vec3d position;
	Color bg(0x00000000);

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

	void draw(GuiListbox@ ele, uint flags, const recti& absPos) override {
		drawRectangle(absPos, bg);
		GuiContextOption::draw(ele, flags, absPos);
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

bool openStationBuildMenu(const vec3d& position) {
	Object@ builder = getStationBuilder();
	if(builder is null)
		return false;
	Object@ constructFrom = getStationSlave();

	Object@ pathFrom = constructFrom !is null ? constructFrom : builder;
	if(!canBuildOrbital(pathFrom, position, true))
		return false;

	Empire@ emp = builder.owner;
	GuiContextMenu menu(mousePos);
	menu.addLabel(format("$1: $2", builder.name, locale::ORBITALS));

	//Orbital modules
	array<StationBuildOption@> modules;
	auto@ drydock = getOrbitalModule("DryDock");
	for(uint i = 0, cnt = getOrbitalModuleCount(); i < cnt; ++i) {
		auto@ def = getOrbitalModule(i);
		if(def is drydock)
			continue;
		if(!def.canBuildBy(builder))
			continue;
		if(!def.canBuildAt(builder, position))
			continue;

		int build = def.buildCost;
		build *= builder.constructionCostMod;
		build *= emp.OrbitalBuildCostFactor;
		double labor = def.laborCost * emp.OrbitalLaborCostFactor;

		StationBuildOption opt(builder, constructFrom, position, def, null);
		if(!def.canBuildBy(builder, ignoreCost=false))
			opt.bg = Color(0xff000030);
		opt.icon = def.icon;
		opt.set(format("$1 ($2)", def.name, formatCost(build, labor)));
		modules.insertLast(opt);
	}

	//Station designs
	array<StationBuildOption@> stations;
	{
		ReadLock lock(emp.designMutex);
		for(uint i = 0, cnt = emp.designClassCount; i < cnt; ++i) {
			const DesignClass@ cls = emp.getDesignClass(i);
			for(uint j = 0, jcnt = cls.designCount; j < jcnt; ++j) {
				const Design@ dsg = cls.designs[j];
				if(dsg.obsolete)
					continue;
				if(!dsg.hasTag(ST_Station))
					continue;
				if(dsg.hasTag(ST_Satellite))
					continue;

				int build = 0, maintain = 0;
				double labor = 0;
				getBuildCost(dsg, build, maintain, labor, -1, builder);
				build *= emp.OrbitalBuildCostFactor;
				labor *= emp.OrbitalLaborCostFactor;

				StationBuildOption opt(builder, constructFrom, position, null, dsg);
				if(!emp.canPay(build))
					opt.bg = Color(0xff000030);
				opt.icon = dsg.icon;
				opt.set(format("$1 ($2)", dsg.name, formatCost(build, labor)));
				stations.insertLast(opt);
			}
		}
	}

	if(modules.length == 0 && stations.length == 0) {
		menu.remove();
		return false;
	}

	for(uint i = 0, cnt = modules.length; i < cnt; ++i)
		menu.addOption(modules[i]);
	if(modules.length != 0 && stations.length != 0)
		menu.addSeparator();
	for(uint i = 0, cnt = stations.length; i < cnt; ++i)
		menu.addOption(stations[i]);

	menu.updateAbsolutePosition();
	return true;
}
