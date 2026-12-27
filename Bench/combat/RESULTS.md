# Results

## Raids on weak points

The human holds a cheap planet at the border and a valuable planet behind it with one fleet. Its other 7 fleets are far away, or next to the valuable planet.
The AI has 6 fleets. "Main force" is the distance of the 7 fleets to the valuable planet.

| Scenario | Difficulty | Main force | AI fleets on the raid | Planet taken | AI fleets lost |
|---|---|---|---|---|---|
| raid_away | Hard, 2 games | 64000 | 4 | yes, both | 0 |
| raid_away | Normal | 55400 | 4 | yes | 0 |
| raid_away | Hard | 56000 | 2 | no | 0 |
| raid_return | Hard | 58600 | 2 | no | 0 |
| raid_away | Hard, 4 games | 46700 to 46900 | no raid, or planned in the last minute | | 0 |
| raid_away | Normal | 46900 | no raid | | 0 |
| raid_return | Hard | 46800 | no raid | | 0 |
| raid_home | Hard | 8900 | no raid | | 0 |

At 47000 the main force can be back before the planet falls. In 3 of these 6 games the AI saw a chance of only about 20 % with all its fleets. In the other 3 it had a good
chance only with more fleets than the limit for raids allows. The two raids with 2 fleets started before the other fleets were ready. The planet was settled at the start of
the scenario and its loyalty still grew from 10 to 13 on the way, so the supplies of 2 fleets were not enough.

Games between AI empires, 45 game minutes: 1 raid in 5 games with the option Aggressive (3 on Hard, 2 on Normal), 3 raids in 8 games with the default options on Hard.
An AI at war usually has only one fleet with supplies.
The pause after a raid is about 7 minutes on Hard, 12 on Normal and 20 on Easy (each up to 25 % shorter or longer), and it starts again when the raid ends.
So one AI starts at most 2 raids on the same empire in 10 minutes.

Economy on Hard, 8 games against 8 of master, 45 game minutes: planets -1.0 % (p = 0.76), fleet strength -2.5 % (p = 0.74), number of fleets the same.
At war 2.8 % of the time against 5.2 %, 2.0 wars per game against 2.1.

Economy on Normal, 5 games against 5 without raids, 45 game minutes: planets -0.7 % (p = 0.75), fleet strength -2.4 % (p = 0.62), number of fleets
-8.8 % (p = 0.50). No AI was at war in these 10 games, so there were no raids in them. They show only that the code for raids costs nothing in peace.

## Judging other empires without hidden knowledge

The AI estimates the fleets of another empire from the fleets that it has seen, its points and its military icon. It starts a war when it is
1.2 times as strong and saw at least half of these fleets in the last 10 minutes. When it saw less, it must have looked at half of the known
systems of that empire and be 1.5 times as strong. Until then it sends scouts.

Natural games, 5 AI empires, 45 game minutes. The strength is the true strength of the fleets when the war starts:

| Difficulty | Version | Games | Time at war | Wars per game | Started by the weaker empire | Below 0.8 of the enemy |
|---|---|---|---|---|---|---|
| Hard | master (knows the exact military) | 15 | 6.3 % | 1.9 | 2 of 29 | 0 of 29 |
| Hard | new | 8 | 4.3 % | 1.8 | 2 of 14 | 0 of 14 |
| Normal | master | 4 | 0 % | 0 | | |
| Normal | new | 4 | 0 % | 0 | | |

On Normal no AI started a war in 45 minutes, so these games say nothing about the choice of wars there.
The time at war is between 0 and 32 of 225 empire minutes per game, so 8 games cannot show whether 6.3 % and 4.3 % really differ.

495 recorded situations with a neighbour (`Bench/harness/run.ps1 estimate`). The strength values 1.2 and 1.5 were set with 127 of them:

| Rule | Wants a war | Of these below 0.8 of the enemy |
|---|---|---|
| master | 31 % | 2 % |
| new | 36 % | 4 % |

Economy, new against master, unpaired. Hard, 8 against 16 games: planets -1.6 % (p = 0.60), fleet strength -4.3 % (p = 0.55), number of fleets +1.4 % (p = 0.90).
Normal, 4 against 4 games: planets -4.3 % (p = 0.32), fleet strength -9.5 % (p = 0.39), number of fleets -14.0 % (p = 0.08).

