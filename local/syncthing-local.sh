#!/bin/bash
# Build this fork and run it on this Mac and on a Linux server.
# Personal file: lives on features/tiliakoos only, never in a PR diff.
#
#   local/syncthing-local.sh update    merge the newest stable Syncthing release, then install
#   local/syncthing-local.sh install   build the current branch and install it on both machines
#   local/syncthing-local.sh check     refresh the fork's main and say if a new release is out
#
# Settings, kept out of this public repository: ~/.config/syncthing-local/env
#   REMOTE=user@host   the Linux server, reached with SSH
set -euo pipefail

export PATH="/opt/homebrew/bin:$HOME/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
cd "$(dirname "$0")/.."

BRANCH="features/tiliakoos"
SETTINGS="$HOME/.config/syncthing-local/env"
BUILD_DIR="$HOME/Library/Caches/syncthing-local"
BIN_DIR=".local/lib/syncthing"   # under the home folder, on both machines
GUI="http://127.0.0.1:8384"
TAGS="sqlite_omit_load_extension sqlite_dbstat"

die() { echo "✗ $*" >&2; exit 1; }

newest_release() { git tag --list 'v[0-9]*' --sort=-version:refname | grep -vE -- '-' | head -1; }

fetch() { git fetch --quiet --tags upstream; }

load_remote() {
    [ -f "$SETTINGS" ] || die "$SETTINGS is missing"
    # shellcheck disable=SC1090
    . "$SETTINGS"
    [ -n "${REMOTE:-}" ] || die "REMOTE is not set in $SETTINGS"
}

# Waits up to 90 seconds until the Syncthing on this machine reports the version given as $1.
# Sent to the server as text too, so it must stand on its own.
WAIT_FOR='
wait_for() {
    for _ in $(seq 1 45); do
        sleep 2
        key=$(sed -n "s:.*<apikey>\(.*\)</apikey>.*:\1:p" "$CONFIG" | head -1)
        curl -fsS -m 5 -H "X-API-Key: $key" '"$GUI"'/rest/system/version 2>/dev/null | grep -qF "\"$1\"" && return 0
    done
    return 1
}'

version_of() { "$1" --version | awk '{print $2}'; }

install_remote() {
    local version="$1"
    scp -q "$BUILD_DIR/syncthing-linux" "$REMOTE:$BIN_DIR/syncthing.new"
    ssh "$REMOTE" bash -s -- "$version" "$BIN_DIR" <<EOF
set -euo pipefail
CONFIG="\$HOME/.local/state/syncthing/config.xml"
$WAIT_FOR
cd "\$HOME/\$2"
chmod 755 syncthing.new
./syncthing.new --version >/dev/null
[ ! -f syncthing ] || cp -p syncthing syncthing.previous
mv syncthing.new syncthing
systemctl --user restart syncthing.service
if ! wait_for "\$1"; then
    echo "✗ the new version did not start on \$(hostname)" >&2
    if [ -f syncthing.previous ]; then
        # Linux refuses a write into a running program, so replace the file instead.
        cp -p syncthing.previous syncthing.new && mv syncthing.new syncthing
        systemctl --user restart syncthing.service
        echo "  put the previous version back" >&2
    fi
    exit 1
fi
EOF
    echo "✓ $REMOTE runs $version"
}

# The menu bar app starts the binary again as soon as it exits.
restart_mac() {
    local key
    key=$(sed -n 's:.*<apikey>\(.*\)</apikey>.*:\1:p' "$CONFIG" | head -1)
    curl -fsS -m 10 -X POST -H "X-API-Key: $key" "$GUI/rest/system/restart" >/dev/null 2>&1 || open -a Syncthing
}

install_mac() {
    local version="$1" dir="$HOME/$BIN_DIR"
    CONFIG="$HOME/Library/Application Support/Syncthing/config.xml"
    eval "$WAIT_FOR"
    mkdir -p "$dir"
    [ ! -f "$dir/syncthing" ] || cp -p "$dir/syncthing" "$dir/syncthing.previous"
    # A new file, not a write into the running one: macOS kills a program whose file changes.
    cp "$BUILD_DIR/syncthing-mac" "$dir/syncthing.new"
    mv "$dir/syncthing.new" "$dir/syncthing"
    restart_mac
    if ! wait_for "$version"; then
        if [ -f "$dir/syncthing.previous" ]; then
            cp -p "$dir/syncthing.previous" "$dir/syncthing.new" && mv "$dir/syncthing.new" "$dir/syncthing"
            restart_mac
        fi
        die "the new version did not start on this Mac; the previous one is back"
    fi
    echo "✓ this Mac runs $version"
}

build() {
    mkdir -p "$BUILD_DIR"
    echo "Building for this Mac and for Linux…"
    go run build.go -no-upgrade -tags "$TAGS" -build-out "$BUILD_DIR/syncthing-mac" build syncthing
    # Without cgo this needs no Linux compiler. Syncthing then uses its pure Go SQLite.
    CGO_ENABLED=0 go run build.go -goos linux -goarch amd64 -no-upgrade -tags "netgo osusergo" \
        -build-out "$BUILD_DIR/syncthing-linux" build syncthing
}

install() {
    load_remote
    ssh -o ConnectTimeout=10 "$REMOTE" "mkdir -p $BIN_DIR" || die "$REMOTE does not answer; nothing was changed"
    build
    local version
    version=$(version_of "$BUILD_DIR/syncthing-mac")
    install_remote "$version"
    install_mac "$version"
}

update() {
    [ "$(git branch --show-current)" = "$BRANCH" ] || die "check out $BRANCH first"
    [ -z "$(git status --porcelain)" ] || die "commit or stash your changes first"
    fetch
    local tag
    tag=$(newest_release)
    if git merge-base --is-ancestor "$tag" HEAD; then
        echo "Already on the newest release, $tag."
        return
    fi
    git merge --no-edit "$tag" ||
        die "$tag conflicts with your changes. Resolve it, commit, and run '$0 install', or undo it with 'git merge --abort'."
    install
    git push --quiet origin "$BRANCH"
    echo "✓ updated to $tag"
}

check() {
    fetch
    git push --quiet origin refs/remotes/upstream/main:refs/heads/main
    local tag
    tag=$(newest_release)
    if git merge-base --is-ancestor "$tag" "$BRANCH"; then
        echo "$(date '+%F %T') up to date with $tag"
    else
        echo "$(date '+%F %T') $tag is out"
        osascript -e "display notification \"Run local/syncthing-local.sh update in the syncthing fork.\" with title \"Syncthing $tag is out\""
    fi
}

case "${1:-}" in
    update | install | check) "$1" ;;
    *) sed -n '5,7s/^# *//p' "$0"; exit 2 ;;
esac
