#!/bin/bash
# No live network, sudo or browser configuration. Run from the repository root.
set -eu
sandbox=$(mktemp -d)
trap 'rm -rf -- "$sandbox"' EXIT
export HOME="$sandbox/home"
workdir=$sandbox
set --
source <(sed -e 's|/etc/|$sandbox/etc/|g' -e '/^_main /d' main.sh)
OS=Linux
_run() {
    case "${!#}" in
        "$sandbox"/*) "$@" ;;
        *) echo "Outside test directory" >&2; return 1 ;;
    esac
}
flatpak() { echo x86_64; }
curl() {
    local dest
    while [ "$1" != -o ]; do shift; done
    dest=$2
    if [ "${broken:-}" = yes ]; then echo incomplete > "$dest"; return; fi
    cp "${4#"$BASEURL/"}" "$dest"
}
open() { echo "$*" >> "$sandbox/opened"; }
plutil() { test -s "$2"; }

_apply install Brave <<< ""
test ! -e "$workdir/policy.json"
for browser in Brave "Google Chrome" Chromium "Mozilla Firefox" "Chromium Flatpak" "Mozilla Firefox Flatpak"; do
    _apply install "$browser" <<< y
    _apply install "$browser" <<< y
    _apply remove "$browser" <<< $'y\ny'
done
test -z "$(find "$sandbox/etc" "$HOME" -name '*.json')"

# Choose every menu entry, so a label that _apply does not know fails here.
mkdir "$sandbox/bin"
printf '#!/bin/sh\n[ "$1" = list ] && printf "org.chromium.Chromium\\norg.mozilla.firefox\\n" || echo x86_64\n' > "$sandbox/bin/flatpak"
for name in google-chrome chromium firefox brave-browser; do
    printf '#!/bin/sh\n' > "$sandbox/bin/$name"
done
chmod +x "$sandbox/bin"/*
unset -f flatpak
PATH="$sandbox/bin:$PATH" COLUMNS=1
for action in "Update 7" "Remove 0"; do
    numbers=$(_menu 2>&1 < /dev/null | sed -n "s/^ *\([0-9]*\)) .*: ${action% *} settings\$/\1/p" | sort -rn)
    test "$(wc -w <<< "$numbers")" = 6
    for number in $numbers; do
        output=$(_menu 2>&1 <<< "$number"$'\ny\ny\n')
        if grep -F "Action stopped" <<< "$output"; then echo "$output"; exit 1; fi
    done
    test "$(find "$sandbox/etc" "$HOME" -name '*.json' | wc -l)" = "${action#* }"
done

target="$sandbox/etc/firefox/policies/policies.json"
echo custom > "$target"
if broken=yes _apply install "Mozilla Firefox" <<< y; then exit 1; fi
grep -qx custom "$target"
if _apply install "Mozilla Firefox" <<< ""; then exit 1; fi
grep -qx custom "$target"
_apply install "Mozilla Firefox" <<< y
cmp "$target" firefox/policies.json
grep -qx custom "$target.jtb-backup"
# Upgrade, keep the original backup, refuse edits, then remove with an older release.
echo '{"policies":{"DisableTelemetry":true}}' > "$sandbox/new.json"
local_file="$sandbox/new.json"
_apply install "Mozilla Firefox"
unset local_file
cmp "$target" "$sandbox/new.json"
grep -qx custom "$target.jtb-backup"
echo changed > "$target"
if _apply remove "Mozilla Firefox" <<< y; then exit 1; fi
if _apply install "Mozilla Firefox" <<< y; then exit 1; fi
cp "$sandbox/new.json" "$target"
_apply remove "Mozilla Firefox" <<< y
test ! -e "$target.jtb-state"
grep -qx custom "$target"
if _apply remove "Mozilla Firefox" <<< y; then exit 1; fi
grep -qx custom "$target"
ln -s "$target" "$sandbox/link"
scope=user
if _write_policy firefox/policies.json "$sandbox/link" <<< y; then exit 1; fi

OS=Darwin
for browser in Brave Chromium "Google Chrome" "Microsoft Edge" "Mozilla Firefox"; do
    _apply install "$browser" <<< yes
    _apply remove "$browser"
done
test "$(grep -c mobileconfig "$sandbox/opened")" = 5
echo "Installer checks passed"
