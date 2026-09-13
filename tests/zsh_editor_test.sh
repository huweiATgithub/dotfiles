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

write_logging_editor() {
    local target=$1
    mkdir -p "$(dirname "$target")"
    cat > "$target" <<'EOF'
#!/bin/sh
printf '%s %s\n' "${0##*/}" "$*" >> "$DOTFILES_EDITOR_LOG"
EOF
    chmod +x "$target"
}

editor_aliases_after_sourcing_zsh_config() {
    local home=$1
    local path=$2
    local prelude=${3:-}

    HOME="$home" PATH="$path" /usr/bin/zsh -f -c '
        eval "$2"
        source "$1" >/dev/null 2>&1
        print -r -- "vim=${aliases[vim]-}"
        print -r -- "vi=${aliases[vi]-}"
        print -r -- "v=${aliases[v]-}"
    ' zsh "$ZSH_CONFIG" "$prelude"
}

run_editor_alias_commands() {
    local home=$1
    local path=$2
    local log=$3
    local commands=$4
    local prelude=${5:-}

    DOTFILES_EDITOR_LOG="$log" HOME="$home" PATH="$path" /usr/bin/zsh -f -c '
        eval "$2"
        source "$1" >/dev/null 2>&1
        eval "$3"
    ' zsh "$ZSH_CONFIG" "$prelude" "$commands"
}

keybindings_after_sourcing_zsh_config_interactively() {
    local home=$1
    local path=$2

    HOME="$home" PATH="$path" /usr/bin/zsh -f -i -c '
        source "$1" >/dev/null 2>&1
        bindkey -M viins "^A"
        bindkey -M viins "^E"
        bindkey -M emacs "^A"
        bindkey -M emacs "^E"
    ' zsh "$ZSH_CONFIG"
}

keybindings_after_sourcing_zsh_config_noninteractively() {
    local home=$1
    local path=$2

    HOME="$home" PATH="$path" /usr/bin/zsh -f -c '
        bindkey -M viins "^A" self-insert
        bindkey -M viins "^E" self-insert
        bindkey -M emacs "^A" self-insert
        bindkey -M emacs "^E" self-insert
        source "$1" >/dev/null 2>&1
        bindkey -M viins "^A"
        bindkey -M viins "^E"
        bindkey -M emacs "^A"
        bindkey -M emacs "^E"
    ' zsh "$ZSH_CONFIG"
}

keytimeout_after_sourcing_zsh_config_interactively() {
    local home=$1
    local path=$2

    HOME="$home" PATH="$path" /usr/bin/zsh -f -i -c '
        KEYTIMEOUT=77
        source "$1" >/dev/null 2>&1
        print -r -- "$KEYTIMEOUT"
    ' zsh "$ZSH_CONFIG"
}

word_keybindings_after_sourcing_zsh_config_interactively() {
    local home=$1
    local path=$2

    HOME="$home" PATH="$path" /usr/bin/zsh -f -i -c '
        source "$1" >/dev/null 2>&1
        bindkey -M viins $'"'"'\e[1;5D'"'"'
        bindkey -M viins $'"'"'\e[1;5C'"'"'
    ' zsh "$ZSH_CONFIG"
}

backspace_keybindings_after_sourcing_zsh_config_interactively() {
    local home=$1
    local path=$2

    HOME="$home" PATH="$path" /usr/bin/zsh -f -i -c '
        source "$1" >/dev/null 2>&1
        bindkey -M viins "^?"
        bindkey -M viins "^H"
    ' zsh "$ZSH_CONFIG"
}

terminfo_keybindings_after_sourcing_zsh_config_interactively() {
    local home=$1
    local path=$2

    TERM=xterm-256color HOME="$home" PATH="$path" /usr/bin/zsh -f -i -c '
        source "$1" >/dev/null 2>&1
        bindkey -M viins "${terminfo[kdch1]}"
        bindkey -M viins "${terminfo[khome]}"
        bindkey -M viins "${terminfo[kend]}"
        bindkey -M viins "${terminfo[kcbt]}"
    ' zsh "$ZSH_CONFIG"
}

