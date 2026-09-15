#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
REAL_JAQ=$(command -v jaq)
ANCHOR_BEGIN='# >>> dotfiles herdr >>>'
ANCHOR_END='# <<< dotfiles herdr <<<'
RUNNING_SERVER_STATUS='{"running":true,"compatible":true,"endpoint_compatible":true}'
STOPPED_SERVER_STATUS='{"running":false}'

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

assert_equals() {
    local expected=$1 actual=$2
    if [ "$expected" != "$actual" ]; then
        printf 'Expected:\n%s\nActual:\n%s\n' "$expected" "$actual" >&2
        fail "values differ"
    fi
}

assert_contains() {
    local file=$1 pattern=$2
    grep -Fq -- "$pattern" "$file" || fail "expected '$pattern' in $file"
}

assert_not_contains() {
    local file=$1 pattern=$2
    ! grep -Fq -- "$pattern" "$file" || fail "did not expect '$pattern' in $file"
}

assert_backup_count() {
    local zshrc=$1 expected=$2 actual
    actual=$(find "$(dirname -- "$zshrc")" -maxdepth 1 -type f \
        -name "$(basename -- "$zshrc").bak.*" | wc -l)
    assert_equals "$expected" "$actual"
}

make_fake_commands() {
    local fixture=$1 bin_dir="$1/bin"

    mkdir -p "$bin_dir"
    cat > "$bin_dir/herdr" <<'EOF'
#!/usr/bin/env bash
printf 'call' >> "$HERDR_CALL_LOG"
printf '\t%s' "$@" >> "$HERDR_CALL_LOG"
printf '\n' >> "$HERDR_CALL_LOG"
case "${1-}:${2-}" in
    config:check)
        [ "${HERDR_CONFIG_PATH:-}" = "$HERDR_EXPECTED_CONFIG" ] || exit 92
        exit "${HERDR_CONFIG_CHECK_STATUS:-0}"
        ;;
    status:server)
        printf '%s\n' "$HERDR_SERVER_STATUS_OUTPUT"
        exit "${HERDR_SERVER_STATUS_CODE:-0}"
        ;;
    workspace:list)
        printf '%s\n' "$HERDR_WORKSPACE_JSON"
        exit "${HERDR_WORKSPACE_LIST_STATUS:-0}"
        ;;
    workspace:create) exit "${HERDR_WORKSPACE_CREATE_STATUS:-0}" ;;
    :) exit "${HERDR_ATTACH_STATUS:-0}" ;;
    *) exit 91 ;;
esac
EOF
    cat > "$bin_dir/jaq" <<'EOF'
#!/usr/bin/env bash
if [ "${1-}" = -ser ]; then
    exec "$HERDR_REAL_JAQ" "$@"
fi
cat > "$JAQ_INPUT_LOG"
printf '%s\n' "$@" > "$JAQ_ARGUMENT_LOG"
found=0
while [ "$#" -gt 0 ]; do
    if [ "$1" = --arg ] && [ "${2-}" = label ] && [ "$#" -ge 3 ]; then
        printf '%s\n' "$3" > "$JAQ_LABEL_LOG"
        found=1
        shift 3
        continue
    fi
    shift
done
[ "$found" -eq 1 ] || exit 93
printf '%s\n' "${JAQ_RESULT:-false}"
exit "${JAQ_STATUS:-0}"
EOF
    chmod +x "$bin_dir/herdr" "$bin_dir/jaq"
}

make_fixture() {
    local fixture=$1
    mkdir -p "$fixture/home" "$fixture/config"
    make_fake_commands "$fixture"
    : > "$fixture/herdr.calls"
}

deploy_fixture() {
    local fixture=$1
    shift
    env "$@" \
        HOME="$fixture/home" ZDOTDIR="$fixture/home" \
        XDG_CONFIG_HOME="$fixture/config" \
        PATH="$fixture/bin:/usr/bin:/bin" \
        HERDR_CALL_LOG="$fixture/herdr.calls" \
        HERDR_EXPECTED_CONFIG="$ROOT_DIR/herdr/config.toml" \
        "$ROOT_DIR/herdr/deploy.sh" --dotfiles-setup-child
}

