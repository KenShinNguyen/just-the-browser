#!/bin/bash
# Keep compatible with Bash 3.2 on macOS.
DEFAULT_URL="https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/05a1bf91cf9bd761461d24a53b498e7e34a86453"
BASEURL="${1:-$DEFAULT_URL}"
OS=$(uname)

# BEGIN policy hashes
_expected_hash() {
    case "$1" in
        brave/brave.mobileconfig) echo 9064348db2e664ef320f29b0cfacd718dfc9f9ba7f27502e5c37f5916a02c2b5 ;;
        brave/managed_policies.json) echo 70f456323592fcf5c444219fa106562b1f32a1c787026fb0126d95a7da55e656 ;;
        chrome/chrome.mobileconfig) echo 61c3ed9567bb9a87e7ee1ea6a6be82ff242188f27cf046532328ee7e864afbda ;;
        chrome/managed_policies.json) echo 7ec24a3568c70b5ba9cedd63b5b9ffdb2ad4d254bcf769e2fdedaee29e75833a ;;
        chromium/chromium.mobileconfig) echo 5eb10384b96266c79c96eb1e55da176429781f19edfe4eb16264e29024ad26c6 ;;
        chromium/managed_policies.json) echo 3201ac5c877c15793617d5b6a07c026d9651943c9daa5eba3b7a9b4ab7db24f8 ;;
        edge/edge.mobileconfig) echo 398c6ecfa95513537f2ab8ed56805a6d7e7dc7d30d997cf1613460fe724641d6 ;;
        firefox/firefox.mobileconfig) echo 88621bc5a2af04229001019d6aa019de2462c9f6d3b603dbc954788620e5871f ;;
        firefox/policies.json) echo f7804dfb732e37986438dedf012fe5fd6ccd3f2247adbed96c4dcebb06abe305 ;;
        *) return 1 ;;
    esac
}
# END policy hashes

_confirm() {
    local answer
    read -r -p "$1 [y/N] " answer || return 1
    case "$answer" in
        [yY]|[yY][eE][sS]) return 0 ;;
        *) return 1 ;;
    esac
}

# Only system policy writes need privilege. Downloads always run as the caller.
_run() {
    if [ "$scope" = user ] || [ "$EUID" = 0 ]; then
        "$@"
    elif command -v sudo >/dev/null; then
        sudo "$@"
    elif command -v doas >/dev/null; then
        doas "$@"
    else
        echo "System policies require sudo or doas." >&2
        return 1
    fi
}

_digest() {
    local result
    if command -v sha256sum >/dev/null; then
        result=$(sha256sum < "$1") || return 1
    else
        result=$(shasum -a 256 < "$1") || return 1
    fi
    printf '%s\n' "${result%% *}"
}

_download() {
    local path=$1 dest=$2 hash
    curl -q -fsSL --connect-timeout 15 --max-time 90 -o "$dest" -- "$BASEURL/$path" || return 1
    [ -s "$dest" ] || return 1
    if [ "$BASEURL" = "$DEFAULT_URL" ]; then
        hash=$(_expected_hash "$path") || return 1
        [ "$(_digest "$dest")" = "$hash" ] || { echo "Checksum mismatch for $path."; return 1; }
    fi
}

# Chromium browsers read every file in the managed folder, so a backup there would
# still apply. Keep records for that folder one level up.
_records() {
    local dir
    dir=$(dirname "$1")
    if [ "$(basename "$dir")" = managed ]; then
        echo "$(dirname "$dir")/$(basename "$1")"
    else
        echo "$1"
    fi
}