## Fleets that fly to an AI system

The AI follows enemy fleets that it sees and gathers in the threatened system before they arrive (Interception.as, ThreatMap.as). "master" is the
version without it, "interception" is this version. In "chain_travel" the enemy flies about 60 seconds to a valuable planet of the AI, 4 fleets
against 4. In "defend_chain" the enemy starts at the planet, so nobody can see it earlier. Losses are means. At most 2 games ran at the same time,
one of each version.

| Scenario | Difficulty | Version | Keeps the planet | AI fleets there before the planet falls | First AI fleet arrives after, seconds | AI strength lost % | Human strength lost % |
|---|---|---|---|---|---|---|---|
| chain_travel | Hard | master | 2 of 8 | 6 of 8 | 24..225, in one game never | 49 | 60 |
| chain_travel | Hard | interception | 4 of 8 | 8 of 8 | 101..204 | 62 | 62 |
| chain_travel | Normal | master | 0 of 4 | 4 of 4 | 180..204 | 74 | 69 |
| chain_travel | Normal | interception | 3 of 4 | 4 of 4 | 113..117 | 35 | 82 |
| defend_chain | Hard | master | 0 of 8 | 3 of 8 | - | 23 | 6 |
| defend_chain | Hard | interception | 1 of 8 | 3 of 8 | - | 28 | 27 |

- The games on Hard ran before the support ships of pull request 50 were in both versions, and before fleets that fly together counted as one
  group. Two more games of chain_travel on Hard with the final version: kept 1 of 2, fleets there before the fall in both.
- An even fight of 4 fleets against 4 is close to a coin toss. What the change gives is that the fleets are there in time.
- pass (the enemy flies past) and feint (the enemy turns around), 2 games each on Hard with the final version: no fight and no loss, all fleets survive.
- defend_strong (8 fleets against 4), 2 games on Hard: the AI stays away and loses nothing, as before.
- Economy, games of 5 AI empires on Hard, 45 game minutes, 16 pairs of games that ran at the same time: planets -0.9 % (p = 0.67), fleet strength -4.0 %
  (p = 0.60), number of fleets -3.6 % (p = 0.59). None of the differences is significant. Wars take 5 to 6 % of the time in both versions.
  One pair ran with the version before the correction for systems that are created during the game.

## Shared capture

Several fleets take a planet together and share its supply cost (CaptureTeam.as). "weighed" is commit c786a24, "shared" is this version together with
the correction for late support ships. At most 2 games ran at the same time.

| Scenario | Difficulty | Version | Wins the fight | Takes the planet |
|---|---|---|---|---|
| loyal | Hard | weighed | 2 of 2 | 0 of 2 |
| loyal | Hard | shared | 4 of 4 | 4 of 4 |
| loyal | Normal | shared | 2 of 2 | 2 of 2 |
| counterattack | Hard | weighed | 3 of 3 | 2 of 3 |
| counterattack | Hard | shared | 3 of 3 | 3 of 3 |

- One of the "loyal" games and all "Normal" ones ran without the correction for late support ships.
- In 2 of the 3 games of "counterattack" the first fleet stopped its capture for lack of supplies, and the second fleet finished it.
- A capture costs 4000 supplies per point of loyalty. The game takes the supplies from any fleet in orbit that still has some.
- Economy, 10 games per version, 45 game minutes: planets, income, fleet strength and points differ by at most 2.4 % (p = 0.53 or more).
  The games of "shared" started in pairs and the two games of a pair may have the same map, so the test counts them as 5 independent games.
  The games of "weighed" ran two hours earlier, not at the same time.

## Weighed defence and withdrawal

"single" is commit 4c7ef3f, "group" is commit 5e1cfbd: attacks gather, defenders fly in one by one, and no group withdraws. "weighed" is the version that weighs every fight
(BattleJudge.as). At most 2 games ran at the same time. Games where the engine crashed at the start (2 of "weighed", 1 of "group") and games where
the AI had no planet to defend are left out. Median (smallest..largest). "Entry" is the time between the first and the last AI fleet that enters
the target system. Lines with * were measured before the last change (a fleet from the next system waits for the others too).