reset_runtime_logs() {
    local fixture=$1
    : > "$fixture/herdr.calls"
    rm -f -- "$fixture/jaq.input" "$fixture/jaq.arguments" "$fixture/jaq.label"
}

run_hr() {
    local fixture=$1 cwd=$2
    shift 2
    (
        cd "$cwd"
        env HERDR_ENV= "$@" \
            HOME="$fixture/home" ZDOTDIR="$fixture/home" \
            PATH="$fixture/bin:/usr/bin:/bin" \
            HERDR_CALL_LOG="$fixture/herdr.calls" \
            HERDR_REAL_JAQ="$REAL_JAQ" \
            JAQ_INPUT_LOG="$fixture/jaq.input" \
            JAQ_ARGUMENT_LOG="$fixture/jaq.arguments" \
            JAQ_LABEL_LOG="$fixture/jaq.label" \
            zsh -dfc 'source "$ZDOTDIR/.zshrc"; hr'
    )
}

make_runtime_fixture() {
    local fixture=$1
    make_fixture "$fixture"
    deploy_fixture "$fixture" >/dev/null
    mkdir -p "$fixture/foo.bar"
    reset_runtime_logs "$fixture"
}

test_herdr_deploy_requires_an_installed_herdr() {
    local tmp status=0
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    mkdir -p "$tmp/home" "$tmp/bin"
    HOME="$tmp/home" ZDOTDIR="$tmp/home" XDG_CONFIG_HOME="$tmp/config" \
        PATH="$tmp/bin:/usr/bin:/bin" \
        "$ROOT_DIR/herdr/deploy.sh" --dotfiles-setup-child > "$tmp/output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "Herdr deployment succeeded without an installed herdr"
    assert_contains "$tmp/output" "Error: herdr is not installed or not executable"
    [ ! -e "$tmp/config/herdr/config.toml" ] || fail "deployment wrote config without herdr"
    [ ! -e "$tmp/home/.zshrc" ] || fail "deployment wrote zshrc without herdr"
}

test_herdr_deploy_writes_exact_active_config_and_new_zsh_block() {
    local tmp target zshrc
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    target="$tmp/config/herdr/config.toml"
    zshrc="$tmp/home/.zshrc"
    make_fixture "$tmp"
    cat > "$tmp/expected-config" <<'EOF'
onboarding = false

[keys]
split_vertical = "prefix+|"
rename_tab = "prefix+comma"
detach = "prefix+d"
previous_tab = ["prefix+p", "alt+left"]
next_tab = ["prefix+n", "alt+right"]
move_tab_previous = "ctrl+alt+left"
move_tab_next = "ctrl+alt+right"

[ui]
copy_on_select = false

[advanced]
scrollback_limit_bytes = 20000000

[experimental]
pane_history = true
EOF

    deploy_fixture "$tmp" > "$tmp/output"

    cmp -s "$tmp/expected-config" "$ROOT_DIR/herdr/config.toml" || fail "tracked config is not the expected active config"
    cmp -s "$tmp/expected-config" "$target" || fail "deployed config differs from expected config"
    [ -f "$zshrc" ] || fail "deployment did not create zshrc"
    [ "$(grep -Fxc "$ANCHOR_BEGIN" "$zshrc")" -eq 1 ] || fail "missing or duplicate begin marker"
    [ "$(grep -Fxc "$ANCHOR_END" "$zshrc")" -eq 1 ] || fail "missing or duplicate end marker"
    assert_backup_count "$zshrc" 0
    zsh -n "$zshrc"
}

