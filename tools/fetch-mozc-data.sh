#!/bin/sh
# Downloads mozc's open dictionary data at the pinned commit, checks it, and prints the folder.
set -eu
SHA=83e3c2bc7dd937cdfaeefc12dffce68a1e4a58bb
ROOT="${SURURI_CACHE:-$HOME/.cache/sururi}"
case "$ROOT" in
/*) ;;
*) ROOT="$(cd "$(dirname "$0")/.." && pwd)/$ROOT" ;;
esac
SUMS="$(cd "$(dirname "$0")" && pwd)/mozc-data.sha256"
# A changed file list gets its own folder, so an older download is never taken for a complete one.
DIR="$ROOT/mozc-$SHA-$(shasum -a 256 "$SUMS" | cut -c1-8)"
if [ ! -d "$DIR" ]; then
  mkdir -p "$ROOT"
  TMP=$(mktemp -d "$ROOT/tmp.XXXXXX")
  trap 'rm -rf "$TMP"' EXIT
  mkdir "$TMP/out"
  # The last column of each line is the path under the repository root.
  BASE="https://raw.githubusercontent.com/google/mozc/$SHA"
  export BASE
  cut -c67- "$SUMS" | (cd "$TMP/out" && xargs -n1 -P8 sh -c \
    'mkdir -p "$(dirname "$1")" && curl -fsSL "$BASE/$1" -o "$1"' _)
  (cd "$TMP/out" && shasum -a 256 -c "$SUMS") >&2
  # Another process may have got there first.
  [ -d "$DIR" ] || mv "$TMP/out" "$DIR"
  # One that did so after the check has taken ours inside its folder.
  rm -rf "${DIR:?}/out"
fi
echo "$DIR"
