#!/bin/sh
# Builds the dictionary file build/sururi.dic from mozc's open data.
set -eu
cd "$(dirname "$0")/.."
BLOOD="$(tools/fetch-blood.sh)/blood"
DATA="$(tools/fetch-mozc-data.sh)/src/data"
mkdir -p build
(cd engine && "$BLOOD" build tools.mkdic.main -o ../build/mkdic)
build/mkdic "$DATA" build/sururi.dic
