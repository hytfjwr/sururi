#!/bin/sh
# Handles Sururi as an input method of this Mac:
#
#   input-method.sh install     puts build/Sururi.app in place and tells the system about it
#   input-method.sh uninstall   takes it away. The history and the settings stay
#   input-method.sh restart     ends the process. The system starts it again when somebody types
#   input-method.sh status      says what is installed and running
#
# INSTALL_DIR is where it goes, if not to ~/Library/Input Methods.
set -eu
cd "$(dirname "$0")/.."
DIR="${INSTALL_DIR:-$HOME/Library/Input Methods}"
APP="$DIR/Sururi.app"

# Whether the system looks for input methods there.
is_known() {
    [ "$DIR" = "$HOME/Library/Input Methods" ] || [ "$DIR" = "/Library/Input Methods" ]
}

# The process of the installed app, and of no other.
running() {
    pgrep -f "^$APP/Contents/MacOS/Sururi" || true
}

stop() {
    pid=$(running)
    [ -z "$pid" ] || kill $pid
}

case "${1:-}" in
install)
    [ -d build/Sururi.app ] || {
        echo "There is no build/Sururi.app. Run make build first." >&2
        exit 1
    }
    mkdir -p "$DIR"
    rm -rf "${DIR:?}/Sururi.app"
    ditto build/Sururi.app "$APP"
    codesign --verify --strict "$APP"
    stop
    echo "Installed: $APP"
    if is_known; then swift tools/input-source.swift register "$APP"; fi
    ;;
uninstall)
    if [ ! -d "$APP" ]; then
        echo "Not installed: $APP"
        exit 0
    fi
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
        echo "Running: process $pid, memory $(top -l 1 -pid "$pid" -stats mem | tail -1 | tr -d ' ')"
    fi
    ;;
*)
    sed -n '2,9s/^# \{0,1\}//p' "$0" >&2
    exit 2
    ;;
esac
