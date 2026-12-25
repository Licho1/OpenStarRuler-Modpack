# Baseline, Modpack commit 56d5726

Hard AI, 5 fights per cell, median (smallest..largest). "units" is a trial with one changed line: `War.as` `getCombatReadyStrength` adds square roots, as `Fleets.getTotalStrength` does.

| Scenario | Version | AI flagships lost | AI strength lost % | Human strength lost % | Fights | Planet at the end |
|---|---|---|---|---|---|---|
| counterattack | base | 0 of 3 | 0 (0..3) | 0 (0..100) | 1 of 5 (a defence of a new colony) | human 5 |
| counterattack | units | 0 of 3 | 0 | 0 | 0 of 4 | human 4 |
| piecemeal | base | 3 (2..3) of 4 | 74 (69..94) | 100 (30..100) | 5 of 5 | AI 3, human 2 |
| piecemeal | units | 2 (1..3) of 4 | 50 (30..74) | 100 | 5 of 5 | AI 5 |
| together | base | 1 (0..3) of 4 | 30 (16..75) | 100 | 5 of 5 | AI 4, human 1 |
| together | units | 1 (1..3) of 4 | 31 (27..89) | 100 | 5 of 5 | AI 5 |
| fortress | base | 2 (1..2) of 2 | 100 (49..100) | 6 (3..8) | 5 of 5 | human 5 |
| fortress | units | 0 of 2 | 0 | 0 | 0 of 5 | human 5 |
| retreat | base | 3 (2..3) of 3 | 100 (66..100) | not measured | 5 of 5 | human 5 |
| retreat | units | 3 (2..3) of 3 | 100 (84..100) | not measured | 5 of 5 | human 5 |
| defend_weak | base | 0 (0..1) of 4 | 35 (24..50) | 100 | 5 of 5 | AI 5 |
| defend_strong | base | 4 of 4 | 100 | 7 (4..11) | 5 of 5 | human 5 |

Limits: the AI has the option Aggressive and sees the target system. In all attack scenarios except counterattack a human ship first
appears in the AI home system for 8 seconds, because the AI does not attack without that. There are only two empires and one fleet size.
