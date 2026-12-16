import influence;

//Side the empire has spent influence on: 1 for, -1 against, 0 none.
//Starting the vote counts as support.
int getVoteStance(const InfluenceVote@ vote, Empire@ emp) {
	if(vote is null || emp is null || !emp.valid)
		return 0;
	int amount = vote.getVoteFrom(emp);
	if(amount > 0)
		return 1;
	if(amount < 0)
		return -1;
	if(vote.startedBy is emp)
		return 1;
	return 0;
}

//True if the empire has spent influence on this active vote and the vote
//currently goes against its side. A tie counts as failing.
bool isVoteLosingFor(const InfluenceVote@ vote, Empire@ emp) {
	if(vote is null || !vote.active)
		return false;
	int stance = getVoteStance(vote, emp);
	if(stance > 0)
		return vote.totalFor <= vote.totalAgainst;
	if(stance < 0)
		return vote.totalFor > vote.totalAgainst;
	return false;
}