# Earlier releases kept the backup and state next to the policy. Repeating this is safe.
_move_records() {
    local target=$1 records suffix old new
    records=$(_records "$target")
    [ "$records" != "$target" ] || return 0
    for suffix in jtb-backup jtb-state; do
        old=$target.$suffix new=$records.$suffix
        if [ ! -e "$old" ] && [ ! -L "$old" ]; then continue; fi
        if [ -L "$old" ] || [ ! -f "$old" ] || [ -L "$new" ]; then
            echo "Unexpected file type at $old or $new. Preserving both."
            return 1
        elif [ ! -e "$new" ]; then
            _run mv -fT -- "$old" "$new" || return 1
            echo "Moved $old to $new. Browsers could read it as a policy."
        elif cmp -s "$old" "$new"; then
            _run rm -- "$old" || return 1
        else
            echo "$old and $new differ. Keep the one you need at $new, then try again."
            return 1
        fi
    done
}

# Linux state records the installed bytes, independent of the current release.
# Validate the original backup too. Never treat a matching filename as ownership.
_check_state() {
    local target=$1 records state backup version installed original
    records=$(_records "$target") state=$records.jtb-state backup=$records.jtb-backup
    [ -f "$state" ] && [ ! -L "$state" ] || return 1
    read -r version installed original < "$state" || return 1
    [ "$version" = v1 ] && [ -n "$installed" ] && [ -n "$original" ] || return 1
    [ -f "$target" ] && [ ! -L "$target" ] && [ "$(_digest "$target")" = "$installed" ] || return 1
    if [ "$original" = "-" ]; then
        [ ! -e "$backup" ] && [ ! -L "$backup" ]
    else
        [ -f "$backup" ] && [ ! -L "$backup" ] && [ "$(_digest "$backup")" = "$original" ]
    fi
}

# Print the checksum, or "-" when there is no file. Links and folders are errors.
_file_hash() {
    if [ -L "$1" ]; then
        return 1
    elif [ -e "$1" ]; then
        [ -f "$1" ] && _digest "$1"
    else
        echo -
    fi
}

# Stage outside the policy folder. Chromium reads every file in it, even hidden ones.
_replace_file() {
    local dir stage
    local -a copy=(install -m 0644)
    [ "${3:-}" != keep-mode ] || copy=(cp -p)
    dir=$(dirname "$(dirname "$2")") || return 1
    stage=$(_run mktemp "$dir/.jtb.XXXXXXXX") || return 1
    if ! _run "${copy[@]}" -- "$1" "$stage" || ! _run mv -fT -- "$stage" "$2"; then
        _run rm -f -- "$stage"
        return 1
    fi
}

_write_state() {
    local target=$1
    shift
    echo "$*" > "$workdir/version" || return 1
    _replace_file "$workdir/version" "$(_records "$target").jtb-state"
}

# Installation records "pending <new> <original> <previous>" before changing files.
# Finish or undo an interrupted change only when every file matches that record.
# Succeeds if it repaired something.
_recover() {
    local target=$1 records state backup version new original previous now saved
    records=$(_records "$target") state=$records.jtb-state backup=$records.jtb-backup
    [ -f "$state" ] && [ ! -L "$state" ] || return 1
    read -r version new original previous < "$state" || return 1
    now=$(_file_hash "$target") && saved=$(_file_hash "$backup") || return 1
    if [ "$version" = v1 ]; then
        # Removal restored the original but did not delete the record.
        [ "$saved" = - ] && [ "$now" = "$original" ] || return 1
        _run rm -- "$state"
    elif [ "$version" != pending ] || [ -z "$previous" ]; then
        return 1
    elif [ "$now" = "$new" ] && [ "$saved" = "$original" ]; then
        _write_state "$target" v1 "$new" "$original"
    elif [ "$now" != "$previous" ]; then
        return 1
    elif [ "$previous" = "$original" ]; then
        # The original is still in place. An identical backup is redundant.
        if [ "$saved" = "$original" ]; then
            _run rm -f -- "$backup" || return 1
        elif [ "$saved" != - ]; then
            return 1
        fi
        _run rm -- "$state"
    else
        [ "$saved" = "$original" ] || return 1
        _write_state "$target" v1 "$previous" "$original"
    fi
}

