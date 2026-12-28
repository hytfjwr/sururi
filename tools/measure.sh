#!/bin/sh
# Measures how fast and how large Sururi is while the readings of mozc's examples are typed.
# measure.sh <records> does so on a made-up history of that size, which it keeps in build/.
set -eu
cd "$(dirname "$0")/.."
RECORDS="${1:-0}"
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
    [ -d "$HISTORY" ] || "$METER" make "$HISTORY" "$RECORDS"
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
