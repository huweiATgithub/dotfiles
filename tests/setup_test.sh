#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

assert_equals() {
    local expected=$1
    local actual=$2
    if [ "$expected" != "$actual" ]; then
        printf 'Expected:\n%s\nActual:\n%s\n' "$expected" "$actual" >&2
        fail "values differ"
    fi
}

make_setup_fixture() {
    local fixture=$1
    mkdir -p \
        "$fixture/core" "$fixture/uv" "$fixture/zsh" \
        "$fixture/vim" "$fixture/agents" "$fixture/herdr"
    cp "$ROOT_DIR/setup.sh" "$fixture/setup.sh"
    cp "$ROOT_DIR/core/env.sh" "$fixture/core/env.sh"
    chmod +x "$fixture/setup.sh"

    for name in core uv zsh vim agents herdr; do
        cat > "$fixture/$name/deploy.sh" <<EOF
#!/usr/bin/env bash
if [ "\$#" -ne 1 ] || [ "\$1" != "--dotfiles-setup-child" ]; then
    exit 97
fi
shift
printf '%s\n' '$name' >> "\$DEPLOY_LOG"
EOF
        chmod +x "$fixture/$name/deploy.sh"
    done
}

test_setup_prepends_core_target_for_selected_deploy() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    make_setup_fixture "$tmp"
    DEPLOY_LOG="$tmp/deploy.log" "$tmp/setup.sh" vim >/dev/null

    assert_equals $'core\nuv\nvim' "$(cat "$tmp/deploy.log")"
}

test_setup_runs_core_once_when_explicitly_requested() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    make_setup_fixture "$tmp"
    DEPLOY_LOG="$tmp/deploy.log" "$tmp/setup.sh" core uv vim >/dev/null

    assert_equals $'core\nuv\nvim' "$(cat "$tmp/deploy.log")"
}

test_setup_runs_core_first_for_full_deploy() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    make_setup_fixture "$tmp"
    DEPLOY_LOG="$tmp/deploy.log" "$tmp/setup.sh" >/dev/null

    assert_equals $'core\nuv\nzsh\nagents\nherdr\nvim' "$(cat "$tmp/deploy.log")"
}

test_setup_does_not_add_zsh_to_selected_deploy() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    make_setup_fixture "$tmp"
    DEPLOY_LOG="$tmp/deploy.log" "$tmp/setup.sh" herdr >/dev/null

    assert_equals $'core\nuv\nherdr' "$(cat "$tmp/deploy.log")"
}

test_setup_activates_core_environment_for_selected_deployer() {
    local tmp home uv_first_path_entry selected_first_path_entry
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    home="$tmp/home"

    make_setup_fixture "$tmp"
    cat > "$tmp/uv/deploy.sh" <<'EOF'
#!/usr/bin/env bash
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    exit 97
fi
shift
printf '%s\n' uv >> "$DEPLOY_LOG"
printf '%s\n' "$PATH" > "$UV_PATH_LOG"
EOF
    chmod +x "$tmp/uv/deploy.sh"
    cat > "$tmp/agents/deploy.sh" <<'EOF'
#!/usr/bin/env bash
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    exit 97
fi
shift
printf '%s\n' agents >> "$DEPLOY_LOG"
printf '%s\n' "$PATH" > "$PATH_LOG"
EOF
    chmod +x "$tmp/agents/deploy.sh"

    HOME="$home" DEPLOY_LOG="$tmp/deploy.log" UV_PATH_LOG="$tmp/uv-path.log" \
        PATH_LOG="$tmp/path.log" "$tmp/setup.sh" agents >/dev/null

    uv_first_path_entry=$(cut -d: -f1 "$tmp/uv-path.log")
    selected_first_path_entry=$(cut -d: -f1 "$tmp/path.log")
    assert_equals "$home/.local/bin" "$uv_first_path_entry"
    assert_equals "$home/.local/bin" "$selected_first_path_entry"
}

test_setup_stops_when_core_deploy_fails() {
    local tmp home status initial_core_path
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    home="$tmp/home"

    make_setup_fixture "$tmp"
    cat > "$tmp/core/deploy.sh" <<'EOF'
#!/usr/bin/env bash
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    exit 97
fi
shift
printf '%s\n' "$PATH" > "$CORE_PATH_LOG"
printf '%s\n' core >> "$DEPLOY_LOG"
exit 31
EOF
    chmod +x "$tmp/core/deploy.sh"

    set +e
    HOME="$home" DEPLOY_LOG="$tmp/deploy.log" CORE_PATH_LOG="$tmp/core-path.log" \
        "$tmp/setup.sh" vim >/dev/null 2>&1
    status=$?
    set -e

    [ -f "$tmp/core-path.log" ] || fail "failing core did not record its initial PATH"
    initial_core_path=$(cat "$tmp/core-path.log")
    case ":$initial_core_path:" in
        *":$home/.local/bin:"*) fail "core environment was active before the core child failed" ;;
    esac
    assert_equals "31" "$status"
    assert_equals "core" "$(cat "$tmp/deploy.log")"
}

