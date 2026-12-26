# Rules for changes in this repository

- Every change that players can notice adds one short, player-facing line under
  `# Unreleased` at the top of `Mod/changelog.md` (create the section if it is missing).
  No code names or file names; say what the player sees.
- Every such change also updates `Mod/description.md` in the same PR. It is the Workshop page
  and lists every change of Licho's Edition against the OpenSR Modpack, grouped by topic,
  in a readable form for players: a bold short phrase, then one or two plain sentences on
  what the player gets. Bug fixes belong there too. Keep it under 8000 characters as
  BBCode (Steam limit). The file itself is about 300 characters shorter than that: look at
  "description N of 8000" in the output of `tools/build-mod.ps1`. The `Release notes` check
  fails above the limit.
- Exceptions go into the PR title (it becomes the commit subject of the squash merge):
  `[no changelog]` when players do not notice the change, `[no description]` when the
  Workshop page needs no change (for example a fix of a feature that was not released yet).
  The `Release notes` GitHub check and `tools/publish-mod.ps1 -Release` enforce these rules.
- Never write a version number into the changelog by hand. A Workshop release
  (`tools/publish-mod.ps1 -Release`, or `C:\work\OpenStarRuler\release.ps1`) renames
  `# Unreleased` to the next minor version.
- See `Mod/README.md` for the build, test and release steps, and `Tests/README.md` for tests.
