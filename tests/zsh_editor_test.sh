#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
ZSH_CONFIG="$ROOT_DIR/zsh/dotfiles.zsh"

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

assert_equals() {
    local expected=$1
    local actual=$2
    if [ "$expected" != "$actual" ]; then
        printf 'Expected: %s\nActual: %s\n' "$expected" "$actual" >&2
        fail "values differ"
    fi
}

editor_after_sourcing_zsh_config() {
    local home=$1
    local path=$2
    shift 2

    env -u EDITOR HOME="$home" PATH="$path" zsh -f -c '
        source "$1" >/dev/null
        print -r -- "$EDITOR"
    ' zsh "$ZSH_CONFIG" "$@"
}

editor_after_sourcing_zsh_config_with_editor() {
    local editor=$1
    local home=$2
    local path=$3

    EDITOR="$editor" HOME="$home" PATH="$path" zsh -f -c '
        source "$1" >/dev/null
        print -r -- "$EDITOR"
    ' zsh "$ZSH_CONFIG"
}

path_after_sourcing_zsh_config() {
    local home=$1
    local path=$2

    HOME="$home" PATH="$path" zsh -f -c '
        source "$1" >/dev/null
        print -r -- "$PATH"
    ' zsh "$ZSH_CONFIG"
}

write_executable() {
    local target=$1
    mkdir -p "$(dirname "$target")"
    cat > "$target" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    chmod +x "$target"
}

test_editor_defaults_to_nvim_when_available() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    write_executable "$tmp/home/.local/bin/nvim"
    write_executable "$tmp/bin/vim"

    local editor
    editor=$(editor_after_sourcing_zsh_config "$tmp/home" "$tmp/home/.local/bin:$tmp/bin:/usr/bin:/bin")

    assert_equals "nvim" "$editor"
}

test_editor_falls_back_to_vim_when_nvim_is_missing() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    write_executable "$tmp/bin/vim"

    local editor
    editor=$(editor_after_sourcing_zsh_config "$tmp/home" "$tmp/bin:/usr/bin:/bin")

    assert_equals "vim" "$editor"
}

test_editor_forces_nvim_over_inherited_editor_when_available() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    write_executable "$tmp/home/.local/bin/nvim"

    local editor
    local inherited
    for inherited in vim emacs code; do
        editor=$(editor_after_sourcing_zsh_config_with_editor "$inherited" "$tmp/home" "$tmp/home/.local/bin:$tmp/bin:/usr/bin:/bin")
        assert_equals "nvim" "$editor"
    done
}

test_editor_preserves_inherited_editor_when_nvim_is_missing() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    write_executable "$tmp/bin/vim"

    local editor
    editor=$(editor_after_sourcing_zsh_config_with_editor "emacs" "$tmp/home" "$tmp/bin:/usr/bin:/bin")

    assert_equals "emacs" "$editor"
}

test_zsh_config_does_not_insert_local_bin() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local initial_path="$tmp/bin:/usr/bin:/bin"
    local sourced_path
    sourced_path=$(path_after_sourcing_zsh_config "$tmp/home" "$initial_path")

    assert_equals "$initial_path" "$sourced_path"
}

test_editor_defaults_to_nvim_when_available
test_editor_falls_back_to_vim_when_nvim_is_missing
test_editor_forces_nvim_over_inherited_editor_when_available
test_editor_preserves_inherited_editor_when_nvim_is_missing
test_zsh_config_does_not_insert_local_bin

printf 'zsh editor tests passed\n'
