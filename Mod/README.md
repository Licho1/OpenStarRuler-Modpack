# Licho's Edition (Steam Workshop mod)

This folder holds what is needed to make the "Licho's Edition" mod from this repository.

- `mod.psd1`: name, folder name, parent mod and its Workshop version, Workshop item id.
- `description.md`: the description in the game's mod list and on the Workshop page. It lists
  every change against the OpenSR Modpack, in a readable form for players. **Every PR that
  changes `OpenSR/` updates it**, like the changelog. At most 8000 characters (Steam limit).
  Supported: `# heading`, `- list item`, `**bold**`, plain lines. Converted to Steam BBCode.
- `changelog.md`: one section per version, newest first. **Every change (every PR) adds a
  short player-facing line under `# Unreleased`** at the top. A release renames that section
  to the next minor version (1.0, 1.1, 1.2, ...) and uses it as the Workshop change note.
  The build shows the version at the top of the description ("1.1", or "1.1+dev" when
  `# Unreleased` has lines).
- `logo.png`: image in the game's mod list, and the Workshop preview image. Square,
  under 1 MB. Replace it with the final logo.
- `screenshots/`: pictures for the Workshop page. Made by the showcase tests
  (`.\tools\test-mod.ps1 -Filter "showcase.*,diplomacy_popups.*,tractor_tow.collect*"`,
  output in `.test-output/screenshots`). `showcase_order_size.png` needs its own run
  (`-Filter "showcase_order_size.*"`).

## What the mod contains

The mod is standalone (`Standalone = $true` in `mod.psd1`): it contains the whole `OpenSR/`
(the OpenSR Modpack with our changes), `credits.md` and `COPYING.md`, with its own
`modinfo.txt` and logo. Players do not need the OpenSR Modpack and must not enable both.

`.\tools\build-mod.ps1 -Derived` makes a mod with `Derives From: OpenSR Modpack` instead.
It contains only the files of `OpenSR/` that differ from the Modpack version on the
Workshop (`ParentCommit`, OpenSR Modpack v1.2.0), and players need the Modpack too.
A derived mod cannot delete a file of its parent, so that build stops if such a file was deleted.

## Release steps

The desktop shortcut "OpenSR - release to Workshop" (`C:\work\OpenStarRuler\release.ps1`)
does steps 2 and 3 from master.

1. Check that `# Unreleased` in `changelog.md` lists the changes and that `description.md`
   describes them. `publish-mod.ps1 -Release` (and `release.ps1`) lists every commit since the
   last release tag and stops if one changed `OpenSR/` without changing `changelog.md` and
   `description.md`, unless its subject says `[no changelog]` or `[no description]`
   (`-SkipNotesCheck` skips this). The `Release notes` GitHub check does the same for each PR.
2. Check the mod as players get it (only the built mod; for a derived build, on top of the
   Workshop Modpack):
   ```powershell
   .\tools\test-mod.ps1
   .\tools\test-mod.ps1 -CompileOnly -DataDir "C:\programy\hry\steam\steamapps\common\Star Ruler 2"
   ```
3. Upload:
   ```powershell
   .\tools\publish-mod.ps1 -SteamUser <account> -Release
   ```
   `-Release` renames `# Unreleased` to the next minor version, uploads, then commits
   "Release X.Y", tags `vX.Y` and pushes. If the upload fails, the changelog stays as it was.
   Default visibility is Public (`-Visibility FriendsOnly|Unlisted|Hidden` for others).
   SteamCMD (found in `C:\programy\devel\steamcmd` or `$env:STEAMCMD`) asks for the password and the Steam Guard code. After the first upload the
   script writes the new item id to `mod.psd1`; commit it. Later uploads update the same item.
4. Only after the first upload, on the item's Workshop page: "Add/edit images & videos",
   add the pictures from `screenshots/`.

Another way to upload: `.\tools\build-mod.ps1 -Install` copies the mod to
`Documents\My Games\Star Ruler 2\mods\LichosEdition`. In the game, Mods > Edit
"Licho's Edition" > modinfo.txt > "Upload to Steam Workshop". This always makes the item
public. The item id is kept in the file `.steam` in the mod folder; the build writes it
from `WorkshopId`, so set `WorkshopId` after the first in-game upload too.

## Playing

All players need the same version of Licho's Edition. In the Mods menu, enable
"Licho's Edition" and disable the OpenSR Modpack.
