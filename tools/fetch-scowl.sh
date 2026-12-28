#!/bin/sh
# Downloads the English word lists of SCOWL (http://wordlist.aspell.net/) at the pinned version,
# checks them, and prints the folder.
set -eu
VERSION=2020.12.07
SUM=5587667caa20c4891390c2d42dbb4d5c4c3f41bee77af1457ece3ba23fb859cc
ROOT="${SURURI_CACHE:-$HOME/.cache/sururi}"
case "$ROOT" in
/*) ;;
*) ROOT="$(cd "$(dirname "$0")/.." && pwd)/$ROOT" ;;
esac
DIR="$ROOT/scowl-$VERSION"
if [ ! -d "$DIR" ]; then
  mkdir -p "$ROOT"
  TMP=$(mktemp -d "$ROOT/tmp.XXXXXX")
  trap 'rm -rf "$TMP"' EXIT
  curl -fsSL "https://downloads.sourceforge.net/project/wordlist/SCOWL/$VERSION/scowl-$VERSION.tar.gz" \
    -o "$TMP/scowl.tar.gz"
  echo "$SUM  $TMP/scowl.tar.gz" | shasum -a 256 -c - >&2
  tar -xzf "$TMP/scowl.tar.gz" -C "$TMP"
  # Another process may have got there first.
  [ -d "$DIR" ] || mv "$TMP/scowl-$VERSION" "$DIR"
  # One that did so after the check has taken ours inside its folder.
  rm -rf "${DIR:?}/scowl-$VERSION"
fi
echo "$DIR"
