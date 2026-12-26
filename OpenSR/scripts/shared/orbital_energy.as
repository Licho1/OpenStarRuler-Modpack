// Energy income of orbitals that produce energy, for example the Solar Engine.
import orbitals;
from generic_effects import AddEnergyIncomeStarTemperature;
from empire_effects import AddEnergyIncome;

//Energy per second that a finished orbital of this type adds to the income of its owner,
//before the bonuses and penalties of the empire.
double getOrbitalEnergy(const OrbitalModule@ def, Region@ region) {
	if(def is null)
		return 0.0;
	double amount = 0.0;
	for(uint i = 0, cnt = def.hooks.length; i < cnt; ++i) {
		auto@ star = cast<const AddEnergyIncomeStarTemperature>(def.hooks[i]);
		if(star !is null)
			amount += star.getAmount(region);
		auto@ flat = cast<const AddEnergyIncome>(def.hooks[i]);
		if(flat !is null)
			amount += flat.amount.decimal;
	}
	return amount;
}

//An orbital that is under construction or switched off gives nothing.
double getOrbitalEnergy(Orbital@ orb) {
	if(orb is null || orb.isDisabled)
		return 0.0;
	return getOrbitalEnergy(getOrbitalModule(orb.coreModule), orb.region);
}

//How much of one produced energy arrives in the storage of the empire. The server applies the
//storage penalty only while the empire makes more energy than it uses.
double getEnergyFactor(Empire& emp) {
	double factor = emp.EnergyGenerationFactor;
	if(emp.EnergyIncome > emp.EnergyUse)
		factor *= emp.EnergyEfficiency;
	return factor;
}
