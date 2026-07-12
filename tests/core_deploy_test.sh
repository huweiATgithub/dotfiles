#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TMP_DIR=$(mktemp -d)
BASH_BIN=$(command -v bash)
trap 'rm -rf "$TMP_DIR"' EXIT

bash() {
    "$BASH_BIN" "$@"
}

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

assert_file() {
    local file=$1
    [ -f "$file" ] || fail "expected file $file"
}

assert_contains() {
    local file=$1
    local pattern=$2
    grep -Fq -- "$pattern" "$file" || fail "expected '$pattern' in $file"
}

assert_invalid_target_unchanged() {
    local case_name=$1
    local content=$2
    local home="$TMP_DIR/$case_name/home"
    local saved="$TMP_DIR/$case_name/bashrc.saved"
    local output="$TMP_DIR/$case_name/deploy.out"

    mkdir -p "$home"
    printf '%s\n' "$content" > "$home/.bashrc"
    cp "$home/.bashrc" "$saved"

    if HOME="$home" XDG_CONFIG_HOME="$home/.config" ZDOTDIR="$home" \
        "$ROOT_DIR/core/deploy.sh" --dotfiles-setup-child > "$output" 2>&1; then
        fail "$case_name markers were accepted"
    fi

    cmp -s "$saved" "$home/.bashrc" || fail "$case_name target changed"
    assert_equals "0" "$(find "$home" -maxdepth 1 -name '.bashrc.bak.*' | wc -l)"
}

test_env_path_policy() {
    local home="$TMP_DIR/env/home"
    mkdir -p "$home"

    assert_equals "$home/.local/bin" "$(HOME="$home" PATH= bash -c '. "$1"; printf %s "$PATH"' bash "$ROOT_DIR/core/env.sh")"
    assert_equals "$home/.local/bin:/usr/bin:/bin" "$(HOME="$home" PATH="$home/.local/bin:/usr/bin:/bin" bash -c '. "$1"; printf %s "$PATH"' bash "$ROOT_DIR/core/env.sh")"
}

test_deploy_is_atomic_and_idempotent() {
    local home="$TMP_DIR/deploy/home"
    local bashrc_after_first="$TMP_DIR/deploy/bashrc.after-first"
    local zshenv_after_first="$TMP_DIR/deploy/zshenv.after-first"

    mkdir -p "$home"
    printf '# existing bash content\n' > "$home/.bashrc"
    printf '# existing zsh content\n' > "$home/.zshenv"

    HOME="$home" XDG_CONFIG_HOME="$home/.config" ZDOTDIR="$home" \
        "$ROOT_DIR/core/deploy.sh" --dotfiles-setup-child

    assert_file "$home/.config/dotfiles/core/env.sh"
    assert_equals "1" "$(grep -cF '# >>> dotfiles core >>>' "$home/.bashrc")"
    assert_equals "1" "$(grep -cF '# >>> dotfiles core >>>' "$home/.zshenv")"
    assert_contains "$home/.bashrc" 'existing bash content'
    assert_contains "$home/.zshenv" 'existing zsh content'
    assert_equals "1" "$(find "$home" -maxdepth 1 -name '.bashrc.bak.*' | wc -l)"
    assert_equals "1" "$(find "$home" -maxdepth 1 -name '.zshenv.bak.*' | wc -l)"

    cp "$home/.bashrc" "$bashrc_after_first"
    cp "$home/.zshenv" "$zshenv_after_first"

    HOME="$home" XDG_CONFIG_HOME="$home/.config" ZDOTDIR="$home" \
        "$ROOT_DIR/core/deploy.sh" --dotfiles-setup-child

    cmp -s "$bashrc_after_first" "$home/.bashrc" || fail ".bashrc changed on second deploy"
    cmp -s "$zshenv_after_first" "$home/.zshenv" || fail ".zshenv changed on second deploy"
    assert_equals "1" "$(find "$home" -maxdepth 1 -name '.bashrc.bak.*' | wc -l)"
    assert_equals "1" "$(find "$home" -maxdepth 1 -name '.zshenv.bak.*' | wc -l)"
}

test_redeploy_preserves_unterminated_rc_files() {
    local home="$TMP_DIR/unterminated/home"
    local bashrc_after_first="$TMP_DIR/unterminated/bashrc.after-first"
    local zshenv_after_first="$TMP_DIR/unterminated/zshenv.after-first"
    local changed=

    mkdir -p "$home"
    printf '%s' '# unterminated bash content' > "$home/.bashrc"
    printf '%s' '# unterminated zsh content' > "$home/.zshenv"

    HOME="$home" XDG_CONFIG_HOME="$home/.config" ZDOTDIR="$home" \
        "$ROOT_DIR/core/deploy.sh" --dotfiles-setup-child
    cp "$home/.bashrc" "$bashrc_after_first"
    cp "$home/.zshenv" "$zshenv_after_first"

    HOME="$home" XDG_CONFIG_HOME="$home/.config" ZDOTDIR="$home" \
        "$ROOT_DIR/core/deploy.sh" --dotfiles-setup-child

    if ! cmp -s "$bashrc_after_first" "$home/.bashrc"; then
        changed=.bashrc
    fi
    if ! cmp -s "$zshenv_after_first" "$home/.zshenv"; then
        changed="${changed:+$changed, }.zshenv"
    fi
    [ -z "$changed" ] || fail "unterminated $changed changed on second deploy"
}

test_deploy_quotes_target_env_for_posix_shell() {
    local home="$TMP_DIR/quoted-target/home"
    local config_home="$home/"$'config $literal "quoted" `:` \\slash and \'quote\''
    local path

    mkdir -p "$home"
    HOME="$home" XDG_CONFIG_HOME="$config_home" ZDOTDIR="$home" \
        "$ROOT_DIR/core/deploy.sh" --dotfiles-setup-child

    sh -n "$home/.bashrc"
    path=$(HOME="$home" PATH=/usr/bin:/bin /bin/sh -c '. "$1"; printf %s "$PATH"' sh "$home/.bashrc")
    assert_equals "$home/.local/bin:/usr/bin:/bin" "$path"
}

test_invalid_markers_are_rejected_without_changes() {
    assert_invalid_target_unchanged malformed $'# existing content\n# >>> dotfiles core >>>\n# missing end marker'
    assert_invalid_target_unchanged duplicate $'# >>> dotfiles core >>>\n# <<< dotfiles core <<<\n# >>> dotfiles core >>>\n# <<< dotfiles core <<<'
    assert_invalid_target_unchanged reversed $'# <<< dotfiles core <<<\n# existing content\n# >>> dotfiles core >>>'
}

test_env_path_policy
test_deploy_is_atomic_and_idempotent
test_redeploy_preserves_unterminated_rc_files
test_deploy_quotes_target_env_for_posix_shell
test_invalid_markers_are_rejected_without_changes

printf 'core deploy tests passed\n'
