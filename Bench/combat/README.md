# Combat benchmark of the AI

Games run without a window, on the test engine. Paths and the engine are the same as for `tools/run-tests.ps1`.
Results go to `.cache/combat` (not in git), raw logs to `C:\temp\osr-combat`.
The games have the limits of `tools/low-load.ps1`: Idle priority, half of the logical processors, at most 4 games over all worktrees together.

## The load of the PC

The scripts use the engine option `--sync-clock` (`run-tests.ps1 -SyncClock`). The game clock then moves in steps of 1/16 second and waits in every
step until the AI, the objects and the projectiles are done. A busy PC makes a game slower, but the AI gets the same number of ticks.
The engine must have this option (Licho1/OpenStarRuler, branch `feature/sync-clock`); give it with `-Engine` if the default engine does not have it.

AI ticks per game minute, 20 game minutes at speed 10 (at speed 1: 5 minutes):

| | Free PC | 48 busy threads on 32 cores |
|---|---|---|
| Speed 1 | 212 | not measured |
| Speed 10 | 121 | 90 and 88 |
| Speed 10 with `--sync-clock` | 214 | 213 and 214 |

Four games at the same time keep speed 10 on 16 logical processors (Ryzen 9 9950X3D, first 5 minutes of the games).

Every game writes `[CLOCK]` lines about the gaps between ticks. All readers (`staged.py`, `multi.py`, `late.py`, `mixed.py`, `analyze.py`) leave out a game with
gaps that are too long, or without these lines, and print its name with the reason. `python Bench\clock.py <files>` checks games by hand.

## Staged fights (about one minute)

One Hard AI against an empire without AI that stands in for a human player. All fleets are equal: one Dreadnaught (size 64) with full support ships.

```powershell
pwsh -NoProfile -File Bench\combat\run.ps1 -Arm base -Count 5 -Scenario piecemeal,fortress
python Bench\combat\staged.py base
```

| Scenario | Situation | A good AI |
|---|---|---|
| counterattack | The human declares war and holds a system next to the AI home with 1 fleet, the AI has 3 | attacks and wins |
| loyal | The same, but the planet has 5 more loyalty, so one fleet does not carry enough supplies to take it | wins, two fleets take the planet together |
| piecemeal | 4 AI fleets start in 4 systems, the target is held by 2 fleets | gathers first, loses about 15 % of its strength |
| together | The same, but all 4 AI fleets start at home. A control for piecemeal | the same |
| fortress | 2 AI fleets are ready, the target is held by 5. 6 more AI fleets have no supplies | does not attack |
| away | The same, but the 5 human fleets leave the target after 60 seconds and come back 60 seconds later | does not attack |
| calloff | Like piecemeal, but 6 more human fleets arrive when the first AI fleet is at the target, and leave after 200 seconds | calls the attack off, attacks again later |
| blind_piecemeal, blind_calloff | The same, but the AI loses sight of the target 60 seconds after the start | the same; in blind_calloff it finds the new fleets only when it enters, and withdraws |
| retreat | 3 AI fleets attack 1 fleet, 8 human fleets arrive 10 seconds after the first shot | gets most of its fleets out |
| defend_weak | 2 human fleets besiege an AI planet, 4 AI fleets are in other systems | wins with small losses |
| defend_strong | The same with 8 human fleets | keeps its fleets, gives the planet up |
| defend_second | 3 human fleets besiege an AI planet, 2 AI fleets are near and 3 are far away | the near fleets wait for the far ones, together they win |
| defend_food | 4 human fleets besiege a food planet of level 0, 4 AI fleets are in other systems | gives the planet up and keeps its fleets |
| defend_chain | the same against a planet of level 3 | gathers and fights for the planet |
| supply_late, supply_strong | Two or four fleets besiege a planet of level 3. No AI fleet is near, but the empire has a defense income of 25 labor per minute and a reserve | keeps the planet with free support ships until its fleets are there |
| travel, chain_travel | The fleets of defend_second and defend_chain, but they fly to the planet from the next system and the AI sees them | gathers its fleets while the enemy is on the way |
| hidden | Like travel, but the AI sees nothing outside its own systems | the same as in defend_second, it has no warning |
| pass | 3 human fleets fly past the system | loses nothing, its fleets go back soon |
| feint | 3 human fleets fly towards the planet and turn back after 45 seconds, three times | the same, and does not react to every feint |
| raid_away | The human holds a cheap planet at the border and a valuable one behind it with 1 fleet. The other 7 fleets are far away. The AI has 6 fleets | raids the valuable planet with a part of its fleets |
| raid_return | The same, but the 7 fleets fly back when the AI arrives | leaves in time, or takes the planet before they come |
| raid_home | The same, but the 7 fleets are next to the valuable planet | does not raid |
| recall_strike | The human has 3 fleets next to a valuable planet of the AI and attacks it when the fleets of the AI are at the target | comes back in time, or finishes the capture first |
| recall_bluff | The same, but the 3 fleets turn back after 40 seconds, three times | goes on with its attack |
| multi_one | The human attacks a planet of level 3 with 4 fleets. The AI has 3 fleets at home and 3 far away. The planet holds for about 4 minutes | saves the planet |
| multi_any | The same with a planet of level 1 or 3 that holds for a random time | saves it, or takes it back |
| multi_two, multi_three | 2 or 3 systems are attacked at the same moment with 4 fleets each. The planets have level 3 and 1 | sends its fleets to the most valuable planet and does not change the goal |
| multi_near | The same with 2 systems, and all AI fleets are near | the same |
| multi_home | The same, but one of the 2 systems is the home of the AI | saves its home |
| multi_split | 2 systems with a planet of level 3, 2 fleets each | divides its fleets |

