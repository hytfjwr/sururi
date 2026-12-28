#!/bin/sh
# Offers a release to the Homebrew tap, where people install Sururi from:
#
#   update-tap.sh <version> <Sururi.zip>
#   update-tap.sh --check
#
# It opens a pull request in the tap, which merges it by itself once its checks have passed. GH_TOKEN has
# to be allowed to change the contents and the pull requests of the tap. --check only says whether it is.
set -eu
TAP=hytfjwr/homebrew-tap
WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT

fetch() {
    git clone --quiet --depth 1 "https://github.com/$TAP.git" "$WORK/tap"
}
push() {
    git -C "$WORK/tap" -c credential.helper= -c credential.helper='!gh auth git-credential' push --quiet "$@"
}

if [ $# = 1 ] && [ "$1" = --check ]; then
    fetch
    push --dry-run origin HEAD:refs/heads/release/check || {
        echo "GH_TOKEN is not allowed to change the contents of $TAP." >&2
        exit 1
    }
    # There is no such branch, so nothing is opened: the answer is 422, or 403 where the right is missing.
    ANSWER=$(gh api "repos/$TAP/pulls" -f title=check -f head=release/none -f base=main 2>&1 || true)
    case $ANSWER in
        *"HTTP 422"*) echo "GH_TOKEN is allowed to offer a release to $TAP." ;;
        *)
            echo "GH_TOKEN is not allowed to open a pull request in $TAP: $ANSWER" >&2
            exit 1
            ;;
    esac
    exit 0
fi

[ $# = 2 ] || {
    sed -n '2,5s/^# \{0,1\}//p' "$0" >&2
    exit 2
}
VERSION=$1
SUM=$(shasum -a 256 < "$2")
SUM=${SUM%% *}
BRANCH="release/sururi-v$VERSION"

fetch
# The job of an old release may be run again, and must not take the tap back to it.
HAS=$(sed -n 's/^ *version "\(.*\)"$/\1/p' "$WORK/tap/Casks/sururi.rb" 2> /dev/null || true)
[ "$(printf '%s\n' "$HAS" "$VERSION" | sort -V | tail -n 1)" = "$VERSION" ] || {
    echo "The tap has $HAS already, which is newer than $VERSION." >&2
    exit 1
}
sed -e "s/@VERSION@/$VERSION/" -e "s/@SHA256@/$SUM/" packaging/homebrew/sururi.rb.in > "$WORK/tap/Casks/sururi.rb"
cd "$WORK/tap"
git add Casks/sururi.rb
if git diff --cached --quiet; then
    echo "The tap has $VERSION already."
    exit 0
fi
git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
    commit --quiet -m "sururi v$VERSION"
# The branch is of no use to anybody else, so what an earlier try has left there may go.
push --force origin "HEAD:refs/heads/$BRANCH"
if [ -z "$(gh pr list --repo "$TAP" --head "$BRANCH" --json number --jq '.[].number')" ]; then
    gh pr create --repo "$TAP" --head "$BRANCH" --title "sururi v$VERSION" --body "Update sururi to v$VERSION.

- URL: https://github.com/hytfjwr/sururi/releases/download/v$VERSION/Sururi.zip
- SHA256: \`$SUM\`"
fi
