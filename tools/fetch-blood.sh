#!/bin/sh
# Downloads the pinned Blood toolchain, checks its SHA-256, and prints the folder that holds `blood`.
# Shared by every worktree; nothing is installed system-wide.
set -eu
TOOLS="$(cd "$(dirname "$0")" && pwd)"
VER=0.0.25
SUM=d480f13c805a11a829297fd5dcc9cb0cef71fbcbbacae87725dd3edaabdbe566
ROOT="${SURURI_CACHE:-$HOME/.cache/sururi}"
case "$ROOT" in
/*) ;;
*) ROOT="$(cd "$(dirname "$0")/.." && pwd)/$ROOT" ;;
esac
DIR="$ROOT/blood-$VER"
if [ ! -x "$DIR/blood" ]; then
  mkdir -p "$ROOT"
  TMP=$(mktemp -d "$ROOT/tmp.XXXXXX")
  trap 'rm -rf "$TMP"' EXIT
  "$TOOLS/download.sh" "https://github.com/anomalyco/blood/releases/download/v$VER/blood-$VER-macos-arm64.tar.gz" \
    "$SUM" "$TMP/blood.tar.gz"
  mkdir "$TMP/out"
  tar -xzf "$TMP/blood.tar.gz" -C "$TMP/out"
  # Another process may have got there first.
  [ -x "$DIR/blood" ] || mv "$TMP/out" "$DIR"
  # One that did so after the check has taken ours inside its folder.
  rm -rf "${DIR:?}/out"
fi
echo "$DIR"
