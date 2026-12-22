#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
ANCHOR_BEGIN='# >>> dotfiles orca >>>'
ANCHOR_END='# <<< dotfiles orca <<<'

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

make_fixture() {
    mkdir -p "$1/home" "$1/bin"
}

deploy_fixture() {
    HOME="$1/home" ZDOTDIR="$1/home" PATH="$1/bin:$PATH" DOTFILES_WSL_SHELL="${2:-}" \
        "$ROOT_DIR/orca/deploy.sh" --dotfiles-setup-child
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
    target="$tmp/home/.orca/keybindings.json"
    zshrc="$tmp/home/.zshrc"
    mkdir -p "$(dirname -- "$target")"
    printf '{"version":1}\n\n' > "$target"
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
    assert_malformed_zshrc_preserves_both_targets $'# >>> dotfiles herdr >>>\n# <<< dotfiles orca <<<\n'
    assert_malformed_zshrc_preserves_both_targets $'# >>> dotfiles herdr >>>\n# <<< dotfiles herdr <<<\n# >>> dotfiles orca >>>\n# <<< dotfiles orca <<<\n'
    assert_malformed_zshrc_preserves_both_targets $'prefix\n# >>> dotfiles orca >>>\nbody\n'
    assert_malformed_zshrc_preserves_both_targets $'# >>> dotfiles orca >>>\n# >>> dotfiles orca >>>\n# <<< dotfiles orca <<<\n'
    assert_malformed_zshrc_preserves_both_targets $'# <<< dotfiles orca <<<\n# >>> dotfiles orca >>>\n'
}

test_nonregular_zshrc_fails_before_config_changes() {
    local tmp target status=0
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    make_fixture "$tmp"
    target="$tmp/home/.orca/keybindings.json"
    mkdir -p "$(dirname -- "$target")" "$tmp/home/.zshrc"
    printf '{"version":1}\n' > "$target"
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
    target="$tmp/home/.orca/keybindings.json"
    zshrc="$tmp/home/.zshrc"

    deploy_fixture "$tmp" >/dev/null
    cp "$target" "$tmp/first-config"
    cp "$zshrc" "$tmp/first-zshrc"
    deploy_fixture "$tmp" >/dev/null

    cmp -s "$tmp/first-config" "$target" || fail "identical config redeployment changed bytes"
    cmp -s "$tmp/first-zshrc" "$zshrc" || fail "identical zshrc redeployment changed bytes"
    assert_backup_count "$zshrc" 0
}

test_legacy_upgrade_and_merge() (
    platform=linux
    if [[ $(uname -s) == Darwin ]]; then platform=darwin; fi
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    make_fixture "$tmp"
    zshrc="$tmp/home/.zshrc"
    target="$tmp/home/.orca/keybindings.json"
    mkdir "$tmp/home/.orca"
    printf 'before\n# >>> dotfiles herdr >>>\nold body\n# <<< dotfiles herdr <<<\nafter' > "$zshrc"
    cp "$zshrc" "$tmp/original"
    printf '{"version":1,"keybindings":{"chat.find":["Ctrl+F"]},"platforms":{"%s":{"tab.rename":[],"other":1},"win32":{"other":2}}}\n' "$platform" > "$target"
    cp "$target" "$tmp/keys"
    deploy_fixture "$tmp" >/dev/null
    cmp "$tmp/original" "$zshrc".bak.*
    cmp "$tmp/keys" "$target".bak.*
    assert_not_contains "$zshrc" 'herdr'
    assert_contains "$zshrc" "$ANCHOR_BEGIN"
    assert_equals 'before' "$(head -n 1 "$zshrc")"
    assert_equals 'after' "$(tail -n 1 "$zshrc")"
    zsh -n "$zshrc"
    jaq -e --arg platform "$platform" '.platforms[$platform] as $active
        | .keybindings["chat.find"] == ["Ctrl+F"] and .platforms.win32.other == 2
        and $active.other == 1 and $active["tab.rename"] == ["Ctrl+Shift+Comma"]
        and $active["tab.moveRight"] == ["Ctrl+Alt+ArrowRight"]
        and $active["worktree.history.forward"] == ["Mod+Alt+Equal"]
        and $active["tab.previousAllTypes"][0] == "Alt+ArrowLeft"' "$target" >/dev/null
    deploy_fixture "$tmp" >/dev/null
    assert_backup_count "$zshrc" 1
    assert_backup_count "$target" 1
)