_write_policy() {
    local source=$1 target=$2 records state backup hash now saved original version applied=no
    records=$(_records "$target") state=$records.jtb-state backup=$records.jtb-backup
    hash=$(_digest "$source") || return 1
    now=$(_file_hash "$target") || { echo "Refusing to replace $target."; return 1; }
    _move_records "$target" || return 1
    if _recover "$target"; then
        echo "Repaired an interrupted change at $target."
    fi
    if [ -e "$state" ] || [ -L "$state" ]; then
        _check_state "$target" || { echo "Changed policy, state or backup at $target. Preserving all files."; return 1; }
        if cmp -s "$source" "$target"; then
            echo "Already up to date: $target"
            return 0
        fi
        read -r version saved original < "$state" || return 1
    else
        saved=$(_file_hash "$backup") || { echo "Unexpected backup at $backup."; return 1; }
        original=$now
        if [ "$saved" != - ] && [ "$saved" != "$now" ]; then
            # Earlier releases could stop before recording a finished installation.
            if [ "$now" = "$hash" ]; then
                _write_state "$target" v1 "$hash" "$saved" || return 1
                echo "Already installed. Recorded the existing backup: $backup"
                return 0
            fi
            echo "Untracked backup at $backup differs from $target. Keep the one you need as $target, move the other elsewhere, then try again."
            return 1
        fi
        if [ "$now" != - ]; then
            _confirm "Back up $target to $backup and replace the original?" || return 1
        fi
    fi
    _run mkdir -p -- "$(dirname "$target")" || return 1
    _write_state "$target" pending "$hash" "$original" "$now" || return 1
    if { [ "$original" = - ] || [ -e "$backup" ] || _replace_file "$target" "$backup" keep-mode; } &&
        _replace_file "$source" "$target"; then
        applied=yes
    fi
    _recover "$target"
    if [ "$applied" = yes ] && _check_state "$target"; then
        echo "Installed $target"
    else
        echo "Installation did not finish at $target. Run it again to repair it."
        return 1
    fi
}

_remove_policy() {
    local target=$1 records state backup
    records=$(_records "$target") state=$records.jtb-state backup=$records.jtb-backup
    _move_records "$target" || return 1
    if _recover "$target"; then
        echo "Repaired an interrupted change at $target."
        [ -e "$state" ] || return 0
    fi
    _check_state "$target" || { echo "Untracked or changed file at $target. Run the installation again if it was interrupted, or review it manually."; return 1; }
    if [ -f "$backup" ]; then
        _confirm "Restore $backup over $target?" || return 1
        _run mv -fT -- "$backup" "$target" || return 1
        echo "Restored $target"
    else
        _confirm "Remove $target?" || return 1
        _run rm -- "$target" || return 1
        echo "Removed $target"
    fi
    _run rm -- "$state" || return 1
}

_mac_profile() {
    local action=$1 browser=$2 label=$3 profile="$workdir/$2.mobileconfig"
    if [ "$browser" = firefox ] && [ -e /Applications/Firefox.app/Contents/Resources/distribution/policies.json ]; then
        echo "Existing Firefox distribution/policies.json left untouched. Check it for conflicting settings."
    fi
    if [ "$action" = install ]; then
        _download "$browser/$browser.mobileconfig" "$profile" || return 1
        plutil -lint "$profile" >/dev/null && open "$profile" || return 1
        echo "Review and install '$label settings' in System Settings > General > Device Management."
    else
        echo "Select '$label settings' in System Settings > General > Device Management and click remove (-)."
    fi
    echo "On macOS 12 or earlier, use System Preferences > Profiles."
    open -b com.apple.systempreferences
}

