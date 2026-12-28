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
build/mkdic "$DATA" engine/tools/english.tsv "$SCOWL" build/sururi.dic
build/mkseed engine/tools/phrases.tsv build/history.seed
