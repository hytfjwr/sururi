#!/bin/sh
# Offers a release to the Homebrew tap, where people install Sururi from:
#
#   update-tap.sh <version> <Sururi.zip>
#
# It opens a pull request in the tap, which merges it by itself once its checks have passed. GH_TOKEN has
# to be allowed to change the contents and the pull requests of the tap.
set -eu
[ $# = 2 ] || {
    sed -n '2,4s/^# \{0,1\}//p' "$0" >&2
    exit 2
}
VERSION=$1
SUM=$(shasum -a 256 < "$2")
SUM=${SUM%% *}
TAP=hytfjwr/homebrew-tap
BRANCH="release/sururi-v$VERSION"

WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT
git clone --quiet --depth 1 "https://github.com/$TAP.git" "$WORK/tap"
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
git -c credential.helper= -c credential.helper='!gh auth git-credential' push --quiet --force origin "HEAD:refs/heads/$BRANCH"
if [ -z "$(gh pr list --repo "$TAP" --head "$BRANCH" --json number --jq '.[].number')" ]; then
    gh pr create --repo "$TAP" --head "$BRANCH" --title "sururi v$VERSION" --body "Update sururi to v$VERSION.

- URL: https://github.com/hytfjwr/sururi/releases/download/v$VERSION/Sururi.zip
- SHA256: \`$SUM\`"
fi
