#!/bin/sh
# Downloads one file, and leaves it at <target> only if its SHA-256 is the expected one.
#
#   download.sh <url> <sha256> <target>
#
# With SURURI_DOWNLOADS, a folder, the files as they were downloaded are kept there and taken from there
# the next time. What lies there is not trusted: the check is made on the copy that is then used.
# This is how the automatic checks on GitHub cache the downloads.
set -eu
url="$1"
sum="$2"
target="$3"

matches() { [ "$(shasum -a 256 < "$1" | cut -c1-64)" = "$sum" ]; }

new="$target.new"
trap 'rm -f "$new"' EXIT
kept="${SURURI_DOWNLOADS:+$SURURI_DOWNLOADS/$sum}"
if [ -n "$kept" ] && [ -f "$kept" ]; then
  cat "$kept" > "$new"
  if matches "$new"; then
    mv "$new" "$target"
    exit 0
  fi
  echo "Not what it should be, so downloaded again: $kept" >&2
fi

# No plain http, not even when a server sends us elsewhere.
curl --proto '=https' --tlsv1.2 -fsSL --retry 3 --connect-timeout 30 "$url" -o "$new"
# With --retry, some versions of curl say that all is well after they have refused an address.
[ -f "$new" ] || exit 1
matches "$new" || {
  echo "The SHA-256 of $url is $(shasum -a 256 < "$new" | cut -c1-64), but should be $sum." >&2
  exit 1
}
if [ -n "$kept" ]; then
  mkdir -p "$SURURI_DOWNLOADS"
  cp "$new" "$kept.$$"
  mv "$kept.$$" "$kept"
fi
mv "$new" "$target"
