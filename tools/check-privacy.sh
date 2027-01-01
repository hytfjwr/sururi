#!/bin/sh
# Checks what Sururi promises about typed text: it stays on this Mac, and it is in no log.
#
#   check-privacy.sh [<app> [<folder of the repository>]]
#
# The app is build/Sururi.app if none is given. The first part looks at the built app, since that is what
# people run. The second looks at the sources, for what cannot be seen in the app. It finds mistakes
# and careless changes; somebody who wants to hide something from it can, so it does not replace reading.
# tools/test-check-privacy.sh makes sure that it still finds each of them.
set -eu
ROOT="${2:-$(dirname "$0")/..}"
APP="${1:-$ROOT/build/Sururi.app}"
[ -d "$APP" ] || {
    echo "There is no $APP. Run make build first." >&2
    exit 2
}
WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT
failed=0

ok() { echo "ok      $1"; }
# bad <what> [<file with the details>]
bad() {
    failed=1
    echo "FAILED  $1"
    [ $# -lt 2 ] || head -20 "$2" | sed 's/^/          /'
}
# none <what> <file>: the file lists what must not be there.
none() { if [ -s "$2" ]; then bad "$1" "$2"; else ok "$1"; fi; }

PROGRAM="$APP/Contents/MacOS/Sururi"

# The whole list and not only what is forbidden, so that nothing new gets in unseen.
cat > "$WORK/expected.plist" << 'END'
<plist version="1.0"><dict>
<key>com.apple.security.app-sandbox</key><true/>
<key>com.apple.security.temporary-exception.mach-register.global-name</key>
<string>io.github.hytfjwr.inputmethod.Sururi_Connection</string>
</dict></plist>
END
plutil -convert xml1 "$WORK/expected.plist"
codesign -d --entitlements - --xml "$APP" > "$WORK/actual.plist" 2> /dev/null || :
plutil -convert xml1 "$WORK/actual.plist" > /dev/null 2>&1 || echo "no entitlements that can be read" > "$WORK/actual.plist"
diff "$WORK/expected.plist" "$WORK/actual.plist" > "$WORK/entitlements" || :
none "the app is in the sandbox, and has no permission for the network or anything else" "$WORK/entitlements"

if codesign --verify --strict --deep "$APP" 2> "$WORK/signature"; then
    ok "the signature fits the app"
else
    bad "the signature fits the app" "$WORK/signature"
fi
codesign -dv "$APP" 2>&1 | grep '^CodeDirectory ' > "$WORK/flags" || :
if grep -qE 'flags=0x[0-9a-f]+\(([a-z-]+,)*runtime[,)]' "$WORK/flags"; then
    ok "the hardened runtime is on"
else
    bad "the hardened runtime is on" "$WORK/flags"
fi

# Another program inside would be signed on its own, and could have other permissions.
find "$APP" -type f -exec file {} + | grep 'Mach-O' | grep -v "^$PROGRAM:" > "$WORK/programs" || :
find "$APP" -type l >> "$WORK/programs"
none "there is no other program in the app" "$WORK/programs"

nm -u "$PROGRAM" > "$WORK/symbols"
otool -L "$PROGRAM" | sed 1d | awk '{ print $1 }' > "$WORK/libraries"
# A list that is empty would pass everything below.
[ -s "$WORK/symbols" ] && [ -s "$WORK/libraries" ] || bad "the program can be read"

{
    grep -E '^_(socket|socketpair|connect|connectx|bind|listen|accept|send|sendto|sendmsg|recv|recvfrom|recvmsg|getaddrinfo|gethostbyname.*|res_.*|CFSocket.*|CFStream.*|CFHTTP.*|CFNetwork.*|CFURLConnection.*|kCFStream.*|nw_.*|DNSService.*|SCNetwork.*|curl_.*)$' "$WORK/symbols" || :
    grep -E '^_OBJC_(META)?CLASS_\$_(NSURLSession.*|NSURLConnection|NSURLDownload|NSURLRequest|NSMutableURLRequest|NSNetService.*|NSHost|NSPort.*|NSSocketPort|NSStream|NSInputStream|NSOutputStream|WK.*|WebView|CK.*|NSUbiquitousKeyValueStore|NSUserActivity|NSSharingService.*|NSTask|NSAppleScript|NSXPCConnection|MC.*|MF.*)$' "$WORK/symbols" || :
    # The same from Swift: the module Network, and what Foundation has for the network.
    grep -E '^_\$s(7Network|10Foundation10URLRequest|So12NSURLSession)' "$WORK/symbols" || :
    # The language model on Apple's servers. That on this Mac is another one.
    grep 'PrivateCloudCompute' "$WORK/symbols" || :
    grep -E '/(Network|NetworkExtension|CFNetwork|WebKit|CloudKit|MultipeerConnectivity|SystemConfiguration|SafariServices|AuthenticationServices|CoreBluetooth|IOBluetooth|CoreWLAN|MessageUI|StoreKit|GameKit)\.framework/|libcurl|libresolv' "$WORK/libraries" || :
} > "$WORK/network"
none "the app uses nothing for the network" "$WORK/network"

grep -vE '^(/System/Library/Frameworks|/usr/lib)/' "$WORK/libraries" > "$WORK/foreign" || :
none "the app loads only libraries of macOS" "$WORK/foreign"

# NSLog is not here: the app says with it why it cannot start. The sources tell which line does.
grep -E '^_(os_log.*|_os_log.*|syslog.*|asl_.*|printf|vprintf|fprintf|puts|fputs|putchar|NSLogv)$|^_\$ss(5print_|10debugPrint_|4dump_)|^_\$s2os(6LoggerV|6os_log)' \
    "$WORK/symbols" > "$WORK/logging" || :
none "the app has nothing that writes to a log or to the terminal" "$WORK/logging"

grep -E 'SynchronizableAny' "$WORK/symbols" > "$WORK/any" || :

cd "$ROOT"
# Meter and Demo run in the terminal with made-up text, and are not in the app.
find app/Sources -name '*.swift' ! -path 'app/Sources/Meter/*' ! -path 'app/Sources/Demo/*' > "$WORK/files"
[ -s "$WORK/files" ] || bad "the sources can be read"

# find_in_app <extended regular expression> prints the lines of the app that have it, without comments
# and without those in tools/privacy-allowed.txt.
find_in_app() {
    tr '\n' '\0' < "$WORK/files" | xargs -0 grep -HnE "$1" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//' |
        while IFS= read -r line; do
            entry=$(printf '%s\n' "$line" | sed -E 's/^([^:]+):[0-9]+:[[:space:]]*/\1: /')
            grep -qxF -- "$entry" tools/privacy-allowed.txt || printf '%s\n' "$line"
        done
}

find_in_app 'NSLog|os_log|os_signpost|OSSignposter|OSLog|Logger|syslog|(^|[^A-Za-z.])(debugP|p)rint\(|(^|[^A-Za-z.])dump\(|[fd]?printf\(|f?puts\(|standardError|standardOutput|STD(ERR|OUT)_FILENO' > "$WORK/log-lines"
none "no line of the app writes to a log, except for those that are allowed" "$WORK/log-lines"

# The message of a crash goes into a report that people send around. The call may take several lines.
tr '\n' '\0' < "$WORK/files" | xargs -0 perl -0777 -ne '
    s{^[ \t]*//.*}{}mg;
    my $string = qr/"(?:[^"\\]|\\.)*+"/s;
    while (/\b(?:fatalError|precondition(?:Failure)?|assert(?:ionFailure)?)\b\s*(\((?:[^()"]++|$string|(?1))*+\))?/g) {
        my $line = 1 + (substr($_, 0, $-[0]) =~ tr/\n//);
        print "$ARGV:$line: ", $1 // "nobody can tell where this ends", "\n" if !defined $1 || $1 =~ /\\\(/;
    }' > "$WORK/crash-lines"
none "no message of a crash has a value in it" "$WORK/crash-lines"

# Ways out that need no permission for the network, among them the parts of macOS that other processes do, and ways
# around the look at the symbols.
find_in_app 'NSWorkspace.*\.open|\.openURL|NSUserActivity|NSSharing|NSAppleScript|Process\(\)|dlopen|dlsym|NSClassFromString|NSSelectorFromString|_silgen_name|posix_spawn|URLSession|URLRequest|import (Network|WebKit|CloudKit|Translation|FoundationModels)|PrivateCloudCompute' > "$WORK/ways-out"
none "the app hands nothing to other programs, except where that is allowed, and looks nothing up by its name" "$WORK/ways-out"

find_in_app 'kSecAttrSynchronizable' | grep -vE '\[kSecAttrSynchronizable as String\] = false$' >> "$WORK/any" || :
find_in_app 'SecItemAdd\(' | cut -d: -f1 | sort -u | while IFS= read -r file; do
    grep -qE '\[kSecAttrSynchronizable as String\] = false$' "$file" || echo "$file: does not say that the item stays on this Mac"
done >> "$WORK/any"
none "no key goes to the iCloud keychain" "$WORK/any"

grep -nE '\.package\(|\.binaryTarget|\.plugin' app/Package.swift > "$WORK/packages" || :
# Blood would fetch these while it builds, and also a compiler of another version than the one whose
# checksum we know.
grep -HnE 'source:|allow_ffi|grants:' engine/*/package.blood engine/workspace.blood >> "$WORK/packages" || :
version=$(sed -n 's/^VER=//p' tools/fetch-blood.sh)
grep -qF "toolchain: \"$version\"" engine/workspace.blood ||
    echo "engine/workspace.blood: the toolchain is not $version, as in tools/fetch-blood.sh" >> "$WORK/packages"
none "the app and the engine have no packages of others" "$WORK/packages"

# The packages of the engine that are linked into the app. With `caps: []` the compiler of Blood lets a
# package give nobody access to files, the network, the clock or the terminal, except for `dbg`.
: > "$WORK/engine"
: > "$WORK/crypto"
for package in api base conv hist pred; do
    manifest="engine/$package/package.blood"
    grep -qE 'caps: \[\]' "$manifest" || echo "$manifest: caps is not empty" >> "$WORK/engine"
    [ "$(grep -o 'caps:' "$manifest" | wc -l)" -eq 1 ] || echo "$manifest: caps is not there exactly once" >> "$WORK/engine"
    grep -oE 'Dep \{ name: "[^"]*"' "$manifest" | grep -vE '"(base|conv|hist|pred)"$' | sed "s|^|$manifest: |" >> "$WORK/engine" || :
    grep -HnE '(^|[^A-Za-z_])dbg\(|std\.(sys|os|io|log|dbg|fs|ffi|url)([^A-Za-z_]|$)' engine/"$package"/src/*.blood |
        grep -v '_tests\.blood:' | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//' >> "$WORK/engine" || :
done
none "the engine has no access to files, the network or the terminal" "$WORK/engine"
find engine -name '*.blood' -exec grep -HnE 'std\.crypto' {} + > "$WORK/crypto" || :
none "the engine does not use std.crypto; encryption is left to CryptoKit" "$WORK/crypto"

[ "$failed" = 0 ] || {
    echo
    echo "If a line of the sources is meant to be there and says nothing of what was typed, add it to"
    echo "tools/privacy-allowed.txt, with the reason."
}
exit "$failed"
