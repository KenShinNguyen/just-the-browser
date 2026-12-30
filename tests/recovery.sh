#!/bin/bash
# Interrupt the Linux installer at every privileged step, then check that the
# next run repairs it. Uses temporary files only. Run from the repository root.
set -u
top=$(mktemp -d)
trap 'rm -rf -- "$top"' EXIT
set --
source <(sed -e '/^_main /d' main.sh)
scope=user
printf 'original\n' > "$top/original"
printf 'release one\n' > "$top/one"
printf 'release two\n' > "$top/two"

# mode=stop: nothing works from step $stop_at on, like a killed script or a lost disk.
# mode=fail: only that step fails. Both leave a partly written file behind.
_run() {
    local step
    echo x >> "$sandbox/steps"
    step=$(wc -l < "$sandbox/steps")
    if [ "$step" -eq "$stop_at" ] || { [ "$mode" = stop ] && [ "$step" -gt "$stop_at" ]; }; then
        if [ "$step" -eq "$stop_at" ]; then
            case "$1" in install|cp) echo partial > "${!#}" ;; esac
        fi
        return 1
    fi
    "$@"
}
fail() { echo "FAIL: $*" >&2; ls -lAR "$sandbox/etc" >&2; exit 1; }
same() { cmp -s "$1" "$2" || fail "$context: $2 does not match $1"; }
quiet() { "$@" <<< $'y\ny' > "$sandbox/log" 2>&1; }

# Chromium browsers use a "managed" folder. Firefox reads a single file.
use_folder() {
    folder=$1
    sandbox=$top/$2
    workdir=$sandbox/work
    target=$sandbox/etc/browser/$folder/policy.json
    records=$target
    [ "$folder" != policies/managed ] || records=$sandbox/etc/browser/policies/policy.json
}
begin() {
    rm -rf "$sandbox"
    mkdir -p "$(dirname "$target")" "$workdir"
    mode=none stop_at=0
    : > "$sandbox/steps"
    if [ "$had_file" = yes ]; then cp "$top/original" "$target"; chmod 640 "$target"; fi
    if [ "$action" != install ]; then quiet _write_policy "$top/one" "$target" || fail setup; fi
    if [ "$layout" = old ]; then
        mv "$records.jtb-state" "$target.jtb-state"
        if [ "$had_file" = yes ]; then mv "$records.jtb-backup" "$target.jtb-backup"; fi
    fi
    : > "$sandbox/steps"
}
act() {
    case "$action" in
        install) quiet _write_policy "$top/one" "$target" ;;
        update) quiet _write_policy "$top/two" "$target" ;;
        remove) quiet _remove_policy "$target" ;;
    esac
}
only_policy_in_managed() {
    [ "$folder" != policies/managed ] ||
        [ -z "$(find "$(dirname "$target")" -mindepth 1 ! -name policy.json)" ] ||
        fail "$context: extra file in managed folder"
}
removed() {
    if [ "$had_file" = yes ]; then
        same "$top/original" "$target"
        [ "$(stat -c %a "$target")" = 640 ] || fail "$context: mode changed"
    else
        [ ! -e "$target" ] || fail "$context: file left behind"
    fi
    [ -z "$(find "$sandbox/etc" -name '*.jtb-*')" ] || fail "$context: records left behind"
}

