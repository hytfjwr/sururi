#!/bin/sh
# Builds build/Sururi.app.
#
# CONFIG is release (the default) or debug, which lets a debugger attach to the running process.
# SIGN_IDENTITY names the certificate to sign with, - for an ad hoc signature. Without it the first
# certificate for development is taken. After an ad hoc signature the keychain asks again whether the
# app may use the key of the history, since it cannot tell that it is the same app.
#
# VERSION is the version of the release that is being made. Without it, the app gets the one of the last
# release that is in this source.
set -eu
cd "$(dirname "$0")/.."
BLOOD="$(tools/fetch-blood.sh)"
MOZC="$(tools/fetch-mozc-data.sh)"
SCOWL="$(tools/fetch-scowl.sh)"
CONFIG="${CONFIG:-release}"
APP=build/Sururi.app

# make builds the engine again when its sources have changed.
[ -f build/engine/libsururi.a ] && [ -f build/engine/sururi.h ] || tools/build-engine.sh
[ -f build/sururi.dic ] && [ -f build/history.seed ] || tools/build-dictionary.sh
[ -f build/icons/AppIcon.icns ] || swift tools/make-icons.swift app build/icons
(cd app && swift build -c "$CONFIG" --product Sururi)

rm -rf build/Sururi.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Licenses"
cp "app/.build/$CONFIG/Sururi" "$APP/Contents/MacOS/"
[ "$CONFIG" = debug ] || strip -x "$APP/Contents/MacOS/Sururi"
cp app/Support/Info.plist "$APP/Contents/"
VERSION="${VERSION:-$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2> /dev/null || true)}"
if [ -n "$VERSION" ]; then
    plutil -replace CFBundleShortVersionString -string "${VERSION#v}" "$APP/Contents/Info.plist"
    plutil -replace CFBundleVersion -string "${VERSION#v}" "$APP/Contents/Info.plist"
fi
cp -R app/Support/ja.lproj app/Support/en.lproj "$APP/Contents/Resources/"
cp build/sururi.dic build/history.seed "$APP/Contents/Resources/"
# Every account of this Mac may start it from /Library/Input Methods.
chmod 644 "$APP/Contents/Resources/sururi.dic" "$APP/Contents/Resources/history.seed"
cp build/icons/AppIcon.icns build/icons/hiragana.pdf build/icons/katakana.pdf build/icons/roman.pdf "$APP/Contents/Resources/"
# The icon for macOS 26 and later. Missing when Xcode could not compile it; AppIcon.icns is shown then.
[ ! -f build/icons/Assets.car ] || cp build/icons/Assets.car "$APP/Contents/Resources/"

# Parts of the engine follow mozc's program. The dictionary comes from mozc's data, the word lists of
# SCOWL and the sentences of Tatoeba, and the runtime and standard library of Blood are linked in. The names
# from Wikidata are in the public domain and need no notice.
cp LICENSE "$APP/Contents/Resources/Licenses/Sururi.txt"
cp licenses/mozc.txt "$APP/Contents/Resources/Licenses/mozc-program.txt"
cp "$MOZC/LICENSE" "$APP/Contents/Resources/Licenses/mozc.txt"
cp "$MOZC/src/data/dictionary_oss/README.txt" "$APP/Contents/Resources/Licenses/mozc-dictionary.txt"
cp "$SCOWL/Copyright" "$APP/Contents/Resources/Licenses/SCOWL.txt"
cp licenses/tatoeba.txt "$APP/Contents/Resources/Licenses/Tatoeba.txt"
cp "$BLOOD/LICENSE" "$APP/Contents/Resources/Licenses/Blood.txt"
cp "$BLOOD/THIRD-PARTY-NOTICES.md" "$APP/Contents/Resources/Licenses/Blood-third-party.md"
cp "$BLOOD/UNICODE-LICENSE.txt" "$APP/Contents/Resources/Licenses/Unicode.txt"

plutil -lint -s "$APP/Contents/Info.plist"
cp app/Support/Sururi.entitlements build/Sururi.entitlements
if [ "$CONFIG" = debug ]; then
    plutil -insert 'com\.apple\.security\.get-task-allow' -bool true build/Sururi.entitlements
fi
if [ -z "${SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY=$(security find-identity -v -p codesigning | awk '/"Apple Development: / { print $2; exit }')
fi
codesign --force --options runtime --entitlements build/Sururi.entitlements --sign "${SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
du -sh "$APP"
