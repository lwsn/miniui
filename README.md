# WoW addons

My own World of Warcraft addons, for the `_forever_` client. The repo root is
`Interface/AddOns`. Only my own folders are tracked (see `.gitignore`), and the
third-party addons next to them are not.

## Addons

- [**miniui**](miniui/): a personal interface in one addon, with no in-game
  setup (unit frames, action bars, minimap, chat, bags, damage meter, ...).
- [**PawnSets**](PawnSets/): best owned gear by a Pawn scale, saved as an
  equipment set. Adds a scale dropdown to the New Set dialog, refresh buttons
  on sets named after a scale, and right-click on a set to equip it. Needs
  [Pawn](https://www.curseforge.com/wow/addons/pawn).

miniui is only available by cloning this repo. The other addons get release
zips: download one from [Releases](../../releases) and unzip it into
`Interface/AddOns`.

## Releasing an addon

Releases follow the `## Version:` line in each addon's `.toc`. **Bump it
whenever you change an addon** (not miniui), in the same push as the
change or after it:

- patch (`1.0.0` → `1.0.1`): fixes
- minor (`1.0.1` → `1.1.0`): new features
- major (`1.1.0` → `2.0.0`): changes that break how it's used

On a push to `main` that touches a `.toc`, `.github/workflows/release.yml`
releases every addon whose version has no `<Addon>-v<version>` tag yet. It
zips the folder with `.tools/package-addon.sh`, tags the commit and attaches
the zip to a GitHub Release. The release notes list the folder's commits
since its last release. Pushes without a version bump release nothing, so
several changes can wait for one bump.

To make a zip locally: `.tools/package-addon.sh PawnSets` writes
`build/PawnSets-<version>.zip`.

## Also here

- [ADDONS.md](ADDONS.md): the third-party addons used alongside these.
- `.tools/update-addons.sh`: updates the ones that publish GitHub releases
  (`-n` only reports).
- [SWITCHOVER.md](SWITCHOVER.md): moving an old checkout (root in
  `miniui/`) to this layout.
