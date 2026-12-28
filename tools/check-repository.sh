#!/bin/sh
# Checks what is around the code: the workflows of GitHub for mistakes and for holes, and everything that
# was ever committed for keys and passwords.
#
# The three programs for it are fetched at a fixed version with a fixed checksum, so that they are the
# same here and on GitHub. To take newer ones, change the versions and the sums below.
set -eu
cd "$(dirname "$0")/.."
ACTIONLINT=1.7.12
ZIZMOR=1.33.1
GITLEAKS=8.30.1
case "$(uname -s)-$(uname -m)" in
Darwin-arm64)
    set -- darwin_arm64 aba9ced2dee8d27fecca3dc7feb1a7f9a52caefa1eb46f3271ea66b6e0e6953f \
        aarch64-apple-darwin 68516d45723aac36e9c87c47d56e8418009fcb919c6ceb44514d85b9d0c1c011 \
        darwin_arm64 b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5
    ;;
Linux-x86_64)
    set -- linux_amd64 8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8 \
        x86_64-unknown-linux-gnu 3e6a301c7a820a2501915f5a9de8c0486da82bdec7965f068477538a98743d43 \
        linux_x64 551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb
    ;;
*)
    echo "There are no checkers for $(uname -s) on $(uname -m)." >&2
    exit 2
    ;;
esac

ROOT="${SURURI_CACHE:-$HOME/.cache/sururi}"
# fetch <name> <version> <address> <sha256> prints the path of the program, and downloads it if needed.
fetch() {
    dir="$ROOT/$1-$2"
    if [ ! -x "$dir/$1" ]; then
        mkdir -p "$dir"
        new=$(mktemp -d "$dir/new.XXXXXX")
        tools/download.sh "https://github.com/$3" "$4" "$new/archive.tar.gz"
        tar -xzf "$new/archive.tar.gz" -C "$new" "$1"
        mv "$new/$1" "$dir/$1"
        rm -rf "${new:?}"
    fi
    echo "$dir/$1"
}
actionlint=$(fetch actionlint "$ACTIONLINT" "rhysd/actionlint/releases/download/v$ACTIONLINT/actionlint_${ACTIONLINT}_$1.tar.gz" "$2")
zizmor=$(fetch zizmor "$ZIZMOR" "zizmorcore/zizmor/releases/download/v$ZIZMOR/zizmor-$3.tar.gz" "$4")
gitleaks=$(fetch gitleaks "$GITLEAKS" "gitleaks/gitleaks/releases/download/v$GITLEAKS/gitleaks_${GITLEAKS}_$5.tar.gz" "$6")

# Without shellcheck and pyflakes, which are not on every computer.
"$actionlint" -shellcheck= -pyflakes=
echo "The workflows have no mistakes."
# Offline, so that it needs no token and says the same tomorrow.
"$zizmor" --offline --persona pedantic .github
"$gitleaks" git --no-banner --redact --log-level warn .
echo "No keys or passwords in $(git rev-list --count --all) commits."