test_setup_rejects_unknown_targets() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    make_setup_fixture "$tmp"
    if DEPLOY_LOG="$tmp/deploy.log" "$tmp/setup.sh" missing >"$tmp/setup.out" 2>&1; then
        fail "unknown target succeeded"
    fi
    grep -Fq "unknown config 'missing'" "$tmp/setup.out" || fail "missing unknown-target error"
    [ ! -s "$tmp/deploy.log" ] || fail "deployment started for an unknown target"
}

test_setup_rejects_removed_tmux_target() {
    local tmp expected
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    expected="Error: unknown config 'tmux'. Available: agents core herdr uv vim zsh"

    make_setup_fixture "$tmp"
    if DEPLOY_LOG="$tmp/deploy.log" "$tmp/setup.sh" tmux >"$tmp/setup.out" 2>&1; then
        fail "removed tmux target succeeded"
    fi

    assert_equals "$expected" "$(cat "$tmp/setup.out")"
    [ ! -s "$tmp/deploy.log" ] || fail "deployment started for removed tmux target"
}

test_setup_runs_repeated_selected_targets_once() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    make_setup_fixture "$tmp"
    DEPLOY_LOG="$tmp/deploy.log" "$tmp/setup.sh" vim agents vim >/dev/null

    assert_equals $'core\nuv\nvim\nagents' "$(cat "$tmp/deploy.log")"
}

test_setup_stops_when_uv_deploy_fails() {
    local tmp status
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    make_setup_fixture "$tmp"
    cat > "$tmp/uv/deploy.sh" <<'EOF'
#!/usr/bin/env bash
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then exit 97; fi
printf '%s\n' uv >> "$DEPLOY_LOG"
exit 32
EOF
    chmod +x "$tmp/uv/deploy.sh"

    set +e
    DEPLOY_LOG="$tmp/deploy.log" "$tmp/setup.sh" vim >/dev/null 2>&1
    status=$?
    set -e

    assert_equals "32" "$status"
    assert_equals $'core\nuv' "$(cat "$tmp/deploy.log")"
}

test_setup_stops_when_selected_deploy_fails() {
    local tmp status
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    make_setup_fixture "$tmp"
    cat > "$tmp/vim/deploy.sh" <<'EOF'
#!/usr/bin/env bash
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then exit 97; fi
printf '%s\n' vim >> "$DEPLOY_LOG"
exit 33
EOF
    chmod +x "$tmp/vim/deploy.sh"

    set +e
    DEPLOY_LOG="$tmp/deploy.log" "$tmp/setup.sh" vim agents >/dev/null 2>&1
    status=$?
    set -e

    assert_equals "33" "$status"
    assert_equals $'core\nuv\nvim' "$(cat "$tmp/deploy.log")"
}

test_setup_stops_when_zsh_deploy_fails_during_full_run() {
    local tmp status
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    make_setup_fixture "$tmp"
    cat > "$tmp/zsh/deploy.sh" <<'EOF'
#!/usr/bin/env bash
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then exit 97; fi
printf '%s\n' zsh >> "$DEPLOY_LOG"
exit 34
EOF
    chmod +x "$tmp/zsh/deploy.sh"

    set +e
    DEPLOY_LOG="$tmp/deploy.log" "$tmp/setup.sh" >/dev/null 2>&1
    status=$?
    set -e

    assert_equals "34" "$status"
    assert_equals $'core\nuv\nzsh' "$(cat "$tmp/deploy.log")"
}

test_setup_prepends_core_target_for_selected_deploy
test_setup_runs_core_once_when_explicitly_requested
test_setup_runs_core_first_for_full_deploy
test_setup_does_not_add_zsh_to_selected_deploy
test_setup_activates_core_environment_for_selected_deployer
test_setup_stops_when_core_deploy_fails
test_setup_rejects_unknown_targets
test_setup_rejects_removed_tmux_target
test_setup_runs_repeated_selected_targets_once
test_setup_stops_when_uv_deploy_fails
test_setup_stops_when_selected_deploy_fails
test_setup_stops_when_zsh_deploy_fails_during_full_run

printf 'setup tests passed\n'
