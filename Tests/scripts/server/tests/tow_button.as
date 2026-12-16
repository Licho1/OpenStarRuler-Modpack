// A selected artifact or asteroid shows the "Tow to..." button in its info bar.
// Run with the filter "tow_button": the client part (scripts/client/test_camera.as)
// selects the focused object and checks for the button.
import artifacts;
import cargo;
import Artifact@ createArtifact(const vec3d&, const ArtifactType@, Region@ region = null) from "objects.Artifact";
import Asteroid@ createAsteroid(const vec3d&, Region@ region = null, bool delay = false) from "objects.Asteroid";

Object@ shown;
double shownAt = -1;

bool showObject(Object@ obj, double elapsed, const string& shot) {
	if(shownAt < 0) {
		@shown = obj;
		testFocusCamera(obj, 120.0);
		shownAt = elapsed;
		return false;
	}
	if(elapsed - shownAt < 3.0)
		return false;
	testScreenshot(shot);
	shownAt = -1;
	return true;
}

Object@ artifact;
bool test_tow_button_artifact(double elapsed) {
	if(artifact is null) {
		Planet@ home = playerEmpire.planetList[0];
		@artifact = createArtifact(home.position + vec3d(home.radius + 250.0, 0, 0), getArtifactType("Comet"), home.region);
		return false;
	}
	return showObject(artifact, elapsed, "tow_button_artifact");
}

Object@ asteroid;
bool test_tow_button_asteroid(double elapsed) {
	if(asteroid is null) {
		Planet@ home = playerEmpire.planetList[0];
		Asteroid@ roid = createAsteroid(home.position + vec3d(-(home.radius + 250.0), 0, 0), home.region);
		roid.addCargo(getCargoType("Ore").id, 1000.0);
		@asteroid = roid;
		return false;
	}
	return showObject(asteroid, elapsed, "tow_button_asteroid");
}
