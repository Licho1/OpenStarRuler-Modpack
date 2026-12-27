# Harness for the decisions of the AI

Runs the decision code of the AI empires without the game, in a small program that contains only the AngelScript engine.
It uses the files of the mod, not a copy: `CombatRules.as` (all numbers), `BattleJudge.as` (which fleets fight, whether they
wait for each other, when they leave, how long the AI needs to react), `Interception.as` (where enemy fleets fly to and when we prepare), `CaptureTeam.as` (which fleets take a planet together), `AttackChoice.as` (which enemy system we attack or raid, and with how many fleets), `SupplyPlan.as` (which planets get the free support ships and the reserve), `FlightPlan.as` (which fleets jump with the FTL that we have) `Recall.as` (when the fleets of an attack come back) and `EmpireEstimate.as` (how strong other empires are, and whether to start a war). `War.as` collects the values for these files and gives the orders.

Check a changed decision here first. Start the games of `Bench/combat` only when the results here are good.

```powershell
pwsh -NoProfile -File Bench\harness\run.ps1 decisions
pwsh -NoProfile -File Bench\harness\run.ps1 fights
pwsh -NoProfile -File Bench\harness\run.ps1 fights regret
pwsh -NoProfile -File Bench\harness\run.ps1 fights sweep
```

| Script | What it does | Time |
|---|---|---|
| decisions | Single decisions with a known right answer, save and load, 20000 random situations with rules that always hold. Exit code 1 when a check fails | 1 s |
| fights | 1500 random sieges, the same for four ways to lead the fleets: stay away, fly in one by one, gather and fight to the end, and the code of the mod | 15 s |
| fights regret | The sieges in which another way was much better, with all decisions of the mod | 15 s |
| fights sweep | The same sieges with one number of `CombatRules.as` changed at a time | 40 s |
| interception | Where an enemy fleet flies to, with 1000 recorded values from real flights and simulated ones: attack, feint, a fleet that flies past, several systems on one line, a fleet that turns around, no sight for a part of the way. Checks that our fleets do not fly back and forth. Exit code 1 when a check fails | 1 s |
| attacks | Single attacks and raids with a known right answer, and one attack on each of 3000 random maps with different ways to choose it. `attacks sweep` changes one number at a time. Exit code 1 when a check fails | 2 s |
| supply | Which planets get the free support ships and the reserve: single cases with a known right answer, and random sieges with the value of the planets that fall for four ways to share the ships. `supply sweep` changes one number at a time. Exit code 1 when a check fails | 1 s |
| recall | Whether the fleets of an attack come back to save one of our planets: single cases with a known right answer. Exit code 1 when a check fails | 10 s |
| recall best | Wars of 40 minutes on 80 random maps against four kinds of enemies (defends, counterattacks, feints, attacks): a fixed limit for the fleets that attack, and all fleets with a way back, with raids of any size or of 70 % at most. For Normal and Hard | 150 s |
| recall wars, recall sweep | The same wars with more details, and with one number changed at a time | 60 s |
| estimate | How strong the fleets of another empire are, and whether to start a war: single cases, and 495 recorded situations from real games with the true strength, compared with the original AI, which knew the exact military. Exit code 1 when a check fails | 1 s |
| defence_plan | Where an AI empire builds its few outposts and Defense Platforms ahead of time: single cases with a known right answer, and 2000 random empires that grow, with the limits for number, place and cost. Exit code 1 when a check fails | 1 s |
| defences | Whether outposts and Defense Platforms that are built ahead of time are worth their price: the military side of one empire for 105 minutes, with attacks, fleets and income from recorded games, and with the missing fleets that the money would have paid for. `defences best` shows how good the conditions have to be before they pay | 100 s |

`build.ps1` compiles `host.cpp` with the AngelScript library of the engine sources (`-EngineSource`, the headless engine worktree by default)
to `.cache\harness\harness.exe`. `run.ps1` does this when it is needed. `-ModDir` tests another copy of `OpenSR`.

`data/military.as` is made by `intel2data.py` from games with a log line for every neighbour (known fleets, icon, points, true strength). The mod does not write this
line, because the AI must not know the true strength.

## The model in defences.as

This is a calculation. The AI builds at most 2 defences (3 above Hard) for the feel of the game, see [Bench/combat](../combat/README.md) for the long games with them.

One empire with 45 planets in 14 systems. How many attacks come, how strong they are, and the fleets and the income of the empire are measured in
120 empires of recorded long games, for minutes 25 to 105. In a second set of runs a player attacks twice as often, with 60 to 140 % of the strength
of all our fleets. The attacker sees the defences and chooses the best target. Money for a defence is missing in the fleets, but fleets that we do
not have also cost no upkeep.

| Hard, minute 25 to 105, 3000 games | Planets lost, AI attacks | Fleets at the end | Planets lost, player attacks | Fleets at the end |
|---|---|---|---|---|
| no defences | 8.0 | 70k | 17.8 | 67k |
| 2 outposts with support ships (540 money, upkeep 30) | 8.0 | 66k | 18.3 | 63k |
| 2 platforms of size 128 (320 money, upkeep 42) | 8.0 | 66k | 18.1 | 64k |
| 2 platforms of size 512 (1280 money, upkeep 84) | 7.9 | 62k | 18.0 | 59k |
| 2 platforms of size 1024 (2560 money, upkeep 118) | 8.0 | 57k | 17.8 | 52k |

More than 2 at a time are worse. For free, 2 platforms of size 512 would still save only 0.6 of 8.0 planets, because an attack at minute 60 has a
strength of about 16000 (size 128: 2000 to 3000) and comes to one of many systems. They pay only when the attacks have half of the strength and
always come to the same system.

Not in the model: the support ships of the planet itself, and a Defense Grid in a fight. A grid costs 340 money and 130 upkeep per budget cycle, as much as a
small fleet, for 250 damage per second, and it does not shoot at a siege without support ships. Only an outpost and a platform of size 128 were measured
in fights, with the technology of the start of the game. The model assumes that larger ones grow in proportion, and later ones like the ships of the fleets.

## The model in fights.as

Strength is sqrt(HP * DPS), so the strengths of fleets can be added. These values come from 74 fights in the game that were fought to the end:

- The winner keeps (1 - (weak / strong)^1.5)^(1/1.5) of its strength. The mean error is 8 % of the strength at the start.
- The luck of a fight changes the odds by a factor with a standard deviation of 0.35 (natural logarithm).
- 4 fleets need about 48 seconds to destroy 2.

Almost all of these fights were between 1.7 to 1 and 3 to 1 and the AI won them. How even fights end is an assumption that follows from the same formula.

One own fleet in the orbit of a planet stops its capture, as in the game. After the gathering a fight begins after 44 seconds and a fleet is in orbit
after 92 seconds. These are the medians of the fights of the game with the straight flight. `run.ps1 fights approach` compares this with fleets that stop at
the edge of the system first (63 and 127 seconds) and with a plan that uses the constant `gatherApproach`. In the model the plan knows the 92 seconds. In the game
the AI calculates its time from the distance and the acceleration of its fleets.

Not in the model: supplies, planets and stations that shoot, the time until a flight speeds up, enemies that move to another system.
The results compare ways to lead the fleets. They do not predict the result of one fight in the game.

`enemyLossWeight` and `retakeValueFactor` are also part of the score, so the sweep cannot tell which values are right. They are decisions about
how the AI should behave: 0.6 means that a planet of little value is relieved from about two times the strength of the enemy, 0.5 means that
a lost planet is worth half when it is taken back.
