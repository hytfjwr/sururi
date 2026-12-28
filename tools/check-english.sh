#!/bin/sh
# Measures how well English words are told from Japanese typing, and fails if a goal is missed.
# The details are left in build/check-english.
set -eu
cd "$(dirname "$0")/.."
BLOOD="$(tools/fetch-blood.sh)/blood"
MOZC="$(tools/fetch-mozc-data.sh)/src/data"
SCOWL="$(tools/fetch-scowl.sh)/final"
OUT=build/check-english
DATA=engine/bench/data
[ -f build/sururi.dic ] || tools/build-dictionary.sh
mkdir -p "$OUT"
(cd engine && "$BLOOD" build bench.mix.main -o ../build/mix)
(cd engine && "$BLOOD" build bench.readings.main -o ../build/readings)
build/readings "$MOZC" words 40000 > "$OUT/words.txt"
build/readings "$MOZC" phrases 10000 > "$OUT/phrases.txt"
# Without those like word's.
cat "$SCOWL/english-words.10" "$SCOWL/english-words.20" | grep -v "'" > "$OUT/english.txt"

mix() { build/mix build/sururi.dic "$@"; }
mix sentences $DATA/mixed-tune.tsv > "$OUT/tune" &
mix sentences $DATA/mixed-held.tsv > "$OUT/held" &
mix pairs engine/tools/english.tsv $DATA/mixed-frames.txt > "$OUT/names" &
mix pairs "$OUT/english.txt" $DATA/mixed-frames.txt > "$OUT/english" &
mix japanese "$OUT/words.txt" > "$OUT/japanese-words" &
mix japanese "$OUT/phrases.txt" > "$OUT/japanese-phrases" &
mix typing $DATA/mixed-tune.tsv > "$OUT/typing" &
mix middle "$OUT/phrases.txt" > "$OUT/middle" &
wait

missed=0
# line <what> <file> <text in front of the percentage> [least|most <goal>]
line() {
    value=$(sed -n "s/.*$3\([0-9.]*\)%.*/\1/p" "$OUT/$2" | tail -1)
    goal=""
    if [ $# -gt 3 ]; then
        goal="(goal: at $4 $5%)"
        awk -v v="$value" -v how="$4" -v g="$5" \
            'BEGIN { exit !(v != "" && (how == "least" ? v + 0 >= g + 0 : v + 0 <= g + 0)) }' ||
            { missed=1; goal="$goal MISSED"; }
    fi
    printf '%-66s %6s%% %s\n' "$1" "$value" "$goal"
}
echo "Read as they were meant:"
line "  sentences that the weights were set with" tune "all: "
line "  sentences kept out of that" held "all: " least 90
line "  names and words of the own list in 14 sentences" names "others: " least 95
line "  the same, those that make kana as well" names "kana as well: "
line "  common English words in 14 sentences" english "others: " least 95
line "  the same, those that make kana as well" english "kana as well: "
echo "Japanese that turned into letters:"
line "  40,000 common words" japanese-words "turned into letters: " most 0.5
line "  10,000 sentences" japanese-phrases "turned into letters: " most 0.5
line "  the same, for a moment while typing" japanese-phrases "keys, " 
line "  with one kana missing in the middle" middle "middle: "
echo "Not yet as in the end, more than 2 keys in front of the cursor:"
line "  keys of the first sentences" typing "more than 2: "
exit $missed