test_marker_free_zshrc_is_preserved_and_backed_up_once() {
    local tmp zshrc backup original_bytes
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    make_fixture "$tmp"
    zshrc="$tmp/home/.zshrc"
    cat > "$tmp/original" <<'EOF'
alias tm='tmux'
alias tmc='tmux attach'
alias tmo='tmux new'
EOF
    cp "$tmp/original" "$zshrc"
    original_bytes=$(wc -c < "$tmp/original")

    deploy_fixture "$tmp" >/dev/null

    assert_backup_count "$zshrc" 1
    backup=$(find "$tmp/home" -maxdepth 1 -type f -name '.zshrc.bak.*')
    cmp -s "$tmp/original" "$backup" || fail "marker-free backup differs from original"
    head -c "$original_bytes" "$zshrc" > "$tmp/prefix"
    cmp -s "$tmp/original" "$tmp/prefix" || fail "marker-free bytes were not preserved before the block"
    [ "$(grep -Fxc "$ANCHOR_BEGIN" "$zshrc")" -eq 1 ] || fail "managed block was not appended once"
}

test_valid_block_is_replaced_in_place_without_backup() {
    local tmp zshrc prefix suffix prefix_bytes suffix_bytes
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    make_fixture "$tmp"
    zshrc="$tmp/home/.zshrc"
    prefix='before managed block'
    suffix='unterminated suffix'
    printf '%s\n%s\n%s\n' "$prefix" "$ANCHOR_BEGIN" 'old body' > "$zshrc"
    printf '%s\n%s' "$ANCHOR_END" "$suffix" >> "$zshrc"
    printf '%s\n' "$prefix" > "$tmp/prefix"
    printf '%s' "$suffix" > "$tmp/suffix"
    prefix_bytes=$(wc -c < "$tmp/prefix")
    suffix_bytes=$(wc -c < "$tmp/suffix")

    deploy_fixture "$tmp" >/dev/null

    assert_backup_count "$zshrc" 0
    assert_not_contains "$zshrc" 'old body'
    head -c "$prefix_bytes" "$zshrc" > "$tmp/actual-prefix"
    tail -c "$suffix_bytes" "$zshrc" > "$tmp/actual-suffix"
    cmp -s "$tmp/prefix" "$tmp/actual-prefix" || fail "bytes before managed block changed"
    cmp -s "$tmp/suffix" "$tmp/actual-suffix" || fail "unterminated bytes after managed block changed"
    [ "$(tail -c 1 "$zshrc" | wc -l)" -eq 0 ] || fail "unterminated suffix gained a newline"
}

assert_malformed_zshrc_preserves_both_targets() (
    local content=$1 tmp target zshrc status=0
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    make_fixture "$tmp"
    target="$tmp/config/herdr/config.toml"
    zshrc="$tmp/home/.zshrc"
    mkdir -p "$(dirname -- "$target")"
    printf 'existing config\n\n' > "$target"
    printf '%s' "$content" > "$zshrc"
    cp "$target" "$tmp/saved-config"
    cp "$zshrc" "$tmp/saved-zshrc"

    deploy_fixture "$tmp" > "$tmp/output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "malformed zshrc was accepted"
    cmp -s "$tmp/saved-config" "$target" || fail "malformed zshrc changed config"
    cmp -s "$tmp/saved-zshrc" "$zshrc" || fail "malformed zshrc changed zshrc"
    assert_backup_count "$zshrc" 0
)

test_malformed_blocks_fail_before_managed_files_change() {
    assert_malformed_zshrc_preserves_both_targets $'prefix\n# >>> dotfiles herdr >>>\nbody\n'
    assert_malformed_zshrc_preserves_both_targets $'# >>> dotfiles herdr >>>\n# >>> dotfiles herdr >>>\n# <<< dotfiles herdr <<<\n'
    assert_malformed_zshrc_preserves_both_targets $'# <<< dotfiles herdr <<<\n# >>> dotfiles herdr >>>\n'
}

test_nonregular_zshrc_fails_before_config_changes() {
    local tmp target status=0
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    make_fixture "$tmp"
    target="$tmp/config/herdr/config.toml"
    mkdir -p "$(dirname -- "$target")" "$tmp/home/.zshrc"
    printf 'existing config\n' > "$target"
    cp "$target" "$tmp/saved-config"

    deploy_fixture "$tmp" > "$tmp/output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "nonregular zshrc was accepted"
    cmp -s "$tmp/saved-config" "$target" || fail "nonregular zshrc changed config"
    assert_backup_count "$tmp/home/.zshrc" 0
}

