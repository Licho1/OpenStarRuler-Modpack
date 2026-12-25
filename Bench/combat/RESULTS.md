# Results

## Group attacks

"single" is commit 4c7ef3f, where every fleet flies into the enemy system on its own. "group" is the version whose fleets gather outside first and
that remembers for 3 minutes how strong a defence it saw. At most 6 games ran at the same time. Fights where the engine crashed at the start are left out.
Median (smallest..largest). "Entry" is the time between the first and the last AI fleet that enters the target system.

| Scenario | Difficulty, option | Version | Fights | AI strength lost % | Human strength lost % | Entry, seconds | Planet at the end |
|---|---|---|---|---|---|---|---|
| piecemeal | Hard | single | 5 of 5 | 75 (34..86) | 100 (9..100) | 134 (93..154) | AI 3, human 2 |
| piecemeal | Hard | group | 6 of 6 | 29 (11..55) | 100 | 12 (8..82) | AI 4, human 2 |
| piecemeal | Normal | single | 5 of 5 | 51 (23..100) | 100 (47..100) | 69 (18..138) | AI 4, human 1 |
| piecemeal | Normal | group | 5 of 5 | 23 (5..54) | 100 | 10 (4..22) | AI 5 |
| together | Hard | single | 5 of 5 | 23 (17..100) | 100 (30..100) | 7 (2..98) | AI 4, human 1 |
| together | Hard | group | 6 of 6 | 23 (11..30) | 100 | 3 (0..4) | AI 6 |
| calloff | Hard | single | 5 of 5 | 100 (19..100) | not measured | 71 (26..141) | human 5 |
| calloff | Hard | group | 6 of 6 | 22 (1..49) | not measured | 7 (1..82) | AI 5, nobody 1 |
| calloff | Normal | single | 5 of 5 | 100 | not measured | 94 (79..131) | human 5 |
| calloff | Normal | group | 5 of 5 | 24 (14..40) | not measured | 4 (0..7) | AI 4, human 1 |
| away | Hard | single | 5 of 5 | 100 | 10 (5..28) | 4 (1..99) | human 5 |
| away | Hard | group | 1 of 12 | 0 (0..49) | 0 (0..2) | 73 | human 12 |
| blind_piecemeal | Hard | single | 5 of 5 | 53 (27..100) | 100 (66..100) | 87 (19..154) | AI 4, human 1 |
| blind_piecemeal | Hard | group | 5 of 5 | 29 (10..73) | 100 (96..100) | 8 (0..10) | AI 4, human 1 |
| blind_calloff | Hard | single | 5 of 5 | 100 (93..100) | not measured | 71 (50..170) | human 5 |
| blind_calloff | Hard | group | 4 of 5 | 100 (0..100) | not measured | 24 (22..78) | AI 1, human 4 |
| counterattack | Hard | single | 5 of 5 | 30 (4..32) | 100 | 5 (2..63) | AI 5 |
| counterattack | Hard | group | 5 of 5 | 16 (2..21) | 100 | 1 (0..4) | AI 5 |
| counterattack | Normal | single | 5 of 5 | 11 (1..71) | 100 | 3 (0..127) | AI 5 |
| counterattack | Normal | group | 5 of 5 | 11 (6..39) | 100 (0..100) | 1 (1..162) | AI 5 |
| counterattack | Hard, Default | single | 5 of 5 | 11 (3..44) | 100 | 2 (0..10) | AI 5 |
| counterattack | Hard, Default | group | 4 of 4 | 8 (3..27) | 100 | 2 (0..19) | AI 4 |
| counterattack | Hard, Passive | single | 5 of 5 | 32 (1..100) | 100 (48..100) | 57 (0..129) | AI 4, human 1 |
| counterattack | Hard, Passive | group | 5 of 5 | 8 (7..27) | 100 | 0 (0..2) | AI 5 |
| retreat | Hard | single | 5 of 5 | 100 | not measured | 60 (46..161) | human 5 |
| retreat | Hard | group | 5 of 5 | 100 | not measured | 75 (44..207) | human 5 |
| defend_weak | Hard | single | 4 of 4 | 34 (21..61) | 100 | 64 (5..172) | AI 3, nobody 1 |
| defend_weak | Hard | group | 4 of 4 | 38 (18..58) | 100 | 66 (6..80) | AI 4 |
| defend_strong | Hard | single | 5 of 5 | 100 | 7 (6..8) | 61 (20..144) | human 5 |
| defend_strong | Hard | group | 5 of 5 | 100 | 6 (4..10) | 90 (32..129) | human 5 |
| fortress | Hard | single | 0 of 5 | 0 | 0 | - | human 5 |
| fortress | Hard | group | 0 of 5 | 0 | 0 | - | human 5 |
| fortress | Normal | single | 0 of 5 | 0 | 0 | - | human 5 |
| fortress | Normal | group | 0 of 5 | 0 | 0 | - | human 5 |

Clear differences: piecemeal, calloff, away and blind_piecemeal. In the other scenarios the ranges of the two versions overlap.
Not solved: retreat, defend_strong and blind_calloff. The defence does not gather fleets, and no group of fleets withdraws together.

Peace offers with the option Default, 5 games per cell:

| Scenario | single | group |
|---|---|---|
| peace_lost | refuses 4 of 5 | refuses 9 of 10 |
| peace_weak | accepts 5 of 5 | accepts 10 of 10 |
| peace_calm | accepts 5 of 5 | accepts 10 of 10 |

A save in the middle of the gathering continues in the loaded game: in 8 of 8 games the fleets that came entered within 5 to 12 seconds.

Economy, games of 5 AI empires, 45 game minutes, 20 games per version: planets, income and points differ by at most 1 %. Fleet strength is 7 % lower in
"group" (p = 0.27). In the second half of the games, all of them on the final version, it is 4 % higher (p = 0.66).

In about 3 % of the fights of "group", AI fleets lost support ships in open space without an enemy nearby. The game abandons a support ship that is
more than 2500 units from its flagship. At speed 10 on a busy computer a flagship can get that far ahead.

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
