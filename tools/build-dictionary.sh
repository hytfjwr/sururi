#!/bin/sh
# Builds the dictionary file build/sururi.dic from mozc's open data and lists of English words, and
# build/history.seed, the first compression dictionary of a history, from engine/tools/phrases.tsv.
set -eu
cd "$(dirname "$0")/.."
BLOOD="$(tools/fetch-blood.sh)/blood"
DATA="$(tools/fetch-mozc-data.sh)/src/data"
SCOWL="$(tools/fetch-scowl.sh)"
mkdir -p build
(cd engine && "$BLOOD" build tools.mkdic.main -o ../build/mkdic)
(cd engine && "$BLOOD" build tools.mkseed.main -o ../build/mkseed)
# Both are put in place only when both are whole, so that a failure leaves the old ones.
DIC=build/sururi.dic.$$
SEED=build/history.seed.$$
trap 'rm -f "$DIC" "$SEED"' EXIT
build/mkdic "$DATA" engine/tools/english.tsv "$SCOWL" "$DIC"
build/mkseed engine/tools/phrases.tsv "$SEED"
mv "$DIC" build/sururi.dic
mv "$SEED" build/history.seed
