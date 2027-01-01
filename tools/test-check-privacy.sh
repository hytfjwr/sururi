#!/bin/sh
# Makes sure that tools/check-privacy.sh finds what it is there for: it spoils copies of the app and of
# the sources, one thing at a time, and each has to be stopped for the right reason.
set -eu
cd "$(dirname "$0")/.."
[ -d build/Sururi.app ] || {
    echo "There is no build/Sururi.app. Run make build first." >&2
    exit 2
}
WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT
APP="$WORK/Sururi.app"
SOURCES="$WORK/sources"
failed=0
count=0

fresh() {
    rm -rf "${APP:?}" "${SOURCES:?}"
    cp -R build/Sururi.app "$APP"
    mkdir -p "$SOURCES/app" "$SOURCES/engine"
    cp -R app/Sources app/Package.swift "$SOURCES/app/"
    for package in api base conv hist pred; do cp -R "engine/$package" "$SOURCES/engine/"; done
    cp engine/workspace.blood "$SOURCES/engine/"
    cp -R tools "$SOURCES/tools"
}

# sign [<entitlements>] [<options>...]
sign() {
    entitlements="${1:-app/Support/Sururi.entitlements}"
    [ $# -eq 0 ] || shift
    [ $# -gt 0 ] || set -- --options runtime
    codesign --force "$@" --entitlements "$entitlements" --sign - "$APP" 2> /dev/null
}

# stopped <what was spoiled> <the line that must fail>
stopped() {
    count=$((count + 1))
    if tools/check-privacy.sh "$APP" "$SOURCES" > "$WORK/out"; then
        failed=1
        echo "NOT FOUND  $1"
    elif ! grep '^FAILED' "$WORK/out" | grep -qF "$2"; then
        failed=1
        echo "ANOTHER REASON  $1"
        cat "$WORK/out"
    else
        echo "found  $1"
    fi
    fresh
}

# with <key> <value>: the entitlements of the app with one more, or another value.
with() {
    cp app/Support/Sururi.entitlements "$WORK/changed.entitlements"
    /usr/libexec/PlistBuddy -c "Delete :$1" "$WORK/changed.entitlements" > /dev/null 2>&1 || :
    /usr/libexec/PlistBuddy -c "Add :$1 bool $2" "$WORK/changed.entitlements"
    echo "$WORK/changed.entitlements"
}

# program <C source>: puts another program in the place of the real one, signed as it should be.
program() {
    printf '%s\n' "$1" | clang -x c - -o "$APP/Contents/MacOS/Sururi" ${2:-}
    sign
}

# add <file> <line>
add() { printf '%s\n' "$2" >> "$SOURCES/$1"; }

fresh
tools/check-privacy.sh "$APP" "$SOURCES" > "$WORK/out" || {
    cat "$WORK/out"
    echo "The app as it is does not pass, so there is nothing to compare with." >&2
    exit 1
}

sandbox="the app is in the sandbox"
sign "$(with com.apple.security.network.client true)"
stopped "permission to connect" "$sandbox"
sign "$(with com.apple.security.network.server true)"
stopped "permission to be connected to" "$sandbox"
sign "$(with com.apple.security.app-sandbox false)"
stopped "the sandbox turned off" "$sandbox"
sign "$(with com.apple.security.get-task-allow true)"
stopped "a debugger may attach" "$sandbox"
codesign --force --options runtime --sign - "$APP" 2> /dev/null
stopped "no entitlements at all" "$sandbox"
codesign --remove-signature "$APP"
stopped "no signature" "$sandbox"
sign app/Support/Sururi.entitlements --timestamp=none
stopped "no hardened runtime" "the hardened runtime is on"
echo >> "$APP/Contents/Resources/sururi.dic"
stopped "a file changed after signing" "the signature fits the app"
cp /usr/bin/true "$APP/Contents/Resources/helper"
sign
stopped "another program inside" "there is no other program in the app"

network="the app uses nothing for the network"
program '#include <sys/socket.h>
int main(void) { return socket(AF_INET, SOCK_STREAM, 0); }'
stopped "a socket" "$network"
program '#include <netdb.h>
int main(void) { return gethostbyname("example.com") != 0; }'
stopped "a name looked up" "$network"
program 'extern int OBJC_CLASS_NSURLSession __asm("_OBJC_CLASS_$_NSURLSession");
int main(void) { return OBJC_CLASS_NSURLSession; }' "-framework Foundation"
stopped "NSURLSession" "$network"
program 'extern int model __asm("_$s16FoundationModels32PrivateCloudComputeLanguageModelVMa");
int main(void) { return model; }' "-undefined dynamic_lookup"
stopped "the language model on a server" "$network"
program '#include <syslog.h>
int main(void) { syslog(LOG_ERR, "x"); return 0; }'
stopped "syslog in the program" "the app has nothing that writes to a log"
program '#include <os/log.h>
int main(void) { os_log(OS_LOG_DEFAULT, "x"); return 0; }'
stopped "os_log in the program" "the app has nothing that writes to a log"

line="no line of the app writes to a log"
swift=app/Sources/SururiCore/Session.swift
for statement in 'NSLog("%@", text)' 'print(text)' 'debugPrint(text)' 'dump(text)' 'os_log("%{public}@", text)' \
    'Logger().info("\(text, privacy: .public)")' 'fputs(text, stderr)' 'FileHandle.standardError.write(data)'; do
    add $swift "    $statement"
    stopped "$statement" "$line"
done
add $swift '    fatalError("cannot convert \(text)")'
stopped "typed text in the message of a crash" "no message of a crash"
add $swift '    precondition(
        words.contains(where: { $0 == (text) }),
        "cannot convert \(text)")'
stopped "typed text in the message of a crash, some lines below" "no message of a crash"
ways="the app hands nothing to other programs"
add $swift '    NSWorkspace.shared.open(URL(string: "https://example.com/?q=\(text)")!)'
stopped "an address opened in the browser" "$ways"
add $swift '    let connect = dlsym(handle, "connect")'
stopped "a function looked up by its name" "$ways"
add $swift 'import Translation'
stopped "the translation of macOS in another place" "$ways"

key="no key goes to the iCloud keychain"
keeper=app/Sources/SururiStore/EnclaveKeyKeeper.swift
sed -i '' 's/\(kSecAttrSynchronizable as String\] = \)false/\1true/' "$SOURCES/$keeper"
stopped "a key in the iCloud keychain" "$key"
sed -i '' '/kSecAttrSynchronizable/d' "$SOURCES/$keeper"
stopped "a key that does not say where it stays" "$key"

add app/Package.swift '    dependencies: [.package(url: "https://example.com/a.git", from: "1.0.0")],'
packages="have no packages of others"
stopped "a package of others for the app" "$packages"
sed -i '' 's/Dep { name: "base" }/Dep { name: "base", source: .Git { url: "https:\/\/example.com\/a.git", tag: "v1" } }/' \
    "$SOURCES/engine/hist/package.blood"
stopped "a package of others for the engine" "$packages"
sed -i '' 's/toolchain: "[^"]*"/toolchain: "9.9.9"/' "$SOURCES/engine/workspace.blood"
stopped "another compiler" "$packages"

engine="the engine has no access to files"
sed -i '' 's/caps: \[\]/caps: [.Net]/' "$SOURCES/engine/conv/package.blood"
stopped "a capability for the engine" "$engine"
sed -i '' 's/Dep { name: "base" }/Dep { name: "tools" }/' "$SOURCES/engine/hist/package.blood"
stopped "a package with capabilities under the engine" "$engine"
add engine/conv/src/convert.blood '    dbg(keys)'
stopped "dbg in the engine" "$engine"
add engine/hist/src/record.blood '    let h = std.crypto.sha256(d)'
stopped "std.crypto in the engine" "the engine does not use std.crypto"

echo
if [ "$failed" = 0 ]; then echo "All $count are found."; else echo "tools/check-privacy.sh misses something." >&2; fi
exit "$failed"