test_identical_redeployment_is_byte_stable() {
    local tmp target zshrc
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    make_fixture "$tmp"
    target="$tmp/config/herdr/config.toml"
    zshrc="$tmp/home/.zshrc"

    deploy_fixture "$tmp" >/dev/null
    cp "$target" "$tmp/first-config"
    cp "$zshrc" "$tmp/first-zshrc"
    deploy_fixture "$tmp" >/dev/null

    cmp -s "$tmp/first-config" "$target" || fail "identical config redeployment changed bytes"
    cmp -s "$tmp/first-zshrc" "$zshrc" || fail "identical zshrc redeployment changed bytes"
    assert_backup_count "$zshrc" 0
}

test_config_validation_failure_preserves_both_targets() {
    local tmp target zshrc status=0
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    make_fixture "$tmp"
    target="$tmp/config/herdr/config.toml"
    zshrc="$tmp/home/.zshrc"
    mkdir -p "$(dirname -- "$target")"
    printf 'existing config\n\n' > "$target"
    printf 'existing zshrc\n' > "$zshrc"
    cp "$target" "$tmp/saved-config"
    cp "$zshrc" "$tmp/saved-zshrc"

    deploy_fixture "$tmp" HERDR_CONFIG_CHECK_STATUS=41 > "$tmp/output" 2>&1 || status=$?

    assert_equals 41 "$status"
    cmp -s "$tmp/saved-config" "$target" || fail "invalid config changed config target"
    cmp -s "$tmp/saved-zshrc" "$zshrc" || fail "invalid config changed zshrc target"
    assert_backup_count "$zshrc" 0
}

test_hr_inside_herdr_creates_without_status_or_attach() {
    local tmp cwd
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    make_runtime_fixture "$tmp"
    cwd="$tmp/foo.bar"

    run_hr "$tmp" "$cwd" HERDR_ENV=1 \
        'HERDR_WORKSPACE_JSON={"result":{"workspaces":[]}}' JAQ_RESULT=false

    assert_equals $'call\tworkspace\tlist\ncall\tworkspace\tcreate\t--cwd\t'"$cwd"$'\t--label\tfoo_bar\t--focus' \
        "$(cat "$tmp/herdr.calls")"
    assert_equals foo_bar "$(cat "$tmp/jaq.label")"
}

test_hr_rejects_normalized_duplicate_without_create_or_attach() {
    local tmp cwd status=0
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    make_runtime_fixture "$tmp"
    cwd="$tmp/foo.bar"

    run_hr "$tmp" "$cwd" HERDR_ENV=1 \
        'HERDR_WORKSPACE_JSON={"result":{"workspaces":[{"label":"foo.bar"}]}}' \
        JAQ_RESULT=true > "$tmp/output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "duplicate label succeeded"
    assert_equals $'call\tworkspace\tlist' "$(cat "$tmp/herdr.calls")"
    assert_contains "$tmp/output" "Warning: Herdr workspace label 'foo_bar' already exists"
    assert_equals '{"result":{"workspaces":[{"label":"foo.bar"}]}}' "$(cat "$tmp/jaq.input")"
    cat > "$tmp/expected-jaq-arguments" <<'EOF'
-r
--arg
label
foo_bar
any(.result.workspaces[]; (.label | gsub("\\."; "_")) == $label)
EOF
    cmp -s "$tmp/expected-jaq-arguments" "$tmp/jaq.arguments" || fail "jaq duplicate filter arguments differ"
}

test_hr_outside_running_creates_then_attaches() {
    local tmp cwd
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    make_runtime_fixture "$tmp"
    cwd="$tmp/foo.bar"

    run_hr "$tmp" "$cwd" "HERDR_SERVER_STATUS_OUTPUT=$RUNNING_SERVER_STATUS" \
        'HERDR_WORKSPACE_JSON={"result":{"workspaces":[]}}' JAQ_RESULT=false

    assert_equals $'call\tstatus\tserver\t--json\ncall\tworkspace\tlist\ncall\tworkspace\tcreate\t--cwd\t'"$cwd"$'\t--label\tfoo_bar\t--focus\ncall\t' \
        "$(cat "$tmp/herdr.calls")"
}