| Scenario | Difficulty | Version | Fights | AI strength lost % | Human strength lost % | AI fleets lost | Entry, seconds | Planet at the end |
|---|---|---|---|---|---|---|---|---|
| defend_weak | Hard | single | 5 of 5 | 43 (32..96) | 100 (63..100) | 1 (0..3) of 4 | 109 (59..125) | AI 4, human 1 |
| defend_weak | Hard | group | 5 of 5 | 35 (22..100) | 100 (62..100) | 1 (0..4) of 4 | 96 (28..120) | AI 5 |
| defend_weak | Hard | weighed | 3 of 3 | 14 (12..28) | 100 | 0 (0..1) of 4 | 8 (8..9) | AI 3 |
| defend_weak | Hard | weighed * | 4 of 4 | 10 (8..12) | 100 | 0 of 4 | 7 (3..9) | AI 4 |
| defend_weak | Normal | group | 4 of 4 | 24 (15..32) | 100 | 0 of 4 | 54 (26..79) | AI 4 |
| defend_weak | Normal | weighed * | 4 of 4 | 13 (12..16) | 100 | 0 of 4 | 8 (7..9) | AI 4 |
| defend_second | Hard | group | 5 of 5 | 57 (46..61) | 100 | 1 (1..3) of 5 | 106 (66..128) | AI 5 |
| defend_second | Hard | weighed | 5 of 5 | 22 (16..26) | 100 | 0 of 5 | 8 (7..12) | AI 4, human 1 |
| defend_second | Normal | group | 2 of 2 | 40 (34..46) | 100 | 1 of 5 | 103 (83..123) | AI 2 |
| defend_second | Normal | weighed | 4 of 4 | 22 (10..28) | 100 | 0 of 5 | 7 (4..8) | AI 4 |
| defend_chain | Hard | group | 5 of 5 | 100 | 39 (25..44) | 4 of 4 | 40 (16..63) | AI 2, human 3 |
| defend_chain | Hard | weighed | 3 of 5 | 48 (0..86) | 51 (0..100) | 0 (0..2) of 4 | 10 (6..13) | AI 1, human 4 |
| defend_chain | Normal | group | 4 of 4 | 100 | 43 (23..50) | 4 of 4 | 28 (27..44) | human 3, nobody 1 |
| defend_chain | Normal | weighed * | 4 of 4 | 65 (27..86) | 82 (56..100) | 0 (0..2) of 4 | 10 (1..16) | AI 1, human 3 |
| defend_food | Hard | group | 5 of 5 | 100 (88..100) | 36 (29..47) | 4 (3..4) of 4 | 31 (19..54) | human 5 |
| defend_food | Hard | weighed * | 0 of 5 | 0 | 0 | 0 of 4 | - | human 5 |
| defend_food | Normal | group | 4 of 4 | 100 | 30 (23..45) | 4 of 4 | 41 (30..66) | AI 1, human 3 |
| defend_food | Normal | weighed * | 0 of 4 | 0 | 0 | 0 of 4 | - | human 4 |
| defend_strong | Hard | weighed * | 0 of 5 | 0 | 0 | 0 of 4 | - | human 5 |
| defend_strong | Normal | group | 4 of 4 | 100 | 6 (4..8) | 4 of 4 | 56 (30..152) | human 4 |
| defend_strong | Normal | weighed * | 0 of 4 | 0 | 0 | 0 of 4 | - | human 4 |
| retreat | Hard | weighed * | 4 of 4 | 8 (1..31) | not measured | 0 (0..1) of 3 | 0 (0..2) | human 4 |
| retreat | Normal | group | 4 of 4 | 100 | not measured | 3 of 3 | 59 (55..70) | human 4 |
| retreat | Normal | weighed * | 4 of 4 | 51 (35..66) | not measured | 2 (0..2) of 3 | 1 (0..1) | human 4 |
| blind_calloff | Hard | weighed * | 4 of 4 | 40 (28..74) | not measured | 2 (1..3) of 4 | 5 (0..8) | AI 1, human 3 |
| piecemeal | Hard | weighed * | 3 of 3 | 16 (6..30) | 100 | 0 (0..1) of 4 | 8 (8..12) | AI 3 |
| together | Hard | weighed * | 3 of 3 | 23 (6..28) | 100 | 0 (0..1) of 4 | 2 (1..7) | AI 3 |
| calloff | Hard | weighed * | 3 of 3 | 27 (26..30) | not measured | 1 (0..1) of 4 | 2 (0..4) | AI 3 |
| blind_piecemeal | Hard | weighed * | 3 of 3 | 26 (22..32) | 100 | 1 (0..1) of 4 | 7 (7..11) | AI 3 |
| away | Hard | weighed * | 0 of 3 | 0 | 0 | 0 | - | human 3 |
| fortress | Hard | weighed * | 0 of 3 | 0 | 0 | 0 | - | human 3 |
| counterattack | Hard | group | 6 of 6 | 8 (4..11) | 100 | 0 of 3 | 2 (1..4) | AI 6 |
| counterattack | Hard | weighed | 3 of 3 | 2 (1..7) | 100 | 0 of 3 | 0 (0..1) | AI 2, human 1 |
| counterattack | Hard, Default | weighed | 2 of 2 | 21 (16..26) | 100 | 0 (0..1) of 3 | 0 | AI 2 |
| counterattack | Hard, Passive | weighed | 2 of 2 | 6 (5..8) | 100 | 0 of 3 | 0 | AI 2 |

