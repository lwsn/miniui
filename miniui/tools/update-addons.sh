#!/bin/bash
# Updates the companion addons that publish a Forever build on GitHub
# releases (see ../ADDONS.md). The Wago-only ones are left to the Wago App,
# WowUp or a manual download.
#
#   tools/update-addons.sh       update anything out of date (and install
#                                missing ones)
#   tools/update-addons.sh -n    only report what's out of date
#
# Needs gh (logged in) and unzip. Replaced folders are moved to a backup
# folder under $TMPDIR, printed at the end; nothing is deleted. Reload
# (/rl) or restart the game afterwards.

set -euo pipefail

DRY=0
[ "${1:-}" = "-n" ] && DRY=1

ADDONS_DIR="$(cd "$(dirname "$0")/../.." && pwd)"

# name|repo|release asset glob|folders to install|tocs whose versions make up
# the latest version|where that version is: the release's tag (default), or
# the last word of its name for repos tagged by date
ENTRIES=(
	"Questie|Questie/Questie|Questie-*.zip|Questie QuestieDB|Questie/Questie_Forever.toc QuestieDB/QuestieDB_Forever.toc"
	"OpenMap|openmap-world/openmap|*-forever.zip|OpenMap|OpenMap/OpenMap.toc"
	"BugSack|funkydude/BugSack|BugSack-*.zip|BugSack|BugSack/BugSack.toc"
	"DoesItDie|swirllyman/DoesItDie|*-forever.zip|DoesItDie|DoesItDie/DoesItDie.toc"
	"LFG Forever|Book-of-Medivh/LFGForever|*-forever.zip|LFGForever|LFGForever/LFGForever.toc|name"
)

for tool in gh unzip; do
	command -v "$tool" >/dev/null || { echo "missing: $tool" >&2; exit 1; }
done

# "## Version: v1.2.3" -> "1.2.3"; empty if the toc is missing.
toc_version() {
	local toc="$ADDONS_DIR/$1"
	[ -f "$toc" ] || return 0
	sed -n 's/^## *Version: *v\{0,1\}\([^[:space:]]*\).*/\1/p' "$toc" | head -1 | tr -d '\r'
}

# The installed version in the release tag's shape: "1.2.3", or
# "12.15.0+1.1.6" for Questie's bundle. Empty if any part is missing.
local_version() {
	local out="" v
	for toc in $1; do
		v="$(toc_version "$toc")"
		[ -n "$v" ] || { echo ""; return; }
		out="${out:+$out+}$v"
	done
	echo "$out"
}

WORK="$(mktemp -d "${TMPDIR:-/tmp}/addon-update.XXXXXX")"
BACKUP="$WORK/backup"
mkdir -p "$BACKUP"
updated=0

for entry in "${ENTRIES[@]}"; do
	IFS='|' read -r name repo pattern folders tocs source <<<"$entry"

	release="$(gh release view -R "$repo" --json tagName,name -q '.tagName + "|" + .name' 2>/dev/null)" || {
		echo "$name: couldn't read the latest release of $repo" >&2
		continue
	}
	tag="${release%%|*}"
	if [ "${source:-}" = "name" ]; then
		latest="${release##* }" # "LFGForever 2.11.0"
	else
		latest="${tag##*/}" # Questie tags as "bundle/v12.18.0+v1.1.10"
	fi
	latest="${latest//v/}"
	installed="$(local_version "$tocs")"

	if [ "$installed" = "$latest" ]; then
		echo "$name: up to date ($installed)"
		continue
	fi
	echo "$name: ${installed:-not installed} -> $latest"
	[ "$DRY" = 1 ] && continue

	dl="$WORK/$name"
	mkdir -p "$dl/unzipped"
	gh release download "$tag" -R "$repo" -p "$pattern" -D "$dl"
	zips=("$dl"/*.zip)
	if [ "${#zips[@]}" -ne 1 ]; then
		echo "$name: expected one asset matching $pattern, got ${#zips[@]}" >&2
		continue
	fi
	unzip -q "${zips[0]}" -d "$dl/unzipped"

	for folder in $folders; do
		if [ ! -d "$dl/unzipped/$folder" ]; then
			echo "$name: $folder isn't in the release zip; skipped" >&2
			continue
		fi
		if [ -d "$ADDONS_DIR/$folder" ]; then
			mv "$ADDONS_DIR/$folder" "$BACKUP/$folder"
		fi
		mv "$dl/unzipped/$folder" "$ADDONS_DIR/$folder"
	done
	updated=$((updated + 1))
done

if [ "$updated" -gt 0 ]; then
	echo "Updated $updated. Old folders: $BACKUP"
else
	rm -rf "$WORK"
fi
