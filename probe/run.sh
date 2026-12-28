#!/bin/sh
# Builds the Blood probe as a static library and calls it from Swift (call cost, traps, zstd with a dictionary).
set -eu
cd "$(dirname "$0")"
BLOOD="$(../tools/fetch-blood.sh)/blood"
OUT="$(cd .. && pwd)/build/probe"
mkdir -p "$OUT/mod"
(cd blood && "$BLOOD" build . --emit staticlib --emit-header "$OUT/mod/probe.h" --rt-prefix probe -o "$OUT/libprobe.a")
printf 'module CProbe { header "probe.h" export * }\n' > "$OUT/mod/module.modulemap"
swiftc -O main.swift -I "$OUT/mod" "$OUT/libprobe.a" -o "$OUT/probe"
"$OUT/probe"