The next section has "group" on Hard for defend_strong, retreat, blind_calloff and the other attacks. Those games ran with up to 6 at the same time,
so small differences to this table mean nothing. Not measured: blind_calloff on Normal, and any fight on Easy or above Hard.

- The AI keeps its fleets where "group" lost them all. The price: in an even fight for a valuable planet (defend_chain) it turns back when
  the attacker is stronger than the gathered fleets, so it keeps the planet less often on Hard (1 of 5, "group" 2 of 5; too few games to be sure). The planet falls after 60 to 87 seconds and the gathering takes about 125, so the AI has to
  take the planet back. In the games where it turned back, the enemy strength that it saw had risen from 20.7k to 25.8k (HP * DPS) by then.
- A planet that is worth less than the fleets (defend_food, defend_strong) is given up.
- Peace offers with the option Default, 2 games per scenario: peace_lost is refused, peace_weak and peace_calm are accepted.
- Saves of both older versions and of this version load and continue, one game each during an attack and during a defence. Fleets that an
  older version sent out one by one before the save still arrive one by one.
- Gap: AI fleets that win the fight sometimes do not take the planet. One cause is found, in the 2 games where the test logged loyalty and supplies.
  A capture costs 4000 supplies per point of loyalty, and the AI starts it only
  when one fleet has 1.5 times that. The fleets in the test carry 33500: enough for loyalty 5 only when they are almost full, never for loyalty 6.
  It does not count the other fleets in orbit, although they share the cost. The older versions have the same rule. See "Shared capture".

Economy, games of 5 AI empires, 45 game minutes, 10 games of "weighed" and 10 of "group" at the same time: planets, income, fleet strength and
points differ by at most 3 % (p = 0.53 or more).

Support ships that are lost in open space: the test logs every support ship of the AI that is lost outside of a fight, 15 cases. In 13 cases the
ship was cut off because it was about 2500 units or more behind its flagship in another region (9 cases in older versions, 4 in "weighed").
In 12 of these 13 it had joined the fleet at most 28 seconds before. A shipyard adds a finished ship to its fleet also when the fleet has already left.
A ship now has 180 seconds to catch up before it is cut off (SupportAI.as). In 9 games with this rule (defend_second, defend_weak and together,
3 each) no support ship of the AI was cut off. The test late_supports in Tests lets a fleet fly 9000 units and adds 4 ships on the way:
all 4 arrive in every run, only 2 of 4 arrive without the rule.

## Group attacks

"single" is commit 4c7ef3f, where every fleet flies into the enemy system on its own. "group" is the version whose fleets gather outside first and
that remembers for 3 minutes how strong a defence it saw. At most 6 games ran at the same time. Fights where the engine crashed at the start are left out.
Median (smallest..largest). "Entry" is the time between the first and the last AI fleet that enters the target system.

