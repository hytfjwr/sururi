#!/bin/sh
# Compares what the engine needs with what it needed at another commit, and prints a table in Markdown.
#
#   compare-speed.sh [<commit>]     by default, where this branch has left main
#
# It counts the instructions that the processor carries out, not the time: they do not depend on how fast a
# machine is, or on what else it has to do. bench.speed does the work, the same in both versions.
set -eu
cd "$(dirname "$0")/.."
BASE=$(git merge-base HEAD "${1:-origin/main}")
OLD="build/compare/$BASE"
PHRASES=engine/bench/data/everyday.tsv
SPEED=engine/bench/src/speed.blood
mkdir -p build/compare

# compile <folder>: builds bench.speed there.
compile() (cd "$1/engine" && "$(../tools/fetch-blood.sh)/blood" build bench.speed.main -o ../build/speed)

# The other version is built from its own files, but for bench.speed, unless that does not fit there.
old() {
    [ -f "$OLD/build/sururi.dic" ] || {
        rm -rf "${OLD:?}"
        mkdir "$OLD"
        git archive "$BASE" | tar -x -C "$OLD"
        "$OLD/tools/build-dictionary.sh" || return 1
    }
    cp "$SPEED" "$OLD/$SPEED"
    compile "$OLD" || { git show "$BASE:$SPEED" > "$OLD/$SPEED" && compile "$OLD"; }
}
compile . > build/compare/new.log 2>&1 || {
    cat build/compare/new.log >&2
    exit 1
}
old > build/compare/old.log 2>&1 || {
    echo "$BASE cannot be measured:" >&2
    tail -5 build/compare/old.log >&2
    OLD=
}

# count <program> <arguments>...: the instructions of a run.
case $(uname) in
Darwin) count() { /usr/bin/time -l "$@" 2>&1 > /dev/null | awk '/instructions retired/ { print $1 }'; } ;;
*) count() { perf stat -x, -e instructions:u -- "$@" 2>&1 > /dev/null | cut -d, -f1; } ;;
esac

# need <folder> <part>: the instructions for one key, one conversion and so on. The difference of two runs
# leaves out what comes before, such as making up a history.
need() {
    [ -n "$1" ] || return 0
    things=$("$1/build/speed" "$1/build/sururi.dic" $PHRASES "$2" 0) || things=
    once=$(count "$1/build/speed" "$1/build/sururi.dic" $PHRASES "$2" 1)
    again=$(count "$1/build/speed" "$1/build/sururi.dic" $PHRASES "$2" 3)
    [ "${things:-0}" -gt 0 ] && [ "${once:-0}" -gt 0 ] && [ "${again:-0}" -gt 0 ] || {
        echo "Cannot measure $2 in $1: a run failed, or this machine does not count instructions." >&2
        exit 1
    }
    echo $(((again - once) / 2 / things))
}
# bytes <folder>: the size of the index of the history, and that of the dictionary.
index() { [ -z "$1" ] || "$1/build/speed" "$1/build/sururi.dic" $PHRASES size 0; }
dictionary() { [ -z "$1" ] || wc -c < "$1/build/sururi.dic"; }

# row <name> <unit> <word for more> <before> <now>
row() {
    awk -v name="$1" -v unit="$2" -v more="$3" -v before="$4" -v now="$5" 'BEGIN {
        printf "| %s | ", name
        if (before == "") { printf "n/a | %.2f %s | |\n", now / 1e6, unit; exit }
        change = 100 * (now / before - 1)
        flag = change >= 3 ? " **" more "**" : ""
        printf "%.2f %s | %.2f %s | %+.1f%%%s |\n", before / 1e6, unit, now / 1e6, unit, change, flag
    }'
}

echo "### What the engine needs"
echo
echo "| | $(git rev-parse --short "$BASE") | now | |"
echo "| --- | ---: | ---: | ---: |"
# The values are assigned first: a failure inside the arguments of row would be lost.
while read -r part name; do
    before=$(need "$OLD" "$part")
    now=$(need . "$part")
    row "$name" M slower "$before" "$now"
done << END
key A key
behind A key behind 100 kana
convert20 Converting 20 kana
convert60 Converting 60 kana
load Loading 100,000 records
search Searching 100,000 records
END
before=$(index "$OLD")
now=$(index .)
row "The index of 100,000 records" MB larger "$before" "$now"
before=$(dictionary "$OLD")
now=$(dictionary .)
row "The dictionary" MB larger "$before" "$now"
echo
echo "M is a million instructions. Their number does not depend on how fast the machine is."
