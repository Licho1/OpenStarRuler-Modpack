# Results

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
