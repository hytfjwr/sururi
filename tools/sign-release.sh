#!/bin/sh
# Signs the app of a release:
#
#   sign-release.sh <app> <SHA-1 of the certificate>
#
# Every release has to be signed with the same certificate. macOS lets an update use the folder with the
# history only if its signature is the one of the version before it.
#
# SIGNING_CERTIFICATE_P12_BASE64 and SIGNING_CERTIFICATE_PASSWORD hold the certificate and its key. They
# are put into a keychain that is gone when this ends. Never let this script show its commands (set -x).
set -eu
[ $# = 2 ] || {
    sed -n '2,4s/^# \{0,1\}//p' "$0" >&2
    exit 2
}
APP=$1 CERTIFICATE=$2

# What the app is allowed to do.
rights() { codesign -d --entitlements - --xml "$APP" 2> /dev/null; }
BEFORE=$(rights)

WORK=$(mktemp -d)
KEYCHAIN="$WORK/signing.keychain-db"
trap 'security delete-keychain "$KEYCHAIN" 2> /dev/null || true; rm -rf "${WORK:?}"' EXIT
PASSWORD=$(uuidgen)
printf %s "$SIGNING_CERTIFICATE_P12_BASE64" | base64 -D > "$WORK/certificate.p12"
security create-keychain -p "$PASSWORD" "$KEYCHAIN"
security unlock-keychain -p "$PASSWORD" "$KEYCHAIN"
security import "$WORK/certificate.p12" -k "$KEYCHAIN" -P "$SIGNING_CERTIFICATE_PASSWORD" -T /usr/bin/codesign > /dev/null
# Otherwise a window asks whether codesign may use the key.
security set-key-partition-list -S apple-tool:,apple: -s -k "$PASSWORD" "$KEYCHAIN" > /dev/null

codesign --force --timestamp --preserve-metadata=identifier,entitlements,flags,runtime \
    --keychain "$KEYCHAIN" --sign "$CERTIFICATE" "$APP"
codesign --verify --strict -R="certificate leaf = H\"$CERTIFICATE\"" "$APP"
[ -n "$BEFORE" ] && [ "$(rights)" = "$BEFORE" ] || {
    echo "Signing has changed what the app is allowed to do." >&2
    exit 1
}
codesign -d -r- "$APP"
