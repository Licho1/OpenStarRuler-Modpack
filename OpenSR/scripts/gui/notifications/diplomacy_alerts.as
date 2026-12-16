//Popups for critical diplomacy events and alerts for votes the player is losing.
//
// - War: a popup when the player becomes hostile with a major empire it already
//   had contact with. This covers direct declarations and wars started by treaties.
//   The player's own declaration from the diplomacy tab gives no popup.
// - Peace offers and surrender offers or demands: a popup with Later / Accept / Decline.
// - Votes: when the player has spent influence on a vote and the vote turns against
//   their side, the vote notification is shown again at the top and flashes.
import notifications;
import influence;
import util.formatting;
import vote_stance;
import dialogs.QuestionDialog;
import notifications.empire_popup;
from dialog import addDialog;

import tabs.tabbar;
import Tab@ createDiplomacyTab() from "tabs.DiplomacyTab";
import void alertLosingVote(uint voteId, bool playSound) from "notifications.notifications";

const double WAR_POPUP_DELAY = 1.5;
const double WAR_NOTIFY_MATCH = 30.0;
const double OWN_WAR_GRACE = 10.0;
const double VOTE_WATCH_INTERVAL = 2.0;

double minGameTime = 0.0;
uint nextNotify = 0;

bool warWatchInit = false;
uint knownHostile = 0;
uint knownContact = 0;
array<double> warPendingSince;
array<double> warNotifiedAt;
array<double> ownWarAt;
array<EmpirePopupDialog@> warPopups;
array<EmpirePopupDialog@> treatyPopups;
array<int> treatyPopupIds;

double voteWatchTimer = 0.0;
bool voteWatchInit = false;
InfluenceVote[] watchedVotes;
array<uint> losingVoteIds;

void init() {
	minGameTime = gameTime;
}

void sizeWarState() {
	uint cnt = getEmpireCount();
	if(warPendingSince.length == cnt)
		return;
	warPendingSince.length = cnt;
	warNotifiedAt.length = cnt;
	ownWarAt.length = cnt;
	warPopups.length = cnt;
	for(uint i = 0; i < cnt; ++i) {
		warPendingSince[i] = -1.0;
		warNotifiedAt[i] = -1000.0;
		ownWarAt[i] = -1000.0;
	}
}

//Called by the diplomacy tab when the player declares war, so the
//player does not get a popup about their own declaration.
void markOwnWarDeclaration(Empire@ emp) {
	if(emp is null || !emp.valid)
		return;
	sizeWarState();
	ownWarAt[emp.index] = frameTime;
}

void openDiplomacyTab() {
	Tab@ tb = findTab(TC_Diplomacy);
	if(tb is null)
		@tb = newTab(createDiplomacyTab());
	switchToTab(tb);
}

// {{{ War popup
class WarPopupCallback : QuestionDialogCallback {
	void questionCallback(QuestionDialog@ dialog, int answer) {
		if(answer == 1)
			openDiplomacyTab();
	}
};

void showWarPopup(Empire@ emp, bool declaredByThem) {
	EmpirePopupDialog@ prev = warPopups[emp.index];
	if(prev !is null && !prev.Closed)
		return;

	string text = format(declaredByThem ? locale::POPUP_WAR_DECLARED : locale::POPUP_WAR_STARTED,
			formatEmpireName(emp));
	EmpirePopupDialog dlg(locale::POPUP_WAR_TITLE, emp, text, WarPopupCallback(), Color(0xe00000ff));
	dlg.addButton(locale::POPUP_OK);
	dlg.addButton(locale::POPUP_OPEN_DIPLOMACY);
	addDialog(dlg);
	@warPopups[emp.index] = dlg;
}

void updateWarWatch() {
	Empire@ pl = playerEmpire;
	if(pl is null || !pl.valid)
		return;
	sizeWarState();

	uint contact = pl.ContactMask.value;
	uint hostile = 0;
	for(uint i = 0, cnt = getEmpireCount(); i < cnt; ++i) {
		Empire@ other = getEmpire(i);
		if(other is null || other is pl || !other.valid || !other.major)
			continue;

		bool hostileNow = pl.isHostile(other);
		if(!hostileNow) {
			warPendingSince[i] = -1.0;
			continue;
		}
		hostile |= other.mask;

		bool hadContact = knownContact & other.mask != 0;
		bool wasHostile = knownHostile & other.mask != 0;
		if(warWatchInit && hadContact && !wasHostile) {
			if(frameTime - ownWarAt[i] > OWN_WAR_GRACE)
				warPendingSince[i] = frameTime;
		}

		//Wait a moment, so the war notification from the server can arrive
		//and tell us whether they declared war on us.
		if(warPendingSince[i] >= 0.0 && frameTime - warPendingSince[i] >= WAR_POPUP_DELAY) {
			warPendingSince[i] = -1.0;
			showWarPopup(other, frameTime - warNotifiedAt[i] < WAR_NOTIFY_MATCH);
		}
	}

	knownHostile = hostile;
	knownContact = contact;
	warWatchInit = true;
}
// }}}
// {{{ Treaty popup
class TreatyPopupCallback : QuestionDialogCallback {
	int treatyId;
	bool permanent;