test_hr_outside_stopped_delegates_to_bare_herdr() {
    local tmp cwd
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    make_runtime_fixture "$tmp"
    cwd="$tmp/foo.bar"

    run_hr "$tmp" "$cwd" "HERDR_SERVER_STATUS_OUTPUT=$STOPPED_SERVER_STATUS"

    assert_equals $'call\tstatus\tserver\t--json\ncall\t' "$(cat "$tmp/herdr.calls")"
    [ ! -e "$tmp/jaq.input" ] || fail "stopped-server path checked workspace labels"
}

test_hr_propagates_status_failure_without_later_calls() {
    local tmp cwd status=0
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    make_runtime_fixture "$tmp"
    cwd="$tmp/foo.bar"

    run_hr "$tmp" "$cwd" HERDR_SERVER_STATUS_CODE=47 \
        "HERDR_SERVER_STATUS_OUTPUT=$RUNNING_SERVER_STATUS" > "$tmp/output" 2>&1 || status=$?

    assert_equals 47 "$status"
    assert_equals $'call\tstatus\tserver\t--json' "$(cat "$tmp/herdr.calls")"
}

test_hr_rejects_unrecognized_server_statuses() {
    local tmp cwd status output
    local outputs=(
        '{"running":true,"compatible":false,"endpoint_compatible":true}'
        '{"running":true,"compatible":true,"endpoint_compatible":false}'
        '{"running":true}'
        '{"running":"true","compatible":true,"endpoint_compatible":true}'
        '{"compatible":true,"endpoint_compatible":true}'
        "$RUNNING_SERVER_STATUS"$'\n'"$STOPPED_SERVER_STATUS"
        ''
        'not json'
    )
    for output in "${outputs[@]}"; do
        tmp=$(mktemp -d)
        make_runtime_fixture "$tmp"
        cwd="$tmp/foo.bar"
        status=0
        run_hr "$tmp" "$cwd" "HERDR_SERVER_STATUS_OUTPUT=$output" > "$tmp/output" 2>&1 || status=$?
        [ "$status" -ne 0 ] || fail "unrecognized server status succeeded: $output"
        assert_equals $'call\tstatus\tserver\t--json' "$(cat "$tmp/herdr.calls")"
        rm -rf "$tmp"
    done
}

test_hr_stops_when_workspace_list_fails() {
    local tmp cwd status=0
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    make_runtime_fixture "$tmp"
    cwd="$tmp/foo.bar"

    run_hr "$tmp" "$cwd" "HERDR_SERVER_STATUS_OUTPUT=$RUNNING_SERVER_STATUS" HERDR_WORKSPACE_LIST_STATUS=52 \
        'HERDR_WORKSPACE_JSON={"result":{"workspaces":[]}}' > "$tmp/output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "workspace-list failure succeeded"
    assert_equals $'call\tstatus\tserver\t--json\ncall\tworkspace\tlist' "$(cat "$tmp/herdr.calls")"
    [ ! -e "$tmp/jaq.input" ] || fail "workspace-list failure checked workspace labels"
}

test_hr_stops_on_parser_failure_or_nonboolean_result() {
    local tmp cwd status=0
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    make_runtime_fixture "$tmp"
    cwd="$tmp/foo.bar"

    run_hr "$tmp" "$cwd" "HERDR_SERVER_STATUS_OUTPUT=$RUNNING_SERVER_STATUS" \
        'HERDR_WORKSPACE_JSON={"result":{"workspaces":[]}}' \
        JAQ_STATUS=55 > "$tmp/output" 2>&1 || status=$?
    [ "$status" -ne 0 ] || fail "jaq failure succeeded"
    assert_equals $'call\tstatus\tserver\t--json\ncall\tworkspace\tlist' "$(cat "$tmp/herdr.calls")"

    reset_runtime_logs "$tmp"
    status=0
    run_hr "$tmp" "$cwd" "HERDR_SERVER_STATUS_OUTPUT=$RUNNING_SERVER_STATUS" \
        'HERDR_WORKSPACE_JSON={"result":{"workspaces":[]}}' \
        JAQ_RESULT=null > "$tmp/output" 2>&1 || status=$?
    [ "$status" -ne 0 ] || fail "nonboolean jaq output succeeded"
    assert_equals $'call\tstatus\tserver\t--json\ncall\tworkspace\tlist' "$(cat "$tmp/herdr.calls")"
}

