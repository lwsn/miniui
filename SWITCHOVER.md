# Switching a computer to the AddOns-level repo

The repo used to have its root in `Interface/AddOns/miniui`. From commit
`a4636ff` its root is `Interface/AddOns`. miniui moved into `miniui/`, and
other addons of mine (PawnSets) sit next to it. A `.gitignore` tracks only my
own folders, so third-party addons (BugSack, Pawn, Questie, ...) stay out.

**Don't `git pull` in the old `miniui` folder.** The old root would nest
everything as `miniui/miniui/...`. Move the repo up instead, as below. The
existing `.git` comes along, so stashes, local branches and config are kept.

## 1. Check for local work (in the old `miniui` folder)

```sh
cd "/Applications/World of Warcraft/_forever_/Interface/AddOns/miniui"
git status            # must be clean: commit or stash changes
git branch -vv        # "ahead" means unpushed commits: push them first
git stash list        # stashes survive, but use old paths (see below)
```

The checkout in step 2 discards uncommitted changes to tracked files and
moves `main` to `origin/main`, so push or commit anything first. Untracked
files are kept.

## 2. Move the repo root up

Quit the game first, or at least don't `/rl` until this is done.

```sh
cd "/Applications/World of Warcraft/_forever_/Interface/AddOns"
mv miniui/.git .git
git fetch origin
git checkout -f -B main origin/main
git status                 # should be clean
```

After the move, git briefly thinks every file was deleted from the root and
that `miniui/` is new. The checkout points `main` at `origin/main` (from
whatever branch you were on) and writes the files at their new paths. The
contents are the same.

## 3. Check

- `ls -a` in AddOns shows the repo's own files next to the third-party
  addons: `miniui/` and `PawnSets/`, `.git`, `.github/`, `.tools/`,
  `.gitignore`, `README.md`, `ADDONS.md`, `CLAUDE.md`, `LICENSE` and
  `SWITCHOVER.md`. `git status` doesn't list the third-party addons.
- `update-addons.sh` moved from `miniui/tools/` to `.tools/`.
- **Restart the client** (not just `/rl`) so the new `PawnSets` folder shows up
  in the addon list. It needs Pawn installed and enabled.
- miniui no longer has the Pawn gear feature (the scale dropdown and refresh
  buttons); PawnSets does. miniui's login check lists PawnSets as a
  companion addon if it's missing.

## Notes

- **Old stashes and branches** use the old paths (`core.lua`, not
  `miniui/core.lua`). To apply one:
  `git stash show -p stash@{0} | git apply --directory=miniui`.
  An old branch should be rebased onto `main` by hand.
- **Paths** in `miniui/CLAUDE.md` are relative to `miniui/` and still work.
  Keep starting Claude Code in `miniui/` for miniui work, so its CLAUDE.md
  and memory load as before. For PawnSets, start it in `PawnSets/` or
  `AddOns/`.
- **Folder names vs branches:** macOS ignores case, so a branch called
  `pawnsets` and the folder `PawnSets` clash in commands like `git add PawnSets`.
  Use `git add -- PawnSets`, or delete the old branch:
  `git branch -d pawnsets && git push origin --delete pawnsets`.
- **New addon:** add `!/<Folder>/` to `.gitignore`.
- **`miniui/.pkgmeta`** is no longer at the repo root. If the BigWigs
  packager is ever used, it needs a root `.pkgmeta` (with `move-folders`).