_apply() {
    local action=$1 label=$2 browser path arch target scope=system
    local -a targets
    case "$label" in
        "Google Chrome") browser=chrome ;;
        Chromium*) browser=chromium ;;
        "Mozilla Firefox"*) browser=firefox ;;
        "Microsoft Edge") browser=edge ;;
        Brave) browser=brave ;;
        *) return 1 ;;
    esac
    if [ "$browser" = brave ] && [ "$action" = install ]; then
        echo "Brave Origin covers most of these settings. This profile also changes DNS and default browser policies."
        _confirm "Apply these Brave settings?" || return 0
    fi
    if [ "$OS" = Darwin ]; then
        _mac_profile "$action" "$browser" "$label"
        return
    fi
    if [ "$browser" = firefox ]; then
        path=firefox/policies.json
    else
        path="$browser/managed_policies.json"
    fi
    case "$label" in
        "Google Chrome") targets=(/etc/opt/chrome/policies/managed/managed_policies.json) ;;
        Chromium) targets=(/etc/chromium-browser/policies/managed/managed_policies.json /etc/chromium/policies/managed/managed_policies.json) ;;
        Brave) targets=(/etc/brave/policies/managed/managed_policies.json) ;;
        "Mozilla Firefox") targets=(/etc/firefox/policies/policies.json) ;;
        *Flatpak)
            scope=user
            arch=$(flatpak --default-arch) || return 1
            if [ "$browser" = chromium ]; then
                targets=("$HOME/.local/share/flatpak/extension/org.chromium.Chromium.Extension.just-the-browser/$arch/1/policies/managed/managed_policies.json")
            else
                targets=("$HOME/.local/share/flatpak/extension/org.mozilla.firefox.systemconfig/$arch/stable/policies/policies.json")
            fi ;;
        *) return 1 ;;
    esac
    if [ "$action" = install ]; then
        if [ -n "${local_file:-}" ]; then
            cp -- "$local_file" "$workdir/policy.json" || return 1
            python3 -c 'import json,sys
with open(sys.argv[1]) as f:
    data = json.load(f)
if not isinstance(data, dict) or not data or (sys.argv[2] == "firefox") != ("policies" in data):
    sys.exit("Unexpected policy format")' "$workdir/policy.json" "$browser" || return 1
        else
            _download "$path" "$workdir/policy.json" || return 1
        fi
        for target in "${targets[@]}"; do
            _write_policy "$workdir/policy.json" "$target" || return 1
        done
    else
        for target in "${targets[@]}"; do
            if [ ! -e "$target" ]; then
                _move_records "$target" || return 1
                if _recover "$target"; then echo "Cleared an old record for $target."; fi
                echo "No file at $target"
                continue
            fi
            _remove_policy "$target" || return 1
        done
    fi
}


