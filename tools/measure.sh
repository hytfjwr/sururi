#!/bin/sh
# Measures how fast and how large Sururi is while the readings of mozc's examples are typed.
# measure.sh <records> does so on a made-up history of that size, which it keeps in build/.
set -eu
cd "$(dirname "$0")/.."
RECORDS="${1:-0}"
case "$RECORDS" in
*[!0-9]*)
    echo "Usage: measure.sh [records], where records is a whole number, 0 or more" >&2
    exit 2
    ;;
esac
EXAMPLES="$(tools/fetch-mozc-data.sh)/src/data/dictionary_oss/evaluation.tsv"
METER=app/.build/release/Meter
mkdir -p build
swift build --package-path app -c release --product Meter > build/meter.log 2>&1 || {
    cat build/meter.log
    exit 1
}
if [ "$RECORDS" = 0 ]; then
    echo "Without a history"
    set --
else
    echo "With a history of $RECORDS records"
    HISTORY="build/history-$RECORDS"
    # Made under another name, so that one that stopped halfway is not taken for a whole one.
    [ -d "$HISTORY" ] || {
        rm -rf "${HISTORY:?}.new"
        "$METER" make "$HISTORY.new" "$RECORDS"
        mv "$HISTORY.new" "$HISTORY"
    }
    # The measuring adds to the history, so it gets a copy.
    COPY=$(mktemp -d)
    trap 'rm -rf "${COPY:?}"' EXIT
    cp -R "$HISTORY/." "$COPY"
    set -- "$COPY"
fi
echo
echo "Predicting and converting:"
"$METER" keys "$EXAMPLES" "$@"
echo
echo "The whole app with its windows:"
"$METER" app "$EXAMPLES" "$@"
