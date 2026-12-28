#!/bin/bash
# Keep compatible with Bash 3.2 on macOS.
DEFAULT_URL="https://raw.githubusercontent.com/KenShinNguyen/just-the-browser/950e4dd84fcac594fea2cfcf00fff4df60a66d8d"
BASEURL="${1:-$DEFAULT_URL}"
OS=$(uname)

# BEGIN policy hashes
_expected_hash() {
    case "$1" in
        brave/brave.mobileconfig) echo 95add176f821ba62ac09c7b8d5ab621ab298332920dc6a164a0b2df8e1080b33 ;;
        brave/managed_policies.json) echo ed8857a34b1647f771d63a51a82dca7a39829983bd711f81222b9a11a073344d ;;
        chrome/chrome.mobileconfig) echo 2b53b649fdadf7d115ab21a92cd47e38de2ff509e8911a5905809af4fca18076 ;;
        chrome/managed_policies.json) echo f253dd563acd53cce4e682587736ce6e173e8811f62799d39719891f7100b471 ;;
        edge/edge.mobileconfig) echo 490beb7e8bb1a7994570a1be63fd703390f3219df9abb744ed8363892e219617 ;;
        firefox/firefox.mobileconfig) echo 540b89e12eaadb16e6edbf84a6c890e0c8937603fb478f327295a958df6fe8df ;;
        firefox/policies.json) echo 8c44431475cafe89917c5dbe56736600acfa6d2501f1fdfddc4561619ea4ff9d ;;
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

# Use a sibling temporary file so an interrupted download cannot truncate a live policy.
_write_policy() {
    local source=$1 target=$2 dir stage backup="$2.jtb-backup"
    dir=$(dirname "$target") || return 1
    if [ -L "$target" ] || { [ -e "$target" ] && [ ! -f "$target" ]; }; then
        echo "Refusing to replace $target."
        return 1
    fi
    if [ -f "$target" ]; then
        if cmp -s "$source" "$target"; then
            echo "Already up to date: $target"
            return 0
        fi
        if [ -e "$backup" ] || [ -L "$backup" ]; then
            echo "Review $target and $backup manually. Both were preserved."
            return 1
        fi
        _confirm "Back up $target to $backup and replace the original?" || return 1
        _run cp -p -- "$target" "$backup" || return 1
    fi
    _run mkdir -p -- "$dir" || return 1
    stage=$(_run mktemp "$dir/.jtb.XXXXXXXX") || return 1
    if ! _run install -m 0644 -- "$source" "$stage" || ! _run mv -fT -- "$stage" "$target"; then
        _run rm -f -- "$stage"
        return 1
    fi
    echo "Installed $target"
}

_remove_policy() {
    local path=$1 target=$2 hash backup="$2.jtb-backup"
    [ -f "$target" ] && [ ! -L "$target" ] || { echo "No regular policy file at $target."; return 1; }
    if [ "$BASEURL" = "$DEFAULT_URL" ]; then
        hash=$(_expected_hash "$path") || return 1
    else
        _download "$path" "$workdir/reference" || return 1
        hash=$(_digest "$workdir/reference") || return 1
    fi
    if [ "$(_digest "$target")" != "$hash" ]; then
        echo "$target differs from this release. Review it manually. No changes made."
        return 1
    fi
    if [ -e "$backup" ] || [ -L "$backup" ]; then
        [ -f "$backup" ] && [ ! -L "$backup" ] || return 1
        _confirm "Restore $backup over $target?" || return 1
        _run mv -fT -- "$backup" "$target" || return 1
        echo "Restored $target"
    else
        _confirm "Remove $target?" || return 1
        _run rm -- "$target" || return 1
        echo "Removed $target"
    fi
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
        "Google Chrome"|Chromium*) browser=chrome ;;
        "Mozilla Firefox"*) browser=firefox ;;
        "Microsoft Edge") browser=edge ;;
        Brave) browser=brave ;;
        *) return 1 ;;
    esac
    if [ "$browser" = brave ] && [ "$action" = install ]; then
        echo "Brave Origin covers most of these settings. This profile also changes DNS and default browser policies."
        _confirm "Apply the full Brave policy set?" || return 0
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
            if [ "$browser" = chrome ]; then
                targets=("$HOME/.local/share/flatpak/extension/org.chromium.Chromium.Extension.just-the-browser/$arch/1/policies/managed/managed_policies.json")
            else
                targets=("$HOME/.local/share/flatpak/extension/org.mozilla.firefox.systemconfig/$arch/stable/policies/policies.json")
            fi ;;
        *) return 1 ;;
    esac
    if [ "$action" = install ]; then
        _download "$path" "$workdir/policy.json" || return 1
        for target in "${targets[@]}"; do
            _write_policy "$workdir/policy.json" "$target" || return 1
        done
    else
        for target in "${targets[@]}"; do
            [ -e "$target" ] || { echo "No file at $target"; continue; }
            _remove_policy "$path" "$target" || return 1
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
        options+=("Firefox Flatpak: Update settings")
        options+=("Firefox Flatpak: Remove settings")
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
    local choice="" action
    workdir=$(mktemp -d "${TMPDIR:-/tmp}/jtb.XXXXXXXX") || return 1
    trap 'rm -f -- "$workdir"/{policy.json,reference,chrome.mobileconfig,edge.mobileconfig,firefox.mobileconfig,brave.mobileconfig}; rmdir -- "$workdir"' EXIT
    if [ "$BASEURL" != "$DEFAULT_URL" ]; then
        echo "Custom source $BASEURL bypasses release checksums."
        _confirm "Trust this source?" || return 0
    fi
    while [ "$choice" != Exit ]; do
        _menu
    done
}

_main
