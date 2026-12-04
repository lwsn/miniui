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

Push a tag named after the folder, with the same capitalisation:

```sh
git tag PawnSets-v1.0.0 && git push origin PawnSets-v1.0.0
```

`.github/workflows/release.yml` zips that folder with
`tools/package-addon.sh`, puts the version in its `.toc`
(`@project-version@`), and attaches the zip to a GitHub Release. The release
notes list the folder's commits since its last release. To make a zip
locally: `tools/package-addon.sh PawnSets 1.0.0`, which writes it to `build/`.

## Also here

- [ADDONS.md](ADDONS.md): the third-party addons used alongside these.
- `tools/update-addons.sh`: updates the ones that publish GitHub releases
  (`-n` only reports).
- [SWITCHOVER.md](SWITCHOVER.md): moving an old checkout (root in
  `miniui/`) to this layout.