| Scenario | Difficulty, option | Version | Fights | AI strength lost % | Human strength lost % | Entry, seconds | Planet at the end |
|---|---|---|---|---|---|---|---|
| piecemeal | Hard | single | 5 of 5 | 75 (34..86) | 100 (9..100) | 134 (93..154) | AI 3, human 2 |
| piecemeal | Hard | group | 6 of 6 | 29 (11..55) | 100 | 12 (8..82) | AI 4, human 2 |
| piecemeal | Normal | single | 5 of 5 | 51 (23..100) | 100 (47..100) | 69 (18..138) | AI 4, human 1 |
| piecemeal | Normal | group | 5 of 5 | 23 (11..29) | 100 | 8 (6..9) | AI 4, human 1 |
| together | Hard | single | 5 of 5 | 23 (17..100) | 100 (30..100) | 7 (2..98) | AI 4, human 1 |
| together | Hard | group | 6 of 6 | 23 (11..30) | 100 | 3 (0..4) | AI 6 |
| calloff | Hard | single | 5 of 5 | 100 (19..100) | not measured | 71 (26..141) | human 5 |
| calloff | Hard | group | 6 of 6 | 22 (1..49) | not measured | 7 (1..82) | AI 5, nobody 1 |
| calloff | Normal | single | 5 of 5 | 100 | not measured | 94 (79..131) | human 5 |
| calloff | Normal | group | 5 of 5 | 20 (10..44) | not measured | 2 (0..3) | AI 3, human 2 |
| away | Hard | single | 5 of 5 | 100 | 10 (5..28) | 4 (1..99) | human 5 |
| away | Hard | group | 1 of 12 | 0 (0..49) | 0 (0..2) | 73 | human 12 |
| blind_piecemeal | Hard | single | 5 of 5 | 53 (27..100) | 100 (66..100) | 87 (19..154) | AI 4, human 1 |
| blind_piecemeal | Hard | group | 5 of 5 | 28 (9..45) | 100 | 9 (5..12) | AI 4, human 1 |
| blind_calloff | Hard | single | 5 of 5 | 100 (93..100) | not measured | 71 (50..170) | human 5 |
| blind_calloff | Hard | group | 5 of 5 | 100 | not measured | 10 (9..21) | human 5 |
| counterattack | Hard | single | 5 of 5 | 30 (4..32) | 100 | 5 (2..63) | AI 5 |
| counterattack | Hard | group | 5 of 5 | 24 (5..69) | 100 | 4 (2..80) | AI 5 |
| counterattack | Normal | single | 5 of 5 | 11 (1..71) | 100 | 3 (0..127) | AI 5 |
| counterattack | Normal | group | 5 of 5 | 11 (0..58) | 100 | 1 (0..76) | AI 4, human 1 |
| counterattack | Hard, Default | single | 5 of 5 | 11 (3..44) | 100 | 2 (0..10) | AI 5 |
| counterattack | Hard, Default | group | 5 of 5 | 12 (2..46) | 100 | 0 (0..8) | AI 4, human 1 |
| counterattack | Hard, Passive | single | 5 of 5 | 32 (1..100) | 100 (48..100) | 57 (0..129) | AI 4, human 1 |
| counterattack | Hard, Passive | group | 5 of 5 | 7 (4..29) | 100 | 1 (0..2) | AI 5 |
| retreat | Hard | single | 5 of 5 | 100 | not measured | 60 (46..161) | human 5 |
| retreat | Hard | group | 5 of 5 | 100 | not measured | 69 (42..138) | human 5 |
| defend_weak | Hard | single | 4 of 4 | 34 (21..61) | 100 | 64 (5..172) | AI 3, nobody 1 |
| defend_weak | Hard | group | 5 of 5 | 46 (36..66) | 100 | 81 (61..95) | AI 4, nobody 1 |
| defend_strong | Hard | single | 5 of 5 | 100 | 7 (6..8) | 61 (20..144) | human 5 |
| defend_strong | Hard | group | 5 of 5 | 100 (24..100) | 6 (1..9) | 49 (0..87) | human 5 |
| fortress | Hard | single | 0 of 5 | 0 | 0 | - | human 5 |
| fortress | Hard | group | 0 of 5 | 0 | 0 | - | human 5 |
| fortress | Normal | single | 0 of 5 | 0 | 0 | - | human 5 |
| fortress | Normal | group | 0 of 5 | 0 | 0 | - | human 5 |

Clear differences: piecemeal, calloff, away and blind_piecemeal. In the other scenarios the ranges of the two versions overlap.
Not solved: retreat, defend_strong and blind_calloff. The defence does not gather fleets, and no group of fleets withdraws together.