	TreatyPopupCallback(int id, bool isPermanent) {
		treatyId = id;
		permanent = isPermanent;
	}

	void questionCallback(QuestionDialog@ dialog, int answer) {
		if(answer == 1) {
			if(permanent) {
				question(locale::PERMANENT_PROMPT,
					locale::JOIN_TREATY, locale::CANCEL,
					TreatyConfirmCallback(treatyId)).titleBox.color = Color(0xe00000ff);
			}
			else {
				joinTreaty(treatyId);
			}
		}
		else if(answer == 2) {
			declineTreaty(treatyId);
		}
	}
};

class TreatyConfirmCallback : QuestionDialogCallback {
	int treatyId;

	TreatyConfirmCallback(int id) {
		treatyId = id;
	}

	void questionCallback(QuestionDialog@ dialog, int answer) {
		if(answer == QA_Yes)
			joinTreaty(treatyId);
	}
};

void showTreatyPopup(TreatyEventNotification@ tn) {
	int id = int(tn.treaty.id);
	for(uint i = 0, cnt = treatyPopups.length; i < cnt; ++i) {
		if(treatyPopups[i].Closed) {
			treatyPopups.removeAt(i);
			treatyPopupIds.removeAt(i);
			--i; --cnt;
			continue;
		}
		if(treatyPopupIds[i] == id)
			return;
	}

	bool subjugate = tn.treaty.hasClause("SubjugateClause");
	string text = format(locale::POPUP_TREATY_FROM, formatEmpireName(tn.empOne));
	text += "\n\n[font=Medium]"+tn.treaty.name+"[/font]";
	if(subjugate && tn.treaty.leader !is null && tn.treaty.leader !is playerEmpire)
		text += "\n\n"+locale::POPUP_VASSAL_WARNING;

	//The first button is the safe choice, so pressing enter does nothing harmful
	EmpirePopupDialog dlg(locale::POPUP_DIPLOMACY_TITLE, tn.empOne, text,
			TreatyPopupCallback(id, tn.treaty.hasClause("ConstClause")));
	dlg.addButton(locale::POPUP_LATER);
	dlg.addButton(locale::ACCEPT, colors::Green);
	dlg.addButton(locale::DECLINE, colors::Red);
	addDialog(dlg);

	treatyPopups.insertLast(dlg);
	treatyPopupIds.insertLast(id);
}
// }}}

void handleNotification(Notification@ n) {
	if(n.time <= minGameTime)
		return;

	if(n.type == NT_WarStatus) {
		WarStatusNotification@ wn = cast<WarStatusNotification>(n);
		if(wn !is null && wn.statusType == WST_War && wn.withEmpire !is null && wn.withEmpire.valid) {
			sizeWarState();
			warNotifiedAt[wn.withEmpire.index] = frameTime;
		}
	}
	else if(n.type == NT_TreatyEvent) {
		TreatyEventNotification@ tn = cast<TreatyEventNotification>(n);
		if(tn is null || tn.eventType != TET_Invite || tn.empTwo !is playerEmpire)
			return;
		if(tn.treaty.hasClause("PeaceClause") || tn.treaty.hasClause("SubjugateClause"))
			showTreatyPopup(tn);
	}
}

void updateNotifications() {
	uint latest = playerEmpire.notificationCount;
	if(latest == nextNotify)
		return;

	array<Notification@> list;
	receiveNotifications(list, playerEmpire.getNotifications(100, nextNotify, false));
	nextNotify = latest;
	for(uint i = 0, cnt = list.length; i < cnt; ++i)
		handleNotification(list[i]);
}

void updateVoteWatch(double time) {
	voteWatchTimer -= time;
	if(voteWatchTimer > 0.0)
		return;
	voteWatchTimer = VOTE_WATCH_INTERVAL;

	watchedVotes.syncFrom(getActiveInfluenceVotes());

	array<uint> nowLosing;
	for(uint i = 0, cnt = watchedVotes.length; i < cnt; ++i) {
		InfluenceVote@ vote = watchedVotes[i];
		if(!isVoteLosingFor(vote, playerEmpire))
			continue;
		nowLosing.insertLast(vote.id);
		if(losingVoteIds.find(vote.id) < 0)
			alertLosingVote(vote.id, voteWatchInit);
	}
	losingVoteIds = nowLosing;
	voteWatchInit = true;
}

void tick(double time) {
	if(playerEmpire is null || !playerEmpire.valid)
		return;
	updateNotifications();
	updateWarWatch();
	updateVoteWatch(time);
}
