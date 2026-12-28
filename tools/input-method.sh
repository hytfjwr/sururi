#!/bin/sh
# Handles Sururi as an input method of this Mac:
#
#   input-method.sh install     puts build/Sururi.app in place and tells the system about it
#   input-method.sh uninstall   takes it away. The history and the settings stay
#   input-method.sh restart     ends the process. The system starts it again when somebody types
#   input-method.sh status      says what is installed and running
#
# INSTALL_DIR is where it goes, a full path, if not to ~/Library/Input Methods.
set -eu
cd "$(dirname "$0")/.."
DIR="${INSTALL_DIR:-$HOME/Library/Input Methods}"
case "$DIR" in
/*) ;;
*)
    echo "INSTALL_DIR must be a full path: $DIR" >&2
    exit 2
    ;;
esac
DIR="${DIR%/}"
APP="$DIR/Sururi.app"

# Whether the system looks for input methods there.
is_known() {
    [ "$DIR" = "$HOME/Library/Input Methods" ] || [ "$DIR" = "/Library/Input Methods" ]
}

# Leaves an app alone that only has the same name.
check_name() {
    [ -e "$APP" ] || return 0
    ours=$(plutil -extract CFBundleIdentifier raw app/Support/Info.plist)
    there=$(plutil -extract CFBundleIdentifier raw "$APP/Contents/Info.plist" 2> /dev/null) || there="unknown"
    [ "$there" = "$ours" ] || {
        echo "There is another app at $APP: $there. Nothing has been changed." >&2
        exit 1
    }
}

# The processes of the installed app, and of no other.
running() {
    ps -ww -U "$(id -u)" -o pid=,comm= | while read -r pid path; do
        [ "$path" != "$APP/Contents/MacOS/Sururi" ] || echo "$pid"
    done
}

# Ends the process, and returns when it has written everything and is gone.
stop() {
    for pid in $(running); do
        kill "$pid" 2> /dev/null || continue
        # More than the process takes before it gives up.
        tries=250
        while kill -0 "$pid" 2> /dev/null; do
            tries=$((tries - 1))
            [ "$tries" -gt 0 ] || {
                echo "Process $pid does not end." >&2
                exit 1
            }
            sleep 0.1
        done
    done
}

case "${1:-}" in
install)
    [ -d build/Sururi.app ] || {
        echo "There is no build/Sururi.app. Run make build first." >&2
        exit 1
    }
    mkdir -p "$DIR"
    check_name
    # Put together in a folder of its own beside it, so that a copy that fails leaves the old app in
    # place. However this ends, the old one goes back if there is no other.
    WORK=$(mktemp -d "${DIR:?}/.Sururi.XXXXXX")
    tidy() {
        if [ ! -e "$APP" ] && [ -e "$WORK/old/Sururi.app" ]; then mv "$WORK/old/Sururi.app" "$APP" || return; fi
        rm -rf "${WORK:?}"
    }
    trap tidy EXIT
    trap 'exit 1' HUP INT TERM
    mkdir "$WORK/old"
    ditto build/Sururi.app "$WORK/Sururi.app"
    codesign --verify --strict "$WORK/Sururi.app"
    [ ! -e "$APP" ] || mv "$APP" "$WORK/old/"
    mv "$WORK/Sururi.app" "$APP"
    tidy
    # The system starts the new one with the next key.
    stop
    echo "Installed: $APP"
    if is_known; then swift tools/input-source.swift register "$APP"; fi
    ;;
uninstall)
    if [ ! -e "$APP" ]; then
        echo "Not installed: $APP"
        exit 0
    fi
    check_name
    rm -rf "${DIR:?}/Sururi.app"
    stop
    echo "Removed: $APP"
    echo "The history and the settings are still there. If Sururi is still among the input sources in"
    echo "System Settings, remove it there with the minus button."
    ;;
restart)
    if [ -z "$(running)" ]; then
        echo "Not running. The next key starts it."
    else
        stop
        echo "Ended. The next key starts it again."
    fi
    ;;
status)
    if [ ! -d "$APP" ]; then
        echo "Not installed: $APP"
        exit 0
    fi
    version=$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")
    made=$(stat -f %Sm -t '%Y-%m-%d %H:%M' "$APP/Contents/MacOS/Sururi")
    case "$(codesign -dvv "$APP" 2>&1)" in
    *"Authority=Developer ID"*) signature="a certificate for distribution" ;;
    *"Authority=Sururi Self-Signed"*) signature="the certificate of the releases" ;;
    *"Authority=Apple Development"*) signature="a certificate for development" ;;
    *Signature=adhoc*) signature="no certificate, ad hoc" ;;
    *) signature="an unknown certificate" ;;
    esac
    echo "Installed: $version, built $made, signed with $signature"
    if is_known; then swift tools/input-source.swift status "$APP"; fi
    pid=$(running)
    if [ -z "$pid" ]; then
        echo "Not running. The next key starts it."
    else
        for each in $pid; do
            echo "Running: process $each, memory $(top -l 1 -pid "$each" -stats mem | tail -1 | tr -d ' ')"
        done
    fi
    ;;
*)
    sed -n '2,9s/^# \{0,1\}//p' "$0" >&2
    exit 2
    ;;
esac
