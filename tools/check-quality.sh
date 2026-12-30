#!/bin/sh
# Scores conversion, the correction of typing mistakes, and how well English words are told from
# Japanese typing. Fails if a goal is missed. The details are left in build/quality.
set -eu
cd "$(dirname "$0")/.."
BLOOD="$(tools/fetch-blood.sh)/blood"
MOZC="$(tools/fetch-mozc-data.sh)/src/data"
SCOWL="$(tools/fetch-scowl.sh)/final"
OUT=build/quality
DATA=engine/bench/data
[ -f build/sururi.dic ] || tools/build-dictionary.sh
mkdir -p "$OUT"
for name in eval phrases user typo noise mix readings; do
    (cd engine && "$BLOOD" build "bench.$name.main" -o "../build/$name")
done
build/readings "$MOZC" words 40000 > "$OUT/words.txt"
build/readings "$MOZC" phrases 10000 > "$OUT/phrases.txt"
build/readings "$MOZC" names 1500 > "$OUT/people.txt"
# Without those like word's.
cat "$SCOWL/english-words.10" "$SCOWL/english-words.20" | grep -v "'" > "$OUT/english.txt"

# run <output> <program> <arguments>... leaves nothing behind that looks like a score if it fails.
run() {
    file="$OUT/$1"
    program="build/$2"
    shift 2
    "$program" build/sururi.dic "$@" > "$file" || rm -f "$file"
}
run eval eval "$MOZC/dictionary_oss/evaluation.tsv" -v &
run everyday phrases $DATA/everyday.tsv &
run user user $DATA/everyday.tsv &
run typo typo 1 3000 "$MOZC"/dictionary_oss/dictionary0*.txt &
run noise noise "$MOZC/dictionary_oss/evaluation.tsv" &
run tune mix sentences $DATA/mixed-tune.tsv &
run held mix sentences $DATA/mixed-held.tsv &
run names mix pairs engine/tools/english.tsv $DATA/mixed-frames.txt &
run english mix pairs "$OUT/english.txt" $DATA/mixed-frames.txt &
run unknown mix pairs $DATA/mixed-unknown.txt $DATA/mixed-frames.txt &
run people mix people "$OUT/people.txt" $DATA/mixed-frames.txt &
run letters mix pairs $DATA/mixed-letters.txt $DATA/mixed-frames.txt -c &
run learned mix learned "$OUT/phrases.txt" $DATA/mixed-frames.txt &
run japanese-words mix japanese "$OUT/words.txt" &
run japanese-phrases mix japanese "$OUT/phrases.txt" &
run typing mix typing $DATA/mixed-tune.tsv &
run middle mix middle "$OUT/phrases.txt" &
run cut mix cut "$OUT/phrases.txt" &
wait

missed=0
# line <what> <file> <text in front of the percentage> [least|most <goal>]
line() {
    value=$(sed -n "s/.*$3\([0-9.]*\)%.*/\1/p" "$OUT/$2" 2> /dev/null | tail -1)
    goal=""
    if [ $# -gt 3 ]; then
        goal="(goal: at $4 $5%)"
        # The percentage is cut off after one place, so a limit is checked against the "N of M" behind it.
        counts=$(sed -n "s/.*$3[0-9.]*%[^,;0-9]*, \([0-9][0-9]*\) of \([0-9][0-9]*\).*/\1 \2/p" "$OUT/$2" 2> /dev/null | tail -1)
        awk -v v="$value" -v how="$4" -v g="$5" -v counts="$counts" \
            'BEGIN { split(counts, c, " ")
                exit !(v != "" && (how == "least" ? v + 0 >= g + 0 : c[2] + 0 > 0 && 100 * c[1] <= g * c[2])) }' ||
            { missed=1; goal="$goal MISSED"; }
    fi
    # No value means that the program failed, which fails also a line without a goal.
    if [ -n "$value" ]; then
        value="$value%"
    else
        missed=1
        value=FAILED
    fi
    printf '%-66s %7s %s\n' "$1" "$value" "$goal"
}
echo "Converted as they were meant:"
line "  mozc's own examples that mozc converts" eval "mozc gets right: " least 80
line "  those that mozc misses" eval "mozc gets wrong: "
line "  everyday phrases with words that sound alike" everyday "right: " least 95
line "  the same, committed one by one" everyday "one by one: " least 95
echo "Everyday phrases with a word of the user dictionary:"
line "  it is a name in the phrase, and is found" user "found: " least 98
line "  it only seems to be in the phrase, which stays as it was" user "kept: " least 98
echo "The word among the first three, typed with a mistake:"
line "  a key beside the right one, swapped, missing or extra keys" typo "all: " least 80
echo "Typed without a mistake, but a correction is shown:"
line "  keys of mozc's examples" noise "corrected without a mistake: "
echo "Japanese and English told apart as it was meant:"
line "  sentences that the weights were set with" tune "all: "
line "  sentences kept out of that" held "all: " least 90
line "  names and words of the own list in 14 sentences" names "others: " least 95
line "  the same, those that make kana as well" names "kana as well: "
line "  common English words in 14 sentences" english "others: " least 95
line "  the same, those that make kana as well" english "kana as well: "
line "  names that the dictionary does not have, such as tealdeer" unknown "others: "
line "  1,500 Japanese names in letters with a capital" people "; all: "
line "  a single capital in front of a Japanese word" letters "others: "
line "  words that make kana as well, once they were chosen" learned "as before: "
echo "Japanese that turned into letters:"
line "  40,000 common words" japanese-words "turned into letters: " most 0.5
line "  10,000 sentences" japanese-phrases "turned into letters: " most 0.5
line "  the same, for a moment while typing" japanese-phrases "keys, "
line "  with one kana missing in the middle" middle "middle: "
line "  converted before the last key is typed" cut "last key: "
line "  10,000 sentences, after one of 24 words was chosen as letters" learned "into letters: "
echo "Not yet as in the end, more than 2 keys in front of the cursor:"
line "  keys of the first sentences" typing "more than 2: "
exit $missed
