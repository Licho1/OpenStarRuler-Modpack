# Rules for changes in this repository

- Every change that players can notice adds one short, player-facing line under
  `# Unreleased` at the top of `Mod/changelog.md` (create the section if it is missing).
  No code names or file names; say what the player sees.
- If a feature is new or works differently, also update `Mod/description.md`.
- Never write a version number into the changelog by hand. A Workshop release
  (`tools/publish-mod.ps1 -Release`, or `C:\work\OpenStarRuler\release.ps1`) renames
  `# Unreleased` to the next minor version.
- See `Mod/README.md` for the build, test and release steps, and `Tests/README.md` for tests.
