#!/bin/sh
# Builds the engine as a static library for Swift: build/engine/ holds libsururi.a, sururi.h and
# module.modulemap (module CSururi).
set -eu
cd "$(dirname "$0")/.."
BLOOD="$(tools/fetch-blood.sh)/blood"
OUT="$(pwd)/build/engine"
mkdir -p "$OUT"
(cd engine && "$BLOOD" build api --emit staticlib --emit-header "$OUT/sururi.h" --rt-prefix sururi -o "$OUT/libsururi.a")
printf 'module CSururi { header "sururi.h" export * }\n' > "$OUT/module.modulemap"
