// The part of the game that the decision files need to compile. SaveFile is a list of numbers in memory.
final class SaveFile {
	array<double> data;
	uint pos = 0;
	SaveFile& opShl(double v) { data.insertLast(v); return this; }
	SaveFile& opShr(double& v) { v = data[pos++]; return this; }
	SaveFile& opShl(bool v) { data.insertLast(v ? 1 : 0); return this; }
	SaveFile& opShr(bool& v) { v = data[pos++] != 0; return this; }
	SaveFile& opShl(const vec3d& v) { data.insertLast(v.x); data.insertLast(v.y); data.insertLast(v.z); return this; }
	SaveFile& opShr(vec3d& v) { v.x = data[pos++]; v.y = data[pos++]; v.z = data[pos++]; return this; }
};

final class vec3d {
	double x = 0, y = 0, z = 0;
	vec3d() {}
	vec3d(double X, double Y, double Z) { x = X; y = Y; z = Z; }
	vec3d(const vec3d& o) { x = o.x; y = o.y; z = o.z; }
	vec3d& opAssign(const vec3d& o) { x = o.x; y = o.y; z = o.z; return this; }
	vec3d opAdd(const vec3d& o) const { return vec3d(x + o.x, y + o.y, z + o.z); }
	vec3d opSub(const vec3d& o) const { return vec3d(x - o.x, y - o.y, z - o.z); }
	vec3d opMul(double f) const { return vec3d(x * f, y * f, z * f); }
	vec3d opDiv(double f) const { return vec3d(x / f, y / f, z / f); }
	double dot(const vec3d& o) const { return x * o.x + y * o.y + z * o.z; }
	double get_length() const { return sqrt(x * x + y * y + z * z); }
	double distanceTo(const vec3d& o) const { return (this - o).length; }
	vec3d normalized(double l = 1.0) const { double n = length; return n > 0 ? this * (l / n) : vec3d(); }
};
