# Results

## Group attacks

"single" is commit 4c7ef3f, where every fleet flies into the enemy system on its own. "group" is the version whose fleets gather outside first.
Both versions ran at the same time, 3 games each. 5 fights per cell, 4 where the engine crashed at the start. Median (smallest..largest).
"Entry" is the time between the first and the last AI fleet that enters the target system.

| Scenario | Difficulty, option | Version | AI strength lost % | Human strength lost % | Entry, seconds | Planet at the end |
|---|---|---|---|---|---|---|
| piecemeal | Hard | single | 75 (34..86) | 100 (9..100) | 134 (93..154) | AI 3, human 2 |
| piecemeal | Hard | group | 28 (17..31) | 100 | 8 (4..15) | AI 4 |
| piecemeal | Normal | single | 51 (23..100) | 100 (47..100) | 69 (18..138) | AI 4, human 1 |
| piecemeal | Normal | group | 20 (15..34) | 100 | 10 (7..14) | AI 4, human 1 |
| together | Hard | single | 23 (17..100) | 100 (30..100) | 7 (2..98) | AI 4, human 1 |
| together | Hard | group | 25 (21..62) | 100 | 3 (1..133) | AI 5 |
| calloff | Hard | single | 100 (19..100) | not measured | 71 (26..141) | human 5 |
| calloff | Hard | group | 28 (18..40) | not measured | 6 (0..7) | AI 5 |
| calloff | Normal | single | 100 | not measured | 94 (79..131) | human 5 |
| calloff | Normal | group | 25 (5..32) | not measured | 4 (1..494) | AI 5 |
| blind_piecemeal | Hard | single | 53 (27..100) | 100 (66..100) | 87 (19..154) | AI 4, human 1 |
| blind_piecemeal | Hard | group | 29 (14..32) | 100 | 7 (4..17) | AI 5 |
| blind_calloff | Hard | single | 100 (93..100) | not measured | 71 (50..170) | human 5 |
| blind_calloff | Hard | group | 100 | not measured | 6 (4..72) | human 4 |
| counterattack | Hard | single | 30 (4..32) | 100 | 5 (2..63) | AI 5 |
| counterattack | Hard | group | 7 (1..32) | 100 | 2 (0..6) | AI 5 |
| counterattack | Normal | single | 11 (1..71) | 100 | 3 (0..127) | AI 5 |
| counterattack | Normal | group | 10 (4..24) | 100 | 1 (0..2) | AI 5 |
| counterattack | Hard, Default | single | 11 (3..44) | 100 | 2 (0..10) | AI 5 |
| counterattack | Hard, Default | group | 15 (4..29) | 100 | 1 (0..2) | AI 5 |
| counterattack | Hard, Passive | single | 32 (1..100) | 100 (48..100) | 57 (0..129) | AI 4, human 1 |
| counterattack | Hard, Passive | group | 11 (3..24) | 100 | 1 (0..10) | AI 5 |
| retreat | Hard | single | 100 | not measured | 60 (46..161) | human 5 |
| retreat | Hard | group | 100 | not measured | 59 (42..72) | human 5 |
| defend_weak | Hard | single | 34 (21..61) | 100 | 64 (5..172) | AI 3, nobody 1 |
| defend_weak | Hard | group | 19 (18..46) | 100 | 104 (10..135) | AI 4, nobody 1 |
| defend_strong | Hard | single | 100 | 7 (6..8) | 61 (20..144) | human 5 |
| defend_strong | Hard | group | 100 (50..100) | 6 (1..9) | 74 (15..136) | human 5 |

fortress: no attack in 5 of 5 fights of each version on Hard, and of "single" on Normal. On Normal, "group" lost both fleets in 1 of 5 fights:
the AI had settled a planet in the target system and defended it against 5 fleets.

Clear differences: piecemeal, calloff and blind_piecemeal. In counterattack and defend_weak the ranges of the two versions overlap.
No difference: together, retreat, defend_strong and blind_calloff. The defence does not gather fleets, and no fleet group withdraws together.

Peace offers with the option Default, 5 games per cell:

| Scenario | single | group |
|---|---|---|
| peace_lost | refuses 4 of 5 | refuses 5 of 5 |
| peace_weak | accepts 5 of 5 | accepts 5 of 5 |
| peace_calm | accepts 5 of 5 | accepts 5 of 5 |

A save in the middle of the gathering continues in the loaded game. In 5 of 6 games no fleet was inside at the time of the save; there the
fleets that came entered within 4 to 15 seconds.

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