interrupt_everywhere() {
    local cases=0 total fault n next
    layout=$1 action=$2
    for had_file in yes no; do
        context="$folder $layout $action had_file=$had_file"
        begin
        act || fail "$context without interruption: $(cat "$sandbox/log")"
        only_policy_in_managed
        total=$(wc -l < "$sandbox/steps")
        for fault in stop fail; do
            for ((n = 1; n <= total; n++)); do
                for next in install remove; do
                    context="$folder $layout $action had_file=$had_file $fault at $n/$total, then $next"
                    begin
                    mode=$fault stop_at=$n
                    act
                    mode=none stop_at=0
                    [ "$layout" = old ] || only_policy_in_managed
                    # The policy file is always complete, and the original is never lost.
                    if [ -e "$target" ]; then
                        cmp -s "$target" "$top/original" || cmp -s "$target" "$top/one" ||
                            cmp -s "$target" "$top/two" || fail "$context: partial policy"
                    fi
                    if [ "$had_file" = yes ]; then
                        cmp -s "$top/original" "$target" || cmp -s "$top/original" "$target.jtb-backup" ||
                            same "$top/original" "$records.jtb-backup"
                    fi
                    if [ "$next" = install ]; then
                        quiet _write_policy "$top/two" "$target" || fail "$context: $(cat "$sandbox/log")"
                        same "$top/two" "$target"
                        _check_state "$target" || fail "$context: bad state"
                        only_policy_in_managed
                    fi
                    if [ -e "$records.jtb-state" ] || [ -e "$target.jtb-state" ]; then
                        if [ -e "$target" ]; then
                            quiet _remove_policy "$target" || fail "$context: $(cat "$sandbox/log")"
                        else
                            quiet _move_records "$target" && _recover "$target" || fail "$context: record not cleared"
                        fi
                    fi
                    removed
                    cases=$((cases + 1))
                done
            done
        done
    done
    echo "$folder, $layout records, $action: $cases interruptions repaired"
}

special_cases() {
    action=install had_file=yes layout=new
    context="old backup, original in place"
    begin
    cp -p "$target" "$target.jtb-backup"
    quiet _write_policy "$top/one" "$target" || fail "$context"
    only_policy_in_managed
    quiet _remove_policy "$target" || fail "$context"
    removed

    context="old installation without a record"
    begin
    cp -p "$target" "$target.jtb-backup"
    cat "$top/one" > "$target"
    quiet _write_policy "$top/one" "$target" || fail "$context"
    only_policy_in_managed
    quiet _remove_policy "$target" || fail "$context"
    removed

    context="edited after interruption"
    begin
    mode=stop stop_at=8
    act && fail "$context: expected an interruption"
    mode=none stop_at=0
    grep -q '^pending ' "$records.jtb-state" || fail "$context: no pending record"
    echo edited > "$target"
    find "$sandbox/etc" -type f -exec sha256sum {} + | sort > "$sandbox/before"
    quiet _write_policy "$top/two" "$target" && fail "$context: installed"
    quiet _remove_policy "$target" && fail "$context: removed"
    find "$sandbox/etc" -type f -exec sha256sum {} + | sort | cmp - "$sandbox/before" || fail "$context"

    context="unknown backup"
    begin
    echo unknown > "$records.jtb-backup"
    quiet _write_policy "$top/one" "$target" && fail "$context: installed"
    same "$top/original" "$target"
    grep -qx unknown "$records.jtb-backup" || fail "$context"

    if [ "$folder" = policies/managed ]; then
        context="two different backups"
        begin
        echo first > "$target.jtb-backup"
        echo second > "$records.jtb-backup"
        quiet _write_policy "$top/one" "$target" && fail "$context: installed"
        same "$top/original" "$target"
        grep -qx first "$target.jtb-backup" && grep -qx second "$records.jtb-backup" || fail "$context"
    fi
    echo "$folder: special cases passed"
}

jobs=()
start() {
    (use_folder "$1" "job${#jobs[@]}" && "${@:2}") &
    jobs+=($!)
}
for action in install update remove; do
    start policies/managed interrupt_everywhere new "$action"
    start policies interrupt_everywhere new "$action"
done
start policies/managed interrupt_everywhere old update
start policies/managed interrupt_everywhere old remove
start policies/managed special_cases
start policies special_cases
result=0
for job in "${jobs[@]}"; do wait "$job" || result=1; done
[ "$result" = 0 ] && echo "Recovery checks passed"
exit "$result"
