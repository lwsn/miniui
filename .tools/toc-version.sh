#!/bin/bash
# Prints a .toc's "## Version:" ("v1.2.0" -> "1.2.0"); empty if it has none.
#
#   .tools/toc-version.sh PawnSets/PawnSets.toc

set -euo pipefail
sed -n 's/^## *Version: *v\{0,1\}\([^[:space:]]*\).*/\1/p' "${1:?usage: toc-version.sh <file.toc>}" \
	| head -1 | tr -d '\r'
