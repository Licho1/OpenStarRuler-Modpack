// canPay() agrees with consumeBudget(), also when the empire is in debt: menus, dialogs and the
// AI ask canPay(), the server takes the money with consumeBudget().
// Run it with: .\tools\run-tests.ps1 -Filter "can_pay.*"
// The right-click menu of an empire in debt is in tests/build_menu.as (menu_in_debt).
import empire_state;
#include "shadow/components/ResourceManager.as"

const array<int> REMAINING = {700, 1, 0, -1, -400, -1000, -2500};
const array<int> NEXT_BUDGET = {2000, 301, 1, 0, -200};
const array<int> BONUS = {0, 250, 5000};

//The budget that is left now, the estimated next budget and the bonus part of the budget
void setBudget(int remaining, int nextBudget, int bonus) {
	playerEmpire.addBonusBudget(bonus - playerEmpire.BonusBudget);
	playerEmpire.modRemainingBudget(remaining - playerEmpire.RemainingBudget);
	playerEmpire.modForwardBudget(nextBudget - playerEmpire.EstNextBudget);
}

bool isBudget(int remaining, int nextBudget, int bonus) {
	return playerEmpire.RemainingBudget == remaining && playerEmpire.EstNextBudget == nextBudget
		&& playerEmpire.BonusBudget == bonus;
}

//The empire as a client of a multiplayer game knows it. A test game has no such client, so the
//test fills the same fields that the client gets from the server.
ResourceManager@ getClientSide() {
	ResourceManager client;
	client.Budget_Total = playerEmpire.TotalBudget;
	client.Maintenance = playerEmpire.MaintenanceBudget;
	client.Budget_Remaining = playerEmpire.RemainingBudget;
	client.Budget_Forward = playerEmpire.ForwardBudget;
	client.Budget_Bonus = playerEmpire.BonusBudget;
	client.Borrow_Rate = playerEmpire.BorrowRate;
	return client;
}

bool test_agrees_with_server(double elapsed) {
	if(playerEmpire.planetCount == 0)
		return elapsed > 30.0;
	if(elapsed < 2.0 || !hasBudgetTime(20.0))
		return false;
	takeEmpireState(1000);
	int bonusBefore = playerEmpire.BonusBudget;
	int forwardBefore = playerEmpire.ForwardBudget;
	uint compared = 0, borrowedInDebt = 0;

	//All in one tick, so nothing else changes the budget
	for(uint r = 0; r < REMAINING.length; ++r) {
		for(uint n = 0; n < NEXT_BUDGET.length; ++n) {
			for(uint b = 0; b < BONUS.length; ++b) {
				int remaining = REMAINING[r], nextBudget = NEXT_BUDGET[n], bonus = BONUS[b];
				string state = "remaining " + remaining + ", next " + nextBudget + ", bonus " + bonus;

				//The highest price that the server accepts
				int low = 0, high = 10000;
				while(high - low > 1) {
					int mid = (low + high) / 2;
					setBudget(remaining, nextBudget, bonus);
					if(playerEmpire.consumeBudget(mid, true) != -1)
						low = mid;
					else
						high = mid;
				}
				if(remaining > 0)
					testCheck(low >= remaining, state + ": the server accepts what is left: " + low);
				if(remaining < 0 && low > 0)
					borrowedInDebt += 1;

				array<int> prices = {0, 1, low / 2, low - 1, low, low + 1, low + 2, low * 2 + 10};
				for(uint i = 0; i < prices.length; ++i) {
					int price = max(prices[i], 0);
					setBudget(remaining, nextBudget, bonus);
					if(!isBudget(remaining, nextBudget, bonus)) {
						testFail(state + ": the budget is not set");
						restoreEmpireState();
						return true;
					}
					bool can = playerEmpire.canPay(price);
					bool clientCan = getClientSide().canPay(price);
					bool accepted = playerEmpire.consumeBudget(price, true) != -1;
					if(price == low || price == low + 1)
						testCheck(accepted == (price == low), state + ": " + low + " is the limit of the server");
					if(can != accepted || clientCan != accepted)
						testFail(state + ", price " + price + ": server accepts " + accepted + ", canPay " + can
							+ ", canPay of a multiplayer client " + clientCan);
					compared += 1;
				}
			}
		}
	}
	testLog("compared " + compared + " prices, " + borrowedInDebt + " budgets in debt can still borrow");
	testCheck(borrowedInDebt > 0, "some of the budgets in debt can still borrow");

	setBudget(0, 0, bonusBefore);
	playerEmpire.modForwardBudget(forwardBefore - playerEmpire.ForwardBudget);
	restoreEmpireState();
	testCheck(playerEmpire.BonusBudget == bonusBefore && playerEmpire.ForwardBudget == forwardBefore, "the budget is given back");
	return true;
}
