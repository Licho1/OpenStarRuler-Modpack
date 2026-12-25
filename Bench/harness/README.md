# Harness for the decisions of the AI

Runs the decision code of the AI empires without the game, in a small program that contains only the AngelScript engine.
It uses the files of the mod, not a copy: `CombatRules.as` (all numbers) and `BattleJudge.as` (which fleets fight, whether they
wait for each other, when they leave, how long the AI needs to react). `War.as` collects the values for these files and gives the orders.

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

`build.ps1` compiles `host.cpp` with the AngelScript library of the engine sources (`-EngineSource`, the headless engine worktree by default)
to `.cache\harness\harness.exe`. `run.ps1` does this when it is needed. `-ModDir` tests another copy of `OpenSR`.

## The model in fights.as

Strength is sqrt(HP * DPS), so the strengths of fleets can be added. These values come from 74 fights in the game that were fought to the end:

- The winner keeps (1 - (weak / strong)^1.5)^(1/1.5) of its strength. The mean error is 8 % of the strength at the start.
- The luck of a fight changes the odds by a factor with a standard deviation of 0.35 (natural logarithm).
- 4 fleets need about 48 seconds to destroy 2.

Not in the model: supplies, planets and stations that shoot, the time until a flight speeds up, enemies that move to another system.
The results compare ways to lead the fleets. They do not predict the result of one fight in the game.
