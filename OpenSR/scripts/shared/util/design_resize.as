// Flagship orders in another size than the design has.
// A ship always needs a design, so each ordered size gets a variant of the design,
// named "<design> (<size>)" and marked obsolete, which hides it from the build lists.
import util.design_export;

//Larger sizes would overflow the integer build costs.
const int MAX_ORDER_SIZE = 100000;

bool canOrderInSize(const Design@ design) {
	return design !is null && design.hasTag(ST_Flagship)
		&& !design.hasTag(ST_Station) && !design.hasTag(ST_Satellite);
}

//Current version of a design: the last edit, with the current research applied.
const Design@ getCurrentDesign(const Design@ design) {
	return design.newest().mostUpdated();
}

//Design name with its size. The name of a variant already contains the size.
string getDesignTitle(const Design@ design) {
	string suffix = " (" + toString(design.size, 0) + ")";
	if(design.name.endswith(suffix))
		return design.name;
	return design.name + suffix;
}

string getVariantName(const Design@ design, int size) {
	string name = design.name;
	//A variant of a variant: replace the size
	string suffix = " (" + toString(design.size, 0) + ")";
	if(name.length > suffix.length && name.endswith(suffix))
		name = name.substr(0, name.length - suffix.length);
	return name + " (" + size + ")";
}

//Creates the design in another size without adding it to the empire. The result can have fatal errors.
const Design@ makeSizedDesign(const Design@ design, int size, const string& name) {
	DesignDescriptor desc;
	resizeDesign(design, size, desc);
	desc.name = name;
	desc.forceHull = design.forceHull;

	//Keep the look of the ship, unless its hull does not allow this size
	if(!desc.forceHull) {
		const Hull@ hull = design.hull;
		if(size < hull.minSize || (hull.maxSize > 0 && size > hull.maxSize)) {
			const Hull@ other = getBestHull(desc, getHullTypeTag(hull), design.owner);
			if(other !is null && size >= other.minSize && (other.maxSize <= 0 || size <= other.maxSize))
				@desc.hull = other;
		}
	}

	const Design@ sized = makeDesign(desc);
	if(design.settings !is null)
		sized.setSettings(design.settings);
	return sized;
}

bool hasSameLayout(const Design@ a, const Design@ b) {
	if(a.size != b.size || a.hull.ident != b.hull.ident || a.subsystemCount != b.subsystemCount)
		return false;
	for(uint i = 0, cnt = a.subsystemCount; i < cnt; ++i) {
		const Subsystem@ first = a.subsystems[i];
		const Subsystem@ second = b.subsystems[i];
		if(first.type !is second.type || first.hexCount != second.hexCount)
			return false;
		if(first.direction != second.direction)
			return false;
		for(uint j = 0, jcnt = first.hexCount; j < jcnt; ++j) {
			if(first.hexagon(j) != second.hexagon(j) || first.module(j) !is second.module(j))
				return false;
		}
	}
	return true;
}

#section server
//Design of the empire for an order of 'design' in this size. Uses the current version of
//the design and creates or updates the variant. Returns null if the size is not possible.
const Design@ getSizedDesign(const Design@ design, int size) {
	if(!canOrderInSize(design) || design.owner is null || size < 1 || size > MAX_ORDER_SIZE)
		return null;
	@design = getCurrentDesign(design);
	if(int(design.size) == size)
		return design;

	Empire@ owner = design.owner;
	string baseName = getVariantName(design, size);
	string name = baseName;
	const Design@ sized = makeSizedDesign(design, size, name);
	if(sized.hasFatalErrors())
		return null;

	uint try = 1;
	const Design@ existing = owner.getDesign(name);
	while(existing !is null) {
		@existing = existing.mostUpdated();
		if(hasSameLayout(existing, sized))
			return existing;
		//A hidden variant of an earlier version of the design is updated.
		//A visible design with this name belongs to the player and stays as it is.
		if(existing.obsolete)
			break;
		name = baseName + " ";
		appendRoman(++try, name);
		@existing = owner.getDesign(name);
	}

	if(name != baseName)
		@sized = makeSizedDesign(design, size, name);
	sized.setObsolete(true);
	if(existing !is null) {
		if(!owner.changeDesign(existing, sized, existing.cls))
			return null;
	}
	else if(!owner.addDesign(design.cls, sized)) {
		return null;
	}
	return sized;
}
#section all
