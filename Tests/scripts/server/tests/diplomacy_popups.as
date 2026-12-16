// Screenshots of the diplomacy popups (war declaration and peace offer),
// which show the other empire's portrait, flag and name.
// The popups are made by OpenSR/scripts/gui/notifications/diplomacy_alerts.as.
from warandpeace import declareWar;
from influence_global import sendPeaceOffer;

Empire@ popupEmpire;
uint popupStep = 0;
double popupStepAt = 0.0;

Empire@ findOtherMajor() {
	for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
		Empire@ emp = getEmpire(i);
		if(emp !is null && emp.valid && emp.major && emp !is playerEmpire)
			return emp;
	}
	return null;
}

void nextStep(double elapsed) {
	popupStep += 1;
	popupStepAt = elapsed;
}

bool test_war_and_peace_popups(double elapsed) {
	if(elapsed > 60.0) {
		testFail("timed out in step " + popupStep);
		return true;
	}
	double inStep = elapsed - popupStepAt;

	switch(popupStep) {
		case 0: {
			@popupEmpire = findOtherMajor();
			if(popupEmpire is null) {
				testFail("no other major empire");
				return true;
			}
			testLog("other empire: " + popupEmpire.name);
			// Known to each other and at peace, so a war is new for the client
			popupEmpire.ContactMask |= playerEmpire.mask;
			playerEmpire.ContactMask |= popupEmpire.mask;
			popupEmpire.setHostile(playerEmpire, false);
			playerEmpire.setHostile(popupEmpire, false);
			nextStep(elapsed);
		} break;
		case 1:
			// Let the client see the peaceful state first
			if(inStep < 3.0)
				return false;
			declareWar(popupEmpire, playerEmpire);
			testCheck(playerEmpire.isHostile(popupEmpire), "player is at war after the declaration");
			nextStep(elapsed);
		break;
		case 2:
			// The war popup waits 1.5 s for the war notification
			if(inStep < 4.0)
				return false;
			testScreenshot("diplomacy_war_popup");
			nextStep(elapsed);
		break;
		case 3:
			if(inStep < 1.0)
				return false;
			sendPeaceOffer(popupEmpire, playerEmpire);
			nextStep(elapsed);
		break;
		case 4:
			if(inStep < 3.0)
				return false;
			testScreenshot("diplomacy_peace_popup");
			nextStep(elapsed);
		break;
		case 5:
			// Wait one more moment so the last screenshot is saved
			return inStep >= 1.0;
	}
	return false;
}