_menu() {
    # Create list for menu options
    declare -a options=()
    # Google Chrome without settings applied
    if [ "$OS" = "Darwin" ]; then
        options+=("Google Chrome: Update settings")
    elif [ "$OS" = "Linux" ] && { [ -x "$(command -v google-chrome)" ] || [ -x "$(command -v google-chrome-stable)" ]; }; then
        options+=("Google Chrome: Update settings")
    fi
    # Google Chrome with settings already applied
    if [ "$OS" = "Darwin" ]; then
        options+=("Google Chrome: Remove settings")
    elif [ "$OS" = "Linux" ] && [ -e "/etc/opt/chrome/policies/managed/managed_policies.json" ]; then
        options+=("Google Chrome: Remove settings")
    fi
    if [ "$OS" = Darwin ]; then
        options+=("Chromium: Update settings" "Chromium: Remove settings")
    fi
    # Chromium without settings applied
    if [ "$OS" = "Linux" ] && { [ -x "$(command -v chromium-browser)" ] || [ -x "$(command -v chromium)" ]; }; then
        options+=("Chromium: Update settings")
    fi
    # Chromium with settings already applied
    if [ "$OS" = "Linux" ] && [ -e "/etc/chromium-browser/policies/managed/managed_policies.json" ]; then
        options+=("Chromium: Remove settings")
    elif [ "$OS" = "Linux" ] && [ -e "/etc/chromium/policies/managed/managed_policies.json" ]; then
        options+=("Chromium: Remove settings")
    fi
    # Chromium Flatpak
    if [ "$OS" = "Linux" ] && [ -x "$(command -v flatpak)" ] && flatpak list --app --columns=application | grep -Fxq "org.chromium.Chromium"; then
        options+=("Chromium Flatpak: Update settings")
        options+=("Chromium Flatpak: Remove settings")
    fi
    # Microsoft Edge
    if [ "$OS" = "Darwin" ]; then
        options+=("Microsoft Edge: Update settings")
        options+=("Microsoft Edge: Remove settings")
    fi
    # Firefox without settings applied
    if [ "$OS" = "Darwin" ]; then
        options+=("Mozilla Firefox: Update settings")
    elif [ "$OS" = "Linux" ] && [ -x "$(command -v firefox)" ]; then
        options+=("Mozilla Firefox: Update settings")
    fi
    # Firefox with settings already applied
    if [ "$OS" = "Darwin" ]; then
        options+=("Mozilla Firefox: Remove settings")
    elif [ "$OS" = "Linux" ] && [ -e "/etc/firefox/policies/policies.json" ]; then
        options+=("Mozilla Firefox: Remove settings")
    fi
    # Firefox Flatpak
    if [ "$OS" = "Linux" ] && [ -x "$(command -v flatpak)" ] && flatpak list --app --columns=application | grep -Fxq "org.mozilla.firefox"; then
        options+=("Mozilla Firefox Flatpak: Update settings")
        options+=("Mozilla Firefox Flatpak: Remove settings")
    fi
    # Brave without settings applied
    if [ "$OS" = "Darwin" ]; then
        options+=("Brave: Update settings")
    elif [ "$OS" = "Linux" ] && [ -x "$(command -v brave-browser)" ]; then
        options+=("Brave: Update settings")
    fi
    # Brave with settings already applied
    if [ "$OS" = "Darwin" ]; then
        options+=("Brave: Remove settings")
    elif [ "$OS" = "Linux" ] && [ -e "/etc/brave/policies/managed/managed_policies.json" ]; then
        options+=("Brave: Remove settings")
    fi
    # Add exit option
    options+=("Exit")
    echo "Just the Browser ($OS)"
    echo "Choose a number. Restart the browser after changing settings."
    select choice in "${options[@]}"; do
        case "$choice" in
            Exit) return 0 ;;
            *": Update settings") action=install ;;
            *": Remove settings") action=remove ;;
            *) echo "Invalid option."; continue ;;
        esac
        _apply "$action" "${choice%:*}" || echo "Action stopped. Check the messages above."
        read -r -p "Press Enter/Return to continue." || return 0
        return 0
    done
    choice=Exit
}

_main() {
    local choice="" action local_file="" label
    workdir=$(mktemp -d "${TMPDIR:-/tmp}/jtb.XXXXXXXX") || return 1
    trap 'rm -f -- "$workdir"/{policy.json,version,chromium.mobileconfig,chrome.mobileconfig,edge.mobileconfig,firefox.mobileconfig,brave.mobileconfig}; rmdir -- "$workdir"' EXIT
    if [ "$BASEURL" = --install ]; then
        [ "$OS" = Linux ] && [ "$#" = 3 ] || { echo "Usage on Linux: bash main.sh --install browser file.json"; return 1; }
        case "$2" in
            chromium) label=Chromium ;;
            chrome) label="Google Chrome" ;;
            brave) label=Brave ;;
            firefox) label="Mozilla Firefox" ;;
            chromium-flatpak) label="Chromium Flatpak" ;;
            firefox-flatpak) label="Mozilla Firefox Flatpak" ;;
            *) echo "Unsupported target: $2"; return 1 ;;
        esac
        local_file=$3
        [ -s "$local_file" ] && [ -f "$local_file" ] || return 1
        _confirm "Apply trusted local file $local_file to $label?" || return 0
        _apply install "$label"
        return
    fi
    if [ "$BASEURL" != "$DEFAULT_URL" ]; then
        echo "Custom source $BASEURL bypasses release checksums."
        _confirm "Trust this source?" || return 0
    fi
    while [ "$choice" != Exit ]; do
        _menu
    done
}

_main "$@"
