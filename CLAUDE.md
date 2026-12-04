# Addons repo

The repo root is `Interface/AddOns`; `.gitignore` tracks only my own addon
folders (add `!/<Folder>/` for a new one). Each addon has its own rules in its
folder's `CLAUDE.md`, if any (miniui has one).

## Versions and releases

- Addons other than miniui are released from their `.toc` version (see
  `README.md`, "Releasing an addon"). **When you change one, bump
  `## Version:` in its `.toc`** in the same commit (or say it needs a bump):
  patch for fixes, minor for features, major for breaking changes. Without a
  bump, nothing is released.
- miniui is clone-only and keeps `## Version: @project-version@`.
- A new released addon needs a `LICENSE` in its folder and a line in
  `README.md`.