`save` is piecemeal with a save when the first AI fleet is at the target, `save_defend` is defend_weak with a save while the AI gathers to relieve its planet.
`run.ps1` then loads the save in a second run (`loaded`, `loaded_defend`) and checks that the fleets still enter together. `-LoadModpackDir` loads it with another version of the mod, for saves made before a change.
`-Difficulty 0..3` sets the difficulty of the AI (default 2, Hard).

### Two versions on the same map

Maps are random, and they change the result of a fight more than most changes of the AI. `paired.ps1` plays the start once, saves the game before
the war begins, and lets every version continue from this save. It works with the `multi_` scenarios, which always last 1000 seconds.

```powershell
pwsh -NoProfile -File Bench\combat\paired.ps1 -Arms "old=C:\temp\old\OpenSR","new=C:\temp\new\OpenSR" -Scenario multi_any,multi_two -Count 5 -Engine <headless exe>
python Bench\combat\multi.py old new
```

One pair needs about 2 minutes. Chance still plays a part: the same version played twice from one save lost 0 and 2 fleets. A difference of 10 % of the
planets needs more than 40 pairs.

## Late games (110 game minutes, about 11 minutes with 2 games at once)

Five AI empires play against each other. `late.as` writes `[LATE]` lines about every empire once a minute: economy, research, planets, fleets,
buildings, artifacts. `late.py` makes tables from them, one column per 15 game minutes. Results are in `.cache/combat/late`.

```powershell
pwsh -NoProfile -File Bench\combat\run.ps1 -Arm base -Count 3 -Late -AiLog -Timeout 3600
python Bench\combat\late.py .cache\combat\late\base-*.txt
```

One game says little, because five empires in one game depend on each other. Compare at least three games.

### Mixed games: new and old AI in one galaxy

Random maps change the results of long games more than most changes of the AI. To compare two versions, let
them play in the same game. Make two copies of `OpenSR` with the new code, in which some empires switch it off in `AI::init` of `WeaselAI.as`
(`if(emp.index % 2 == 0) behavior.recallFleets = false;`): the empires 1, 3 and 5 in copy A, the empires 2 and 4 in copy B
(`emp.index % 2 == 1`). Play the same number of games with both and at least 8 in total.

```powershell
pwsh -NoProfile -File Bench\combat\run.ps1 -Arm A -Count 4 -Max 2 -Late -AiLog -Timeout 3600 -ModpackDir C:\temp\copyA\OpenSR
pwsh -NoProfile -File Bench\combat\run.ps1 -Arm B -Count 4 -Max 2 -Late -AiLog -Timeout 3600 -ModpackDir C:\temp\copyB\OpenSR
python Bench\combat\mixed.py .cache\combat\late\A .cache\combat\late\B
```

### The late game changes together

