#!/bin/bash
# Zips one addon folder for sharing: <Addon>-<version>.zip with the folder at
# its top, so it unzips straight into Interface/AddOns. The version replaces
# @project-version@ in the .toc. Notes for development (CLAUDE.md, TODO.md)
# and dotfiles are left out.
#
#   tools/package-addon.sh PawnSets 1.0.0 [output dir, default: build]
#
# miniui isn't packaged: it's meant to be cloned with the repo.
# .github/workflows/release.yml runs this for tags like PawnSets-v1.0.0.

set -euo pipefail

ADDON="${1:?usage: package-addon.sh <Addon> <version> [output dir]}"
VERSION="${2:?usage: package-addon.sh <Addon> <version> [output dir]}"
OUT="${3:-build}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

fail() { echo "package-addon: $*" >&2; exit 1; }

[ "$ADDON" != miniui ] || fail "miniui isn't released; clone the repo instead"
[[ "$ADDON" =~ ^[A-Za-z0-9_]+$ ]] || fail "bad addon name: $ADDON"
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+)*([-+][0-9A-Za-z.]+)?$ ]] || fail "bad version: $VERSION"
[ -f "$ROOT/$ADDON/$ADDON.toc" ] || fail "no $ADDON/$ADDON.toc"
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

for toc in "$STAGE/$ADDON"/*.toc; do
	sed "s/@project-version@/$VERSION/g" "$toc" > "$toc.tmp" && mv "$toc.tmp" "$toc"
done

ZIP="$OUT/$ADDON-$VERSION.zip"
rm -f "$ZIP"
(cd "$STAGE" && zip -qrX "$ZIP" "$ADDON")
echo "$ZIP"
