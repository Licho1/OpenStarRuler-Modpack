#priority init 50
import systems;

ElevationMap emap;
double epower = 4.0;
double egrid = 1000.0;
double vgrid = 1000.0;
bool drawGrid = false;
//Smallest part of a line direction along z for the lookup of a point on the plane.
const double MIN_LINE_Z = 0.0001;

void init() {
	recalculateElevation();

	addConsoleCommand("grid_smoothing", GridPowerCommand());
	addConsoleCommand("grid_spacing", GridSpacingCommand());
	addConsoleCommand("grid_visual", GridVisualCommand());
	addConsoleCommand("show_grid", ShowGridCommand());
}

void recalculateElevation() {
	//Elevation map
	emap.clear();
	vec2d minPoint, maxPoint;
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		auto@ sys = getSystem(i);
		vec3d pos = sys.position;
		//The engine stores the heights of the grid as float, but starts a line at the exact height of
		//the highest system. If its float is higher, the line starts under the plane and finds nothing.
		float height = pos.y;
		pos.y = height;
		emap.addPoint(pos, sys.radius);

		minPoint.x = min(minPoint.x, pos.x);
		minPoint.y = min(minPoint.y, pos.y);
		maxPoint.x = max(maxPoint.x, pos.x);
		maxPoint.y = max(maxPoint.y, pos.y);
	}

	emap.generate(vec2d(max(egrid, (maxPoint.x-minPoint.x)/100.0), max(egrid, (maxPoint.y-minPoint.y)/100.0)), epower);
}

double getElevation(double x, double z) {
	return emap.get(x, z);
}

double getAverageElevation() {
	return emap.gridStart.y;
}

//Where the line meets the plane. When it starts under the plane, because the camera is lower than a
//high system near it, it can miss the plane. Then this is the point at the height of the nearest system.
bool getElevationIntersect(const line3dd& line, vec3d&out point) {
	//The lookup of the engine needs a line that moves along z. Without that it finds nothing or a
	//wrong point. This is the middle column of the screen while the camera is not rotated, or
	//turned by half a circle. Turn such a line by less than a tenth of a pixel.
	line3dd turned(line.start, line.end);
	vec3d dir = line.direction;
	if(abs(dir.z) < MIN_LINE_Z) {
		dir.z = dir.z < 0 ? -MIN_LINE_Z : MIN_LINE_Z;
		turned.end = line.start + dir * line.length;
	}
	return emap.getClosestPoint(turned, point) || getSystemHeightIntersect(line, point);
}

//Where the line meets the height of a system, for the system that is nearest to that point. Only for a
//line that starts under the plane and goes down. Any other line that misses the plane goes to the sky.
bool getSystemHeightIntersect(const line3dd& line, vec3d&out point) {
	if(line.end.y >= line.start.y || line.start.y >= getElevation(line.start.x, line.start.z))
		return false;
	double bestDist = INFINITY;
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		vec3d pos = getSystem(i).position;
		vec3d hit;
		if(!line.intersectY(hit, pos.y))
			continue;
		double dist = hit.distanceToSQ(pos);
		if(dist < bestDist) {
			bestDist = dist;
			point = hit;
		}
	}
	return bestDist != INFINITY;
}

class GridPowerCommand : ConsoleCommand {
	void execute(const string& args) {
		epower = toDouble(args);
		emap.generate(vec2d(egrid, egrid), epower);
	}
};

class GridSpacingCommand : ConsoleCommand {
	void execute(const string& args) {
		egrid = toDouble(args);
		emap.generate(vec2d(egrid, egrid), epower);
	}
};

class GridVisualCommand : ConsoleCommand {
	void execute(const string& args) {
		vgrid = toDouble(args);
	}
};

class ShowGridCommand : ConsoleCommand {
	void execute(const string& args) {
		drawGrid = args.length == 0 || toBool(args);
	}
};

void render(double time) {
	if(!drawGrid)
		return;

	//Draw the elevation grid
	for(int x = -10, xcnt = emap.gridSize.x / vgrid + 10; x < xcnt; ++x) {
		for(int y = -10, ycnt = emap.gridSize.y / vgrid + 10; y < ycnt; ++y) {
			vec3d tlpos = emap.gridStart + vec3d(vgrid * x, 0, vgrid * y);
			vec3d brpos = tlpos + vec3d(vgrid, 0.0, vgrid);

			vec3d tl = vec3d(tlpos.x, emap.get(tlpos.x, tlpos.z), tlpos.z);
			vec3d tr = vec3d(brpos.x, emap.get(brpos.x, tlpos.z), tlpos.z);
			vec3d bl = vec3d(tlpos.x, emap.get(tlpos.x, brpos.z), brpos.z);
			vec3d br = vec3d(brpos.x, emap.get(brpos.x, brpos.z), brpos.z);

			drawPolygonStart(2, material::TestGrid);
			drawPolygonPoint(tl, vec2f(0.f, 0.f));
			drawPolygonPoint(tr, vec2f(1.f, 0.f));
			drawPolygonPoint(br, vec2f(1.f, 1.f));

			drawPolygonPoint(tl, vec2f(0.f, 0.f));
			drawPolygonPoint(bl, vec2f(0.f, 1.f));
			drawPolygonPoint(br, vec2f(1.f, 1.f));
			drawPolygonEnd();
		}
	}
}