test_invalid_keybindings_preserve_both_targets() (
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    make_fixture "$tmp"
    mkdir "$tmp/home/.orca"
    target="$tmp/home/.orca/keybindings.json"
    echo 'original' > "$tmp/home/.zshrc"
    for bad in 'not-json' '[]' '{"platforms":[]}' '{"version":2}' '{} {}' ''; do
        printf '%s' "$bad" > "$target"
        if deploy_fixture "$tmp" >/dev/null 2>&1; then fail "accepted '$bad'"; fi
        assert_equals "$bad" "$(cat "$target")"
        assert_equals 'original' "$(cat "$tmp/home/.zshrc")"
    done
)

test_wsl_targets_windows_desktop() (
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    make_fixture "$tmp"
    export TEST_WINDOWS_HOME="$tmp/Windows 用户"
    target="$TEST_WINDOWS_HOME/.orca/keybindings.json"
    mkdir -p "$TEST_WINDOWS_HOME/.orca" "$tmp/home/.orca"
    printf 'existing WSL settings' > "$tmp/home/.orca/keybindings.json"
    printf '%s\n' '{"platforms":{"win32":{"chat.find":["Ctrl+F"]},"linux":{"tab.rename":[]}}}' > "$target"
    cp "$target" "$tmp/keys"
    cat > "$tmp/bin/cmd.exe" <<'EOF'
#!/usr/bin/env bash
[[ $* == "/d /u /c set USERPROFILE" ]] || exit 1
printf '%s\r\n' 'UserProfile=C:\Users\Windows 用户' | iconv -f UTF-8 -t UTF-16LE
EOF
    cat > "$tmp/bin/wslpath" <<'EOF'
#!/usr/bin/env bash
[[ $1 == -u && $2 == 'C:\Users\Windows 用户' ]] || exit 1
printf '%s\n' "$TEST_WINDOWS_HOME"
EOF
    chmod +x "$tmp/bin/"*
    deploy_fixture "$tmp" zsh >/dev/null
    cmp "$tmp/keys" "$target".bak.*
    jaq -e '.platforms.win32["tab.rename"] == ["Ctrl+Shift+Comma"]
        and .platforms.win32["chat.find"] == ["Ctrl+F"]
        and .platforms.linux == {"tab.rename":[]}' "$target" >/dev/null
    assert_contains "$tmp/home/.zshrc" 'or()'
    assert_equals 'existing WSL settings' "$(cat "$tmp/home/.orca/keybindings.json")"
    deploy_fixture "$tmp" bash >/dev/null
    assert_backup_count "$target" 1
)

test_wsl_without_interop_still_deploys_or() (
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    make_fixture "$tmp"
    printf '#!/bin/sh\nexit 1\n' > "$tmp/bin/cmd.exe"
    chmod +x "$tmp/bin/cmd.exe"
    deploy_fixture "$tmp" zsh >"$tmp/log" 2>&1
    assert_contains "$tmp/log" 'setup.ps1 orca'
    assert_contains "$tmp/home/.zshrc" 'or()'
    [[ ! -e "$tmp/home/.orca/keybindings.json" ]] || fail 'unexpected WSL keybindings'
)