test_hr_stops_when_workspace_create_fails() {
    local tmp cwd status=0
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    make_runtime_fixture "$tmp"
    cwd="$tmp/foo.bar"

    run_hr "$tmp" "$cwd" "HERDR_SERVER_STATUS_OUTPUT=$RUNNING_SERVER_STATUS" \
        'HERDR_WORKSPACE_JSON={"result":{"workspaces":[]}}' \
        JAQ_RESULT=false HERDR_WORKSPACE_CREATE_STATUS=61 > "$tmp/output" 2>&1 || status=$?

    assert_equals 61 "$status"
    assert_equals $'call\tstatus\tserver\t--json\ncall\tworkspace\tlist\ncall\tworkspace\tcreate\t--cwd\t'"$cwd"$'\t--label\tfoo_bar\t--focus' \
        "$(cat "$tmp/herdr.calls")"
}

test_hr_uses_invocation_time_working_directory() {
    local tmp cwd
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    make_runtime_fixture "$tmp"
    cwd="$tmp/foo.bar"

    env HERDR_ENV=1 HOME="$tmp/home" ZDOTDIR="$tmp/home" \
        PATH="$tmp/bin:/usr/bin:/bin" TEST_CWD="$cwd" \
        HERDR_CALL_LOG="$tmp/herdr.calls" \
        HERDR_WORKSPACE_JSON='{"result":{"workspaces":[]}}' \
        JAQ_RESULT=false JAQ_INPUT_LOG="$tmp/jaq.input" \
        JAQ_ARGUMENT_LOG="$tmp/jaq.arguments" JAQ_LABEL_LOG="$tmp/jaq.label" \
        zsh -dfc 'source "$ZDOTDIR/.zshrc"; cd "$TEST_CWD"; hr'

    assert_equals $'call\tworkspace\tlist\ncall\tworkspace\tcreate\t--cwd\t'"$cwd"$'\t--label\tfoo_bar\t--focus' \
        "$(cat "$tmp/herdr.calls")"
}

test_tmux_deployment_files_are_absent() {
    [ ! -e "$ROOT_DIR/tmux/deploy.sh" ] || fail "tmux deployer still exists"
    [ ! -e "$ROOT_DIR/tmux/.tmux.conf" ] || fail "tracked tmux config still exists"
}

test_herdr_deploy_requires_an_installed_herdr
test_herdr_deploy_writes_exact_active_config_and_new_zsh_block
test_marker_free_zshrc_is_preserved_and_backed_up_once
test_valid_block_is_replaced_in_place_without_backup
test_malformed_blocks_fail_before_managed_files_change
test_nonregular_zshrc_fails_before_config_changes
test_identical_redeployment_is_byte_stable
test_config_validation_failure_preserves_both_targets
test_hr_inside_herdr_creates_without_status_or_attach
test_hr_rejects_normalized_duplicate_without_create_or_attach
test_hr_outside_running_creates_then_attaches
test_hr_outside_stopped_delegates_to_bare_herdr
test_hr_propagates_status_failure_without_later_calls
test_hr_rejects_unrecognized_server_statuses
test_hr_stops_when_workspace_list_fails
test_hr_stops_on_parser_failure_or_nonboolean_result
test_hr_stops_when_workspace_create_fails
test_hr_uses_invocation_time_working_directory
test_tmux_deployment_files_are_absent

printf 'Herdr deploy tests passed\n'