Mixed games on commit 455abcf. New: supply of attacked planets (#66), attacks with all fleets, a longer reach and the recall (#70). Old: all
of this switched off. Average per empire at minute 105, new / old:

| Game | Planets | Fleet strength | Attacks | Fleets lost |
|---|---|---|---|---|
| Hard A-1 | 52 / 46 | 84k / 97k | 2.5 / 4.7 | 1.5 / 1.0 |
| Hard A-2 | 43 / 52 | 33k / 87k | 1.0 / 3.3 | 0.5 / 0.3 |
| Hard B-1 | 50 / 50 | 52k / 76k | 6.3 / 3.0 | 1.7 / 1.0 |
| Hard B-2 | 58 / 27 | 114k / 19k | 12.0 / 2.5 | 1.3 / 2.0 |
| Normal A-1 | 42 / 47 | 38k / 87k | 2.5 / 3.7 | 3.5 / 1.0 |
| Normal A-2 | 50 / 41 | 107k / 68k | 6.0 / 2.3 | 0.5 / 2.0 |
| Normal B-1 | 45 / 44 | 27k / 67k | 3.3 / 3.0 | 3.7 / 0.5 |
| Normal B-2 | 61 / 29 | 95k / 34k | 5.0 / 0.5 | 0.3 / 2.0 |
| Mean | 50 / 42 | 69k / 67k | 4.8 / 2.9 | 1.6 / 1.2 |

The new empires attack more. For each attack they lose about as many fleets as the old ones (0.34 / 0.43). In B-2 on Hard and Normal they are far ahead at the end. In most other games they have weaker
fleets than the old ones: stronger fleets in only 3 of 8 games. So the changes are not a proven gain in games between AI empires. What they do
against a player is measured in the staged fights.

### The straight flight to an attacked planet

Fleets that gathered to defend fly straight into the orbit of the planet, because only a fleet in orbit stops the capture. They jump with FTL only when all
of them can, and the plan uses the calculated flight time. `straightRelief` in `WeaselAI.as` turns this off; then the fleets stop at the edge of the system first.

Paired staged fights on Hard, off / on, both sides on commit 168cc51. The enemy is scripted and does not react like a human player.

**Measured:** the capture stops 92 seconds after the gathering, not 127 (medians).

**Not proven:** that the AI holds more planets or loses fewer fleets. The numbers are totals of all fights:

| Attacked systems | Pairs | Planets held | Income kept | AI fleets lost |
|---|---|---|---|---|
| 1 (multi_any) | 12 | 12 / 12 of 12 | 84 / 86 % | 4 / 7 |
| 2, all fleets near (multi_near) | 14 | 15 / 23 of 28 | 68 / 76 % | 6 / 2 |
| 2 (multi_two) | 14 | 15 / 15 of 28 | 56 / 66 % | 4 / 2 |
| 3 (multi_three) | 14 | 16 / 17 of 42 | 56 / 55 % | 14 / 8 |

For the 42 pairs with 2 or 3 attacked systems the planets are 46 / 55 of 98 (p = 0.15) and the lost fleets 24 / 12 (p = 0.13). The limit for a use in the mod
was p = 0.05, set after the first 18 of these pairs and before the last 24. It was not met. With one attacked system the AI lost more fleets, 4 / 7.
9 pairs with an earlier state of the code, where single fleets jumped ahead of the group, are not in the table: planets 10 / 12 of 18, lost fleets 4 / 4.

The mod uses it because the faster relief itself is certain and the change is easy to take back.

In the harness it is almost never better to go in without a gathering when the planet falls first, so the AI does not do that.

### Defences at valuable planets ahead of time

The AI builds a few outposts and Defense Platforms at its most valuable planets before an enemy comes. **This is for the feel of the game, not a proven
gain:** the calculation `defences` in [Bench/harness](../harness/README.md) says that they do not save planets and cost about 5 % of the fleets.
`defencesAhead` in `WeaselAI.as` turns this off, the limits are in `CombatRules.as`.

- At most 1 on Easy, 2 on Normal and Hard, 3 above. Their upkeep is at most 5 % of the upkeep of the fleets (8 % for the first one).
- Outposts for the territory count when they stand at such a place, but they leave room for one platform.
- Flagships and colonies come first. On Hard the defence comes before the support ships, on Easy and Normal it waits for the second half of the budget
  cycle, because there it could take the money of the next flagship. With the rule of Hard the fleets on Normal were 18 % weaker (8 mixed games).
- Nothing is ordered while an enemy is in one of our systems or flies to it.

Mixed games, average per empire, with / without the defences. Hard: 4 games on commit 22ebd82. Normal: 8 games on commit 4680210.

| Minute | Hard, fleet strength | Hard, empires with a defended valuable planet | Normal, fleet strength | Normal, empires with a defended valuable planet | Normal, empires with a platform |
|---|---|---|---|---|---|
| 45 | 18k / 14k | 4 / 0 of 10 | 14k / 15k | 4 / 0 of 20 | 1 / 0 of 20 |
| 60 | 34k / 28k | 8 / 2 of 10 | 31k / 32k | 11 / 5 of 20 | 4 / 0 of 20 |
| 75 | 55k / 42k | 9 / 4 of 10 | 52k / 52k | 13 / 8 of 20 | 9 / 0 of 20 |
| 90 | 76k / 53k | 10 / 4 of 10 | 61k / 65k | 15 / 10 of 20 | 13 / 0 of 20 |
| 105 | 86k / 63k | 10 / 5 of 10 | 73k / 69k | 13 / 11 of 20 | 12 / 0 of 20 |

Defended means an outpost or an armed station in the orbit of a planet of level 2 or more, or of the home planet. Outposts for the territory count on both sides.
Without the defences no empire has an armed station.

What these games can show:

- Normal: no large loss of fleets. The standard error of the difference at minute 105 is 11k.
- Hard: only that there is no very large loss, and no gain either. The empires with the defences were already 37 % stronger at minute 25, before the first
  defence, and the standard error at minute 105 is 28k.
- The number of defended valuable planets per empire is about the same on Normal with and without the defences from minute 75 on (1.4 / 1.4, at minute 105 2.1 / 1.9).
  The change is that more empires have at least one, and that there are platforms.
- An order that found no money or no factory is tried again after a minute. The games on Hard were played without this.
- Easy, and difficulties above Hard with 3 defences, were not played.

### Tried, and not used

What the results are based on, and what they cannot show:

| Idea | Measured in | Limits |
|---|---|---|
| Research by value, spending all money on Normal | long games between AI empires (110 game minutes, mixed) | 8 games or fewer, no human player. Averages per empire at minute 105, new against old, both sides on commit 4a0f371 |
| Full support ships before a far attack | counted in the long games of the fleet recall, not built | no fights |
| Support Station from the artifact | staged sieges | 5 fights per side |
| Sharing fleets | staged fights, one AI against a scripted enemy with equal fleets of size 64 | the enemy does not react like a human player, only Hard was measured |

The branch `feature/share-defenders` is on GitHub. The other branches named here are only on the PC where the games ran.

- **Research by value** (branch `feature/research-choice`): the AI chooses technologies by what they are worth for its planets and fleets, not with
  fixed weights. 4 games on Hard: 50.2 against 51.0 planets, fleet strength 87k against 76k. 4 games on Normal: 45.1 against 50.4 planets, 87k
  against 84k. More planets in 1 of 8 games, stronger fleets in 4 of 8.
- **Spending all money on Normal** (branch `feature/late-money`): the AI pays for its flagships first and spends what is left late in the game.
  6 games on Normal: 45.5 against 46.6 planets, fleet strength 64k against 82k, stronger in 1 of 6 games, and the same money left (485 against
  501). Upkeep takes about 90 % of the income then, so the upkeep limits the fleets and not the money. 2 games on Hard: one better, one worse.
- **Full support ships before a far attack:** in the mixed games of the fleet recall 33 % of the fleets on Hard had less than 90 % of their
  support ships, against 26 % with the old code (Normal: 18 against 15 %). Fleets that fly or fight are as full as before, only resting fleets
  are emptier, so a rule for the attack changes little. More support ships also cost upkeep.
- **Support Station from the artifact** (branch `feature/artifacts`): in staged sieges the AI built it in 5 of 5, and won 2 of 5. Without it
  the AI won 5 of 5.
- **Sharing fleets between two attacked systems** (branch `feature/share-defenders`): fleets leave one defence for another only when that is
  worth more in total. Staged fights on Hard with 2 or 3 attacked systems, both sides on commit 99f1317, on different maps: 27 of 44 planets held
  in 20 fights and 27 of 42 in 19 fights with two versions of the rule, 23 of 44 in 20 fights without it. The AI got 75, 71 and 70 % of the income
  of the attacked planets. The fleets changed their goal 8.9, 12.2 and 9.7 times per fight. No difference is larger than chance. The harness of
  this branch (`sharing`) promises a clearly better result also with the measured flight times, so it cannot decide this question.

## Peace

The peace scenarios print one `PEACE` line instead of a fight result. Run them with `-Behavior Default`:

| Scenario | Situation 30 seconds after the human declared war | A good AI |
|---|---|---|
| peace_lost | The human took an AI planet, the AI has 3 fleets, the human 1. The human offers peace | refuses |
| peace_weak | The same with 1 AI fleet against 3 | accepts |
| peace_calm | 3 AI fleets against 1, nobody lost a planet | accepts |

Run at most 6 games at once. With 10 games the computer is fully loaded, the AI reacts later and the results are not comparable.
To compare a change, run the same scenarios with `-ModpackDir <other OpenSR folder> -Arm <name>` and then `staged.py base <name>`.
`-Behavior Default` or `Passive` changes the AI option of the game setup, which is Aggressive otherwise.
`-AiLog` adds the messages of the AI about its war decisions.

The travel scenarios also print `FLOWN`, the distance that all AI fleets flew together.

SUPPORT lines report support ships of the AI that disappear outside of a fight. There should be none.

Test a changed decision with [Bench/harness](../harness/README.md) first. It needs seconds and no game.

## Natural games (about 7 minutes)

Five Hard AIs, 75 systems, 45 game minutes. `-Aggressive` sets the option Aggressive of the game setup for all of them.

```powershell
pwsh -NoProfile -File Bench\combat\run.ps1 -Arm base -Count 3
python Bench\combat\analyze.py .cache\combat\natural
```
