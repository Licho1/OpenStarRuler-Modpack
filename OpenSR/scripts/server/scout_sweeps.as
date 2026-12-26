import saving;
import systems;

//Foggy systems that scouts of an empire have flown through completely
//(Region::SweptMask), and foggy systems where unseen enemies shot at a scout
//(Region::FogDangerMask). AutoExploreOrder sets both. They are saved here and not in the
//region, so saves without this block still load.

const uint SWEEPS_VERSION = 1;

void save(SaveFile& file) {
	uint version = SWEEPS_VERSION;
	file << version;
	array<Region@> marked;
	for(uint i = 0, cnt = systemCount; i < cnt; ++i) {
		Region@ reg = getSystem(i).object;
		if(reg !is null && (reg.SweptMask.value != 0 || reg.FogDangerMask.value != 0))
			marked.insertLast(reg);
	}
	uint count = marked.length;
	file << count;
	for(uint i = 0; i < count; ++i) {
		file << marked[i];
		file << marked[i].SweptMask.value;
		file << marked[i].FogDangerMask.value;
	}
}

void load(SaveFile& file) {
	uint version = 0, count = 0;
	file >> version;
	file >> count;
	for(uint i = 0; i < count; ++i) {
		Region@ reg;
		int swept = 0, danger = 0;
		file >> reg;
		file >> swept;
		file >> danger;
		if(reg !is null) {
			reg.SweptMask.value = swept;
			reg.FogDangerMask.value = danger;
		}
	}
}
