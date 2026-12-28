#!/bin/sh
# Builds build/Sururi.app. SIGN_IDENTITY names the certificate to sign with. Without one the
# signature is ad hoc, and the keychain asks again after every build.
set -eu
cd "$(dirname "$0")/.."
BLOOD="$(tools/fetch-blood.sh)"
MOZC="$(tools/fetch-mozc-data.sh)"
APP=build/Sururi.app

tools/build-engine.sh
[ -f build/sururi.dic ] && [ -f build/history.seed ] || tools/build-dictionary.sh
[ -f build/icons/AppIcon.icns ] || {
    swift tools/make-icons.swift build/icons
    iconutil -c icns build/icons/AppIcon.iconset -o build/icons/AppIcon.icns
}
(cd app && swift build -c release --product Sururi)

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Licenses"
cp app/.build/release/Sururi "$APP/Contents/MacOS/"
strip -x "$APP/Contents/MacOS/Sururi"
cp app/Support/Info.plist "$APP/Contents/"
cp -R app/Support/ja.lproj app/Support/en.lproj "$APP/Contents/Resources/"
cp build/sururi.dic build/history.seed "$APP/Contents/Resources/"
cp build/icons/AppIcon.icns build/icons/hiragana.pdf build/icons/katakana.pdf build/icons/roman.pdf "$APP/Contents/Resources/"

# The dictionary comes from mozc's data, and the runtime and standard library of Blood are linked in.
cp LICENSE "$APP/Contents/Resources/Licenses/Sururi.txt"
cp "$MOZC/LICENSE" "$APP/Contents/Resources/Licenses/mozc.txt"
cp "$MOZC/src/data/dictionary_oss/README.txt" "$APP/Contents/Resources/Licenses/mozc-dictionary.txt"
cp "$BLOOD/LICENSE" "$APP/Contents/Resources/Licenses/Blood.txt"
cp "$BLOOD/THIRD-PARTY-NOTICES.md" "$APP/Contents/Resources/Licenses/Blood-third-party.md"
cp "$BLOOD/UNICODE-LICENSE.txt" "$APP/Contents/Resources/Licenses/Unicode.txt"

plutil -lint -s "$APP/Contents/Info.plist"
codesign --force --options runtime --entitlements app/Support/Sururi.entitlements --sign "${SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
du -sh "$APP"