edit_command_line_keybinding_after_sourcing_zsh_config_interactively() {
    local home=$1
    local path=$2

    HOME="$home" PATH="$path" /usr/bin/zsh -f -i -c '
        source "$1" >/dev/null 2>&1
        bindkey -M viins "^G"
        print -r -- "${widgets[edit-command-line]-missing}"
    ' zsh "$ZSH_CONFIG"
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

test_manual_path_discovery_is_deferred() {
    local tmp actual
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    actual=$(env -u MANPATH HOME="$tmp/home" PATH=/usr/bin:/bin /usr/bin/zsh -fi -c '
        source "$1" >/dev/null 2>&1
        /usr/bin/printenv MANPATH
        command man -w zsh >/dev/null || exit 1
    ' zsh "$ZSH_CONFIG")
    assert_equals ':' "$actual"

    actual=$(MANPATH='/custom/manuals:' HOME="$tmp/home" PATH=/usr/bin:/bin /usr/bin/zsh -fi -c '
        source "$1" >/dev/null 2>&1
        /usr/bin/printenv MANPATH
    ' zsh "$ZSH_CONFIG")
    assert_equals '/custom/manuals:' "$actual"

    actual=$(env -u MANPATH HOME="$tmp/home" PATH=/usr/bin:/bin /usr/bin/zsh -f -c '
        source "$1" >/dev/null 2>&1
        print -r -- "${MANPATH:-empty}"
    ' zsh "$ZSH_CONFIG")
    assert_equals empty "$actual"
}

test_editor_aliases_prefer_nvim() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    write_logging_editor "$tmp/bin/nvim"
    write_logging_editor "$tmp/bin/vim"
    write_logging_editor "$tmp/bin/vi"

    local aliases
    aliases=$(editor_aliases_after_sourcing_zsh_config "$tmp/home" "$tmp/bin")
    assert_equals $'vim=\\nvim\nvi=\\nvim\nv=\\nvim' "$aliases"

    run_editor_alias_commands "$tmp/home" "$tmp/bin" "$tmp/editor.log" \
        'vim --from-vim; vi --from-vi; v --from-v'
    assert_equals $'nvim --from-vim\nnvim --from-vi\nnvim --from-v' "$(cat "$tmp/editor.log")"
}

test_editor_aliases_fall_back_to_vim() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    write_logging_editor "$tmp/bin/vim"
    write_logging_editor "$tmp/bin/vi"

    local aliases
    aliases=$(editor_aliases_after_sourcing_zsh_config "$tmp/home" "$tmp/bin")
    assert_equals $'vim=\nvi=\\vim\nv=\\vim' "$aliases"

    run_editor_alias_commands "$tmp/home" "$tmp/bin" "$tmp/editor.log" \
        'vim --from-vim; vi --from-vi; v --from-v'
    assert_equals $'vim --from-vim\nvim --from-vi\nvim --from-v' "$(cat "$tmp/editor.log")"
}

test_editor_aliases_fall_back_to_vi() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    write_logging_editor "$tmp/bin/vi"

    local aliases
    aliases=$(editor_aliases_after_sourcing_zsh_config "$tmp/home" "$tmp/bin")
    assert_equals $'vim=\nvi=\nv=\\vi' "$aliases"

    run_editor_alias_commands "$tmp/home" "$tmp/bin" "$tmp/editor.log" \
        'vi --from-vi; v --from-v'
    assert_equals $'vi --from-vi\nvi --from-v' "$(cat "$tmp/editor.log")"
}

test_editor_aliases_remain_absent_without_supported_editor() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    mkdir -p "$tmp/home" "$tmp/bin"

    local aliases
    aliases=$(editor_aliases_after_sourcing_zsh_config "$tmp/home" "$tmp/bin")
    assert_equals $'vim=\nvi=\nv=' "$aliases"
}

test_editor_alias_selection_ignores_preexisting_aliases() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    write_logging_editor "$tmp/bin/vi"

    local aliases
    aliases=$(editor_aliases_after_sourcing_zsh_config \
        "$tmp/home" "$tmp/bin" 'alias vim=decoy')
    assert_equals $'vim=decoy\nvi=\nv=\\vi' "$aliases"

    run_editor_alias_commands "$tmp/home" "$tmp/bin" "$tmp/editor.log" \
        'v --from-v' 'alias vim=decoy'
    assert_equals 'vi --from-v' "$(cat "$tmp/editor.log")"
}

