// The part of the game that the decision files need to compile. SaveFile is a list of numbers in memory.
final class SaveFile {
	array<double> data;
	uint pos = 0;
	SaveFile& opShl(double v) { data.insertLast(v); return this; }
	SaveFile& opShr(double& v) { v = data[pos++]; return this; }
};