Peace offers with the option Default, 5 games per cell:

| Scenario | single | group |
|---|---|---|
| peace_lost | refuses 4 of 5 | refuses 5 of 5 |
| peace_weak | accepts 5 of 5 | accepts 5 of 5 |
| peace_calm | accepts 5 of 5 | accepts 5 of 5 |

A save in the middle of the gathering continues in the loaded game: in 8 of 8 games the fleets that came entered within 5 to 12 seconds.

Economy, games of 5 AI empires, 45 game minutes, 20 games per version: planets, income and points differ by at most 1 %. Fleet strength is 7 % lower in
"group" (p = 0.27). In the second half of the games, all of them on the final version, it is 4 % higher (p = 0.66).

AI fleets sometimes lose up to half of their strength at once in open space, without an enemy nearby. It happened in 5 of 286 fights with
group attacks and in 1 of 187 fights without them. The section above has the cause that the test found.

## Repaired war decisions

Hard AI, 5 fights per cell, median (smallest..largest). "1.3" is the Modpack folder of release 1.3, "new" is the version with the
repaired war decisions. Both versions ran at the same time, 2 games each, next to 2 other test games.

| Scenario | Version | AI flagships lost | AI strength lost % | Human strength lost % | Fights | Planet at the end |
|---|---|---|---|---|---|---|
| counterattack | 1.3 | 0 (0..0) of 3 | 0 (0..24) | 0 (0..100) | 2 of 5 | AI 2, human 3 |
| counterattack | new | 0 (0..1) of 3 | 15 (4..36) | 100 | 5 of 5 | AI 5 |
| piecemeal | 1.3 | 1 (0..4) of 4 | 58 (20..100) | 100 (28..100) | 5 of 5 | AI 4, human 1 |
| piecemeal | new | 1 (1..2) of 4 | 47 (39..71) | 100 | 5 of 5 | AI 5 |
| together | 1.3 | 1 (1..3) of 4 | 47 (43..94) | 100 (84..100) | 5 of 5 | AI 4, human 1 |
| together | new | 1 (1..3) of 4 | 43 (26..98) | 100 (97..100) | 5 of 5 | AI 4, human 1 |
| fortress | 1.3 | 2 (1..2) of 2 | 100 (48..100) | 7 (4..12) | 5 of 5 | human 5 |
| fortress | new | 0 of 2 | 0 | 0 | 0 of 5 | human 5 |
| retreat | 1.3 | 3 of 3 | 100 | not measured | 4 of 4 | human 4 |
| retreat | new | 3 (2..3) of 3 | 100 (87..100) | not measured | 5 of 5 | human 5 |
| defend_weak | 1.3 | 1 (0..2) of 4 | 45 (23..74) | 100 | 5 of 5 | AI 4, nobody 1 |
| defend_weak | new | 0 (0..3) of 4 | 32 (17..80) | 100 | 4 of 4 | AI 3, human 1 |
| defend_strong | 1.3 | 4 of 4 | 100 | 8 (6..10) | 5 of 5 | human 5 |
| defend_strong | new | 4 (3..4) of 4 | 100 (91..100) | 9 (6..11) | 4 of 4 | human 3, nobody 1 |

Clear differences: counterattack and fortress. The other differences are smaller than the spread.

The same counterattack with other AI options, 5 fights per cell:

| AI option | Version | Fights | Planet at the end |
|---|---|---|---|
| Default | 1.3 | 0 of 5 | human 5 |
| Default | new | 5 of 5 | AI 4, human 1 |
| Passive | 1.3 | 0 of 5 | human 5 |
| Passive | new | 5 of 5 | AI 5 |

Peace offers with the option Default, 5 games per cell:

| Scenario | 1.3 | new |
|---|---|---|
| peace_lost | accepts 5 of 5 | refuses 5 of 5 |
| peace_weak | accepts 5 of 5 | accepts 5 of 5 |
| peace_calm | accepts 5 of 5 | accepts 5 of 5 |

Limits: the AI sees the target system. In the attack scenarios except counterattack a human ship first appears in the AI home system for
8 seconds. There are only two empires and one fleet size. The tables for Default, Passive and peace were measured before the last two
small changes (a new look at the defenders before an attack, and the strength ratio between empires as in the base game).