test_or() (
    tmp=$(mktemp -d)
    tmp=$(cd "$tmp" && pwd -P)
    trap 'rm -rf "$tmp"' EXIT
    make_fixture "$tmp"
    deploy_fixture "$tmp" >/dev/null
    zsh -f -c '
        alias hr=herdr
        source "$1"
        [[ ${aliases[hr]} == herdr ]] && (( $+functions[or] && ! $+functions[hr] ))
    ' zsh "$tmp/home/.zshrc" || fail "Orca must define or and leave hr alone"
    mkdir "$tmp/demo.1 space"
    export PATH="$tmp/bin:$PATH" ORCA_TEST_LOG="$tmp/calls" WSL_DISTRO_NAME=test
    cat > "$tmp/bin/orca-ide" <<'EOF'
#!/usr/bin/env bash
set -eu
printf '%s\n' "$*" >> "$ORCA_TEST_LOG"
case "$1 $2" in
    "worktree ps")
        if [[ $SCENARIO == cold ]] && ! grep -q systemctl "$ORCA_TEST_LOG"; then
            echo '{"ok":false,"error":{"code":"runtime_unavailable"}}'
            exit 1
        fi
        case $SCENARIO in
            duplicate) echo '{"ok":true,"result":{"truncated":false,"worktrees":[{"hostId":"local","displayName":"demo.1 space","path":"/other"}]}}' ;;
            truncated) echo '{"ok":true,"result":{"truncated":true,"worktrees":[]}}' ;;
            invalid) echo garbage ;;
            denied) echo '{"ok":false,"error":{"code":"permission_denied"}}'; exit 1 ;;
            *) echo '{"ok":true,"result":{"truncated":false,"worktrees":[]}}' ;;
        esac ;;
    "repo add")
        [[ $SCENARIO != add_failure ]] || exit 1
        [[ $6 == "$PWD" ]] || exit 2
        printf '{"ok":true,"result":{"repo":{"id":"repo1","path":"%s"}}}\n' "$PWD" ;;
    "worktree set") [[ $SCENARIO != rename_failure ]] ;;
    "terminal create")
        [[ $SCENARIO != terminal_failure ]] || exit 1
        echo '{"result":{"terminal":{"surface":"background","handle":"term_example"}}}' ;;
    *) exit 2 ;;
esac
EOF
    ln -s orca-ide "$tmp/bin/orca"
    printf '%s\n' '#!/bin/sh' 'echo "systemctl $*" >> "$ORCA_TEST_LOG"' > "$tmp/bin/systemctl"
    chmod +x "$tmp/bin/"*
    run_or() {
        : > "$ORCA_TEST_LOG"
        SCENARIO=$1 zsh -f -c 'source "$1"; cd "$2"; or' zsh "$tmp/home/.zshrc" "$tmp/demo.1 space"
    }
    run_or ordinary > "$tmp/output"
    assert_contains "$tmp/output" 'term_example'
    assert_contains "$tmp/output" 'demo_1 space'
    assert_equals "worktree ps --limit 10000 --environment local --json
repo add --kind folder --path $tmp/demo.1 space --environment local --json
worktree set --worktree id:repo1::$tmp/demo.1 space --display-name demo_1 space --environment local
terminal create --worktree id:repo1::$tmp/demo.1 space --title demo_1 space --focus --environment local --json" "$(cat "$ORCA_TEST_LOG")"

    mkdir "$tmp/demo.1 space/.git"
    run_or cold >/dev/null
    assert_contains "$ORCA_TEST_LOG" 'systemctl --user start orca-serve.service'
    assert_contains "$ORCA_TEST_LOG" 'repo add --kind git'
    assert_contains "$ORCA_TEST_LOG" 'terminal create'

    for scenario in duplicate truncated invalid denied; do
        if run_or "$scenario" 2>"$tmp/err"; then fail "accepted $scenario"; fi
        assert_equals 'worktree ps --limit 10000 --environment local --json' "$(cat "$ORCA_TEST_LOG")"
    done
    for scenario in add_failure rename_failure terminal_failure; do
        if run_or "$scenario" 2>"$tmp/err"; then fail "ignored $scenario"; fi
        if [[ $scenario != terminal_failure ]]; then assert_not_contains "$ORCA_TEST_LOG" 'terminal create'; fi
    done
)

test_marker_free_zshrc_is_preserved_and_backed_up_once
test_valid_block_is_replaced_in_place_without_backup
test_malformed_blocks_fail_before_managed_files_change
test_nonregular_zshrc_fails_before_config_changes
test_identical_redeployment_is_byte_stable
test_legacy_upgrade_and_merge
test_invalid_keybindings_preserve_both_targets
test_wsl_targets_windows_desktop
test_wsl_without_interop_still_deploys_or
test_or
printf 'orca deploy tests passed\n'
