#!/bin/bash
# Interrupt the Linux installer at every privileged step, then check that the
# next run repairs it. Uses temporary files only. Run from the repository root.
set -u
sandbox=$(mktemp -d)
trap 'rm -rf -- "$sandbox"' EXIT
workdir=$sandbox/work
set --
source <(sed -e '/^_main /d' main.sh)
scope=user
target=$sandbox/policies/managed/policy.json
printf 'original\n' > "$sandbox/original"
printf 'release one\n' > "$sandbox/one"
printf 'release two\n' > "$sandbox/two"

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
fail() { echo "FAIL: $*" >&2; ls -lA "$sandbox/policies/managed" >&2; exit 1; }
same() { cmp -s "$1" "$2" || fail "$context: $2 does not match $1"; }
quiet() { "$@" <<< $'y\ny' > "$sandbox/log" 2>&1; }
begin() {
    rm -rf "$sandbox/policies" "$workdir"
    mkdir -p "$sandbox/policies/managed" "$workdir"
    mode=none stop_at=0
    : > "$sandbox/steps"
    if [ "$had_file" = yes ]; then cp "$sandbox/original" "$target"; chmod 640 "$target"; fi
    if [ "$action" != install ]; then quiet _write_policy "$sandbox/one" "$target" || fail setup; fi
    : > "$sandbox/steps"
}
act() {
    case "$action" in
        install) quiet _write_policy "$sandbox/one" "$target" ;;
        update) quiet _write_policy "$sandbox/two" "$target" ;;
        remove) quiet _remove_policy "$target" ;;
    esac
}
removed() {
    if [ "$had_file" = yes ]; then
        same "$sandbox/original" "$target"
        [ "$(stat -c %a "$target")" = 640 ] || fail "$context: mode changed"
    else
        [ ! -e "$target" ] || fail "$context: file left behind"
    fi
    [ -z "$(find "$sandbox/policies/managed" -name '*jtb*')" ] || fail "$context: records left behind"
}

cases=0
for action in install update remove; do
    for had_file in yes no; do
        begin
        act || fail "$action without interruption"
        total=$(wc -l < "$sandbox/steps")
        for fault in stop fail; do
            for ((n = 1; n <= total; n++)); do
                for next in install remove; do
                    context="$action had_file=$had_file $fault at $n/$total, then $next"
                    begin
                    mode=$fault stop_at=$n
                    act
                    mode=none stop_at=0
                    [ -z "$(find "$sandbox/policies/managed" -name '.jtb.*')" ] || fail "$context: staged file in policy folder"
                    # The policy file is always complete, and the original is never lost.
                    if [ -e "$target" ]; then
                        cmp -s "$target" "$sandbox/original" || cmp -s "$target" "$sandbox/one" ||
                            cmp -s "$target" "$sandbox/two" || fail "$context: partial policy"
                    fi
                    if [ "$had_file" = yes ]; then
                        cmp -s "$target" "$sandbox/original" || same "$sandbox/original" "$target.jtb-backup"
                    fi
                    if [ "$next" = install ]; then
                        quiet _write_policy "$sandbox/two" "$target" || fail "$context: $(cat "$sandbox/log")"
                        same "$sandbox/two" "$target"
                        _check_state "$target" || fail "$context: bad state"
                    fi
                    if [ -e "$target.jtb-state" ]; then
                        if [ -e "$target" ]; then
                            quiet _remove_policy "$target" || fail "$context: $(cat "$sandbox/log")"
                        else
                            _recover "$target" || fail "$context: record not cleared"
                        fi
                    fi
                    removed
                    cases=$((cases + 1))
                done
            done
        done
    done
done

# Leftovers from releases without the pending record.
action=install had_file=yes context="old backup, original in place"
begin
cp -p "$target" "$target.jtb-backup"
quiet _write_policy "$sandbox/one" "$target" || fail "$context"
quiet _remove_policy "$target" || fail "$context"
removed
context="old installation without a record"
begin
cp -p "$target" "$target.jtb-backup"
cat "$sandbox/one" > "$target"
quiet _write_policy "$sandbox/one" "$target" || fail "$context"
quiet _remove_policy "$target" || fail "$context"
removed

# Never touch files edited after the interruption, or an unknown backup.
context="edited after interruption"
begin
mode=stop stop_at=8
act && fail "$context: expected an interruption"
mode=none stop_at=0
grep -q '^pending ' "$target.jtb-state" || fail "$context: no pending record"
echo edited > "$target"
cp -p "$target" "$sandbox/edited"
find "$sandbox/policies/managed" -type f -exec sha256sum {} + | sort > "$sandbox/before"
quiet _write_policy "$sandbox/two" "$target" && fail "$context: installed"
quiet _remove_policy "$target" && fail "$context: removed"
find "$sandbox/policies/managed" -type f -exec sha256sum {} + | sort | cmp - "$sandbox/before" || fail "$context"
context="unknown backup"
begin
echo unknown > "$target.jtb-backup"
quiet _write_policy "$sandbox/one" "$target" && fail "$context: installed"
same "$sandbox/original" "$target"
grep -qx unknown "$target.jtb-backup" || fail "$context"
echo "Recovery checks passed: $cases interruptions"
