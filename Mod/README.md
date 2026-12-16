# Licho's Edition (Steam Workshop mod)

This folder holds what is needed to make the "Licho's Edition" mod from this repository.

- `mod.psd1`: name, folder name, parent mod and its Workshop version, Workshop item id.
- `description.md`: the description in the game's mod list and on the Workshop page.
  Supported: `# heading`, `- list item`, `**bold**`, plain lines. Converted to Steam BBCode.
- `changelog.md`: one section per release, newest first. The first section is the
  Workshop change note of the next upload.
- `logo.png`: image in the game's mod list, and the Workshop preview image. Square,
  under 1 MB. Replace it with the final logo.
- `screenshots/`: pictures for the Workshop page. Made by the showcase tests
  (`.\tools\test-mod.ps1 -Filter "showcase.*,diplomacy_popups.*,tractor_tow.collect*"`,
  output in `.test-output/screenshots`).

## What the mod contains

The mod has `Derives From: OpenSR Modpack`. It contains only the files of `OpenSR/` that
differ from the Modpack version on the Workshop (`ParentCommit`, OpenSR Modpack v1.2.0).
Players must subscribe to the OpenSR Modpack too. A derived mod cannot delete a file of
its parent, so the build stops if such a file was deleted.

`.\tools\build-mod.ps1 -Standalone` makes a copy of the whole `OpenSR/` that does not need
the Modpack (not used for the Workshop).

## Release steps

1. Write the new section in `changelog.md` and, if needed, update `description.md`.
2. Check the mod as players get it (Workshop Modpack + this mod):
   ```powershell
   .\tools\test-mod.ps1
   .\tools\test-mod.ps1 -CompileOnly -DataDir "C:\programy\hry\steam\steamapps\common\Star Ruler 2"
   ```
3. Upload:
   ```powershell
   .\tools\publish-mod.ps1 -SteamUser <account>
   ```
   Default visibility is Public (`-Visibility FriendsOnly|Unlisted|Hidden` for others).
   SteamCMD (found in `C:\programy\devel\steamcmd` or `$env:STEAMCMD`) asks for the password and the Steam Guard code. After the first upload the
   script writes the new item id to `mod.psd1`; commit it. Later uploads update the same item.
4. Only after the first upload, on the item's Workshop page:
   - "Add/Remove Required Items": add the OpenSR Modpack.
   - "Add/edit images & videos": add the pictures from `screenshots/`.

Another way to upload: `.\tools\build-mod.ps1 -Install` copies the mod to
`Documents\My Games\Star Ruler 2\mods\LichosEdition`. In the game, Mods > Edit
"Licho's Edition" > modinfo.txt > "Upload to Steam Workshop". This always makes the item
public. The item id is kept in the file `.steam` in the mod folder; the build writes it
from `WorkshopId`, so set `WorkshopId` after the first in-game upload too.

## Playing

All players need the same version of the OpenSR Modpack and of Licho's Edition, and
enable "Licho's Edition" in the Mods menu. The game loads the OpenSR Modpack files under it
(the test runs start only `--mod` of the derived mod, and the log shows the Modpack applied).
