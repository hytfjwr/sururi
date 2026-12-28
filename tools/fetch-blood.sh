#!/bin/sh
# Downloads the pinned Blood toolchain, checks its SHA-256, and prints the folder that holds `blood`.
# Shared by every worktree; nothing is installed system-wide.
set -eu
TOOLS="$(cd "$(dirname "$0")" && pwd)"
VER=0.0.25
case "$(uname -sm)" in
# Where GitHub runs compare-speed.sh.
"Linux aarch64")
  SYSTEM=linux-arm64
  SUM=68a0dd09f4386ee8a39c4120857e015fc94afa1830ca98341bb7a0fb294b2249
  ;;
*)
  SYSTEM=macos-arm64
  SUM=d480f13c805a11a829297fd5dcc9cb0cef71fbcbbacae87725dd3edaabdbe566
  ;;
esac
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
  "$TOOLS/download.sh" "https://github.com/anomalyco/blood/releases/download/v$VER/blood-$VER-$SYSTEM.tar.gz" \
    "$SUM" "$TMP/blood.tar.gz"
  mkdir "$TMP/out"
  tar -xzf "$TMP/blood.tar.gz" -C "$TMP/out"
  # Another process may have got there first.
  [ -x "$DIR/blood" ] || mv "$TMP/out" "$DIR"
  # One that did so after the check has taken ours inside its folder.
  rm -rf "${DIR:?}/out"
fi
echo "$DIR"
