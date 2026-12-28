#!/bin/sh
# Downloads mozc's open dictionary data at the pinned commit, checks it, and prints the folder.
set -eu
TOOLS="$(cd "$(dirname "$0")" && pwd)"
SHA=83e3c2bc7dd937cdfaeefc12dffce68a1e4a58bb
ROOT="${SURURI_CACHE:-$HOME/.cache/sururi}"
case "$ROOT" in
/*) ;;
*) ROOT="$(cd "$(dirname "$0")/.." && pwd)/$ROOT" ;;
esac
SUMS="$TOOLS/mozc-data.sha256"
# A changed file list gets its own folder, so an older download is never taken for a complete one.
DIR="$ROOT/mozc-$SHA-$(shasum -a 256 "$SUMS" | cut -c1-8)"
if [ ! -d "$DIR" ]; then
  mkdir -p "$ROOT"
  TMP=$(mktemp -d "$ROOT/tmp.XXXXXX")
  trap 'rm -rf "$TMP"' EXIT
  mkdir "$TMP/out"
  # Each line has the sum and the path under the root of the repository.
  BASE="https://raw.githubusercontent.com/google/mozc/$SHA"
  export BASE TOOLS
  (cd "$TMP/out" && xargs -n2 -P8 sh -c \
    'mkdir -p "$(dirname "$2")" && "$TOOLS/download.sh" "$BASE/$2" "$1" "$2"' _) < "$SUMS"
  # Another process may have got there first.
  [ -d "$DIR" ] || mv "$TMP/out" "$DIR"
  # One that did so after the check has taken ours inside its folder.
  rm -rf "${DIR:?}/out"
fi
echo "$DIR"
