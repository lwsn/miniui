#!/bin/bash
# Zips one addon folder for sharing: <Addon>-<version>.zip with the folder at
# its top, so it unzips straight into Interface/AddOns. The version is the
# .toc's "## Version:". Notes for development (CLAUDE.md, TODO.md) and
# dotfiles are left out. Prints the zip's path.
#
#   .tools/package-addon.sh PawnSets [output dir, default: build]
#
# miniui isn't packaged: it's meant to be cloned with the repo.
# .github/workflows/release.yml runs this when a .toc's version changes.

set -euo pipefail

ADDON="${1:?usage: package-addon.sh <Addon> [output dir]}"
OUT="${2:-build}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

fail() { echo "package-addon: $*" >&2; exit 1; }

[ "$ADDON" != miniui ] || fail "miniui isn't released; clone the repo instead"
[[ "$ADDON" =~ ^[A-Za-z0-9_]+$ ]] || fail "bad addon name: $ADDON"
TOC="$ROOT/$ADDON/$ADDON.toc"
[ -f "$TOC" ] || fail "no $ADDON/$ADDON.toc"
VERSION="$("$ROOT/.tools/toc-version.sh" "$TOC")"
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+)*([-+][0-9A-Za-z.]+)?$ ]] \
	|| fail "$ADDON.toc needs a version like 1.2.0 (has '${VERSION}')"

# Only what git tracks, so local leftovers never end up in a zip.
FILES="$(cd "$ROOT" && git ls-files -- "$ADDON")"
[ -n "$FILES" ] || fail "$ADDON has no tracked files"

mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

while IFS= read -r f; do
	case "$(basename "$f")" in
		.* | CLAUDE.md | TODO.md) continue ;;
	esac
	mkdir -p "$STAGE/$(dirname "$f")"
	cp "$ROOT/$f" "$STAGE/$f"
done <<< "$FILES"

ZIP="$OUT/$ADDON-$VERSION.zip"
rm -f "$ZIP"
(cd "$STAGE" && zip -qrX "$ZIP" "$ADDON")
echo "$ZIP"
