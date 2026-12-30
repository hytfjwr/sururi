#!/bin/sh
# Builds the site into build/site: the pages of site/, the engine as WebAssembly, and two dictionaries, one
# with only the most frequent words and the one of the app.
#
# Besides Xcode it needs node, and wasm-ld, the linker for WebAssembly. That is part of every Rust toolchain
# and of LLVM. BLOOD_WASM_LD names another one.
set -eu
cd "$(dirname "$0")/.."

command -v node > /dev/null || { echo "The site needs node 22 or later: https://nodejs.org/" >&2; exit 1; }
if [ -z "${BLOOD_WASM_LD:-}" ]; then
    BLOOD_WASM_LD=$(command -v wasm-ld || true)
    # Homebrew keeps the rustc of its rustup off the PATH, as on the runners of GitHub.
    RUSTC=$(command -v rustc || echo /opt/homebrew/opt/rustup/bin/rustc)
    if [ -z "$BLOOD_WASM_LD" ] && [ -x "$RUSTC" ]; then
        for file in "$("$RUSTC" --print sysroot)"/lib/rustlib/*/bin/gcc-ld/wasm-ld; do
            [ ! -x "$file" ] || BLOOD_WASM_LD=$file
        done
    fi
fi
[ -x "${BLOOD_WASM_LD:-}" ] || {
    echo "No linker for WebAssembly: install Rust (https://rustup.rs/), or set BLOOD_WASM_LD to the path of wasm-ld." >&2
    exit 1
}
export BLOOD_WASM_LD

BLOOD="$(tools/fetch-blood.sh)"
MOZC="$(tools/fetch-mozc-data.sh)"
SCOWL="$(tools/fetch-scowl.sh)"
[ -f build/sururi.dic ] && [ -x build/mkdic ] || tools/build-dictionary.sh

mkdir -p build/web
(cd engine && "$BLOOD/blood" build api --target wasm32 --emit cdylib --opt z -o ../build/web/sururi.wasm)
node tools/site/words.mjs "$MOZC/src/data" build/web/data
build/mkdic build/web/data engine/tools "$SCOWL" build/web/words.dic usual > build/web/words.log
node tools/site/write.mjs

# The engine follows mozc's program in parts and has parts of Blood in it. Both dictionaries come from the
# data of mozc, the word lists of SCOWL and the sentences of Tatoeba. Their terms go with them, as in
# tools/build-app.sh.
OUT=build/site/licenses
mkdir -p "$OUT"
cp LICENSE "$OUT/Sururi.txt"
cp licenses/mozc.txt "$OUT/mozc-program.txt"
cp "$MOZC/LICENSE" "$OUT/mozc.txt"
cp "$MOZC/src/data/dictionary_oss/README.txt" "$OUT/mozc-dictionary.txt"
cp "$SCOWL/Copyright" "$OUT/SCOWL.txt"
cp licenses/tatoeba.txt "$OUT/Tatoeba.txt"
cp "$BLOOD/LICENSE" "$OUT/Blood.txt"
cp "$BLOOD/THIRD-PARTY-NOTICES.md" "$OUT/Blood-third-party.txt"
cp "$BLOOD/UNICODE-LICENSE.txt" "$OUT/Unicode.txt"
cp licenses/zen-maru-gothic.txt "$OUT/ZenMaruGothic.txt"
chmod -R u=rwX,go=rX build/site
du -sh build/site