test_editor_aliases_bypass_preexisting_selected_aliases() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local aliases
    local case_dir
    local commands
    local expected_aliases
    local expected_log
    local selected
    for selected in nvim vim vi; do
        case_dir="$tmp/$selected"
        write_logging_editor "$case_dir/bin/$selected"
        write_logging_editor "$case_dir/bin/decoy"

        case "$selected" in
            nvim)
                expected_aliases=$'vim=\\nvim\nvi=\\nvim\nv=\\nvim'
                commands='vim --from-vim; vi --from-vi; v --from-v'
                expected_log=$'nvim --from-vim\nnvim --from-vi\nnvim --from-v'
                ;;
            vim)
                expected_aliases=$'vim=decoy\nvi=\\vim\nv=\\vim'
                commands='vi --from-vi; v --from-v'
                expected_log=$'vim --from-vi\nvim --from-v'
                ;;
            vi)
                expected_aliases=$'vim=\nvi=decoy\nv=\\vi'
                commands='v --from-v'
                expected_log='vi --from-v'
                ;;
        esac

        aliases=$(editor_aliases_after_sourcing_zsh_config \
            "$case_dir/home" "$case_dir/bin" "alias $selected=decoy")
        assert_equals "$expected_aliases" "$aliases"

        run_editor_alias_commands \
            "$case_dir/home" "$case_dir/bin" "$case_dir/editor.log" \
            "$commands" "alias $selected=decoy"
        assert_equals "$expected_log" "$(cat "$case_dir/editor.log")"
    done
}

test_interactive_line_boundary_keybindings() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local bindings
    bindings=$(keybindings_after_sourcing_zsh_config_interactively \
        "$tmp/home" "/usr/bin:/bin")

    assert_equals $'"^A" beginning-of-line\n"^E" end-of-line\n"^A" beginning-of-line\n"^E" end-of-line' \
        "$bindings"
}

test_noninteractive_sourcing_preserves_line_boundary_keybindings() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local bindings
    bindings=$(keybindings_after_sourcing_zsh_config_noninteractively \
        "$tmp/home" "/usr/bin:/bin")

    assert_equals $'"^A" self-insert\n"^E" self-insert\n"^A" self-insert\n"^E" self-insert' \
        "$bindings"
}

test_interactive_keytimeout_is_shortened() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local keytimeout
    keytimeout=$(keytimeout_after_sourcing_zsh_config_interactively \
        "$tmp/home" "/usr/bin:/bin")

    assert_equals "10" "$keytimeout"
}

test_interactive_ctrl_arrow_keys_move_by_word() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local bindings
    bindings=$(word_keybindings_after_sourcing_zsh_config_interactively \
        "$tmp/home" "/usr/bin:/bin")

    assert_equals $'"^[[1;5D" backward-word\n"^[[1;5C" forward-word' \
        "$bindings"
}

test_interactive_backspace_deletes_across_vi_insert_boundary() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local bindings
    bindings=$(backspace_keybindings_after_sourcing_zsh_config_interactively \
        "$tmp/home" "/usr/bin:/bin")

    assert_equals $'"^?" backward-delete-char\n"^H" backward-delete-char' \
        "$bindings"
}

test_interactive_terminfo_editor_keys_match_omz() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local bindings
    bindings=$(terminfo_keybindings_after_sourcing_zsh_config_interactively \
        "$tmp/home" "/usr/bin:/bin")

    assert_equals $'"^[[3~" delete-char\n"^[OH" beginning-of-line\n"^[OF" end-of-line\n"^[[Z" reverse-menu-complete' \
        "$bindings"
}

test_interactive_ctrl_g_edits_command_line() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local binding
    binding=$(edit_command_line_keybinding_after_sourcing_zsh_config_interactively \
        "$tmp/home" "/usr/bin:/bin")

    assert_equals $'"^G" edit-command-line\nuser:edit-command-line' \
        "$binding"
}

test_editor_defaults_to_nvim_when_available
test_editor_falls_back_to_vim_when_nvim_is_missing
test_editor_forces_nvim_over_inherited_editor_when_available
test_editor_preserves_inherited_editor_when_nvim_is_missing
test_zsh_config_does_not_insert_local_bin
test_manual_path_discovery_is_deferred
test_editor_aliases_prefer_nvim
test_editor_aliases_fall_back_to_vim
test_editor_aliases_fall_back_to_vi
test_editor_aliases_remain_absent_without_supported_editor
test_editor_alias_selection_ignores_preexisting_aliases
test_editor_aliases_bypass_preexisting_selected_aliases
test_interactive_line_boundary_keybindings
test_noninteractive_sourcing_preserves_line_boundary_keybindings
test_interactive_keytimeout_is_shortened
test_interactive_ctrl_arrow_keys_move_by_word
test_interactive_backspace_deletes_across_vi_insert_boundary
test_interactive_terminfo_editor_keys_match_omz
test_interactive_ctrl_g_edits_command_line

printf 'zsh editor tests passed\n'
