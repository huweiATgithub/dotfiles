#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
VIM_CONFIG="$ROOT_DIR/vim/.vimrc"

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

test_vim_config_avoids_machine_specific_user_paths() {
    if grep -En '([[:alpha:]]:[/\\]Users[/\\][^/\\]+|/home/[^/]+)' "$VIM_CONFIG"; then
        fail "Vim configuration contains a machine-specific user path"
    fi
}

make_vim_home() {
    local home=$1
    mkdir -p "$home/.vim/autoload"
    cp "$ROOT_DIR/vim/.vim/.vimrc_common" "$home/.vim/.vimrc_common"
    cp "$ROOT_DIR/vim/.vim/mswin.vim" "$home/.vim/mswin.vim"
    cp "$ROOT_DIR/vim/.vim/clipboard.vim" "$home/.vim/clipboard.vim"

    cat > "$home/.vim/autoload/plug.vim" <<'VIM'
function! plug#begin(...) abort
    command! -nargs=* -bar Plug
endfunction

function! plug#end(...) abort
endfunction
VIM
}

write_keymap_probe() {
    local probe=$1
    cat > "$probe" <<'VIM'
try
    execute 'source ' . fnameescape($HOME . '/.vim/autoload/plug.vim')
    if has('nvim')
        let g:clipboard = 'osc52'
    endif
    execute 'source ' . fnameescape($DOTFILES_VIM_CONFIG)
catch
    call writefile(['configuration error: ' . v:exception, 'at ' . v:throwpoint], $DOTFILES_VIM_RESULT)
    cquit
endtry

function! s:assert_nonrecursive_insert_mapping(lhs) abort
    let mapping = maparg(a:lhs, 'i', 0, 1)
    call assert_equal(1, get(mapping, 'noremap', 0), 'missing non-recursive Insert mapping for ' . keytrans(a:lhs))
endfunction

call s:assert_nonrecursive_insert_mapping("\<C-a>")
call s:assert_nonrecursive_insert_mapping("\<C-e>")
call s:assert_nonrecursive_insert_mapping("\<C-j>")

for arrow in ['<Up>', '<Down>', '<Left>', '<Right>']
    for mode in ['n', 'v', 'x', 's', 'o', 'i', 'c']
        call assert_equal('', maparg(arrow, mode), arrow . ' remains disabled in ' . mode . ' mode')
    endfor
endfor

for [lhs, mode] in [
            \ ["\<C-X>", 'x'],
            \ ["\<C-C>", 'x'],
            \ ["\<C-V>", 'n'],
            \ ["\<C-V>", 'x'],
            \ ["\<C-V>", 'i'],
            \ ["\<C-V>", 'c'],
            \ ]
    call assert_equal('', maparg(lhs, mode), keytrans(lhs) . ' remains a repo clipboard mapping in ' . mode . ' mode')
endfor

let ctrl_q_mapping = maparg("\<C-Q>", 'n', 0, 1)
call assert_equal('<C-V>', get(ctrl_q_mapping, 'rhs', ''), 'Normal Ctrl+Q no longer exposes blockwise Visual mode')
call assert_equal(1, exists('#dotfiles_osc52_yank#TextYankPost'), 'terminal clipboard module was not loaded')

call assert_equal('<Left>', maparg("\<C-h>", 'i'), 'Insert Ctrl+H changed')
call assert_equal('<Up>', maparg("\<C-k>", 'i'), 'Insert Ctrl+K changed')
call assert_equal('<Right>', maparg("\<C-l>", 'i'), 'Insert Ctrl+L changed')

call assert_equal('', maparg("\<C-a>", 'c'), 'command-line Ctrl+A acquired a mapping')
call assert_equal('', maparg("\<C-e>", 'c'), 'command-line Ctrl+E acquired a mapping')
call assert_equal('<Left>', maparg("\<C-h>", 'c'), 'command-line Ctrl+H changed')
call assert_equal('<Down>', maparg("\<C-j>", 'c'), 'command-line Ctrl+J changed')
call assert_equal('<Up>', maparg("\<C-k>", 'c'), 'command-line Ctrl+K changed')
call assert_equal('<Right>', maparg("\<C-l>", 'c'), 'command-line Ctrl+L changed')

call assert_equal('', maparg("\<C-a>", 'n'), 'Normal Ctrl+A acquired a mapping')
call assert_equal('', maparg("\<C-e>", 'n'), 'Normal Ctrl+E acquired a mapping')
call assert_equal('', maparg("\<C-j>", 'n'), 'Normal Ctrl+J acquired a mapping')

let enter_mapping = maparg("\<CR>", 'i', 0, 1)
call assert_equal(1, get(enter_mapping, 'expr', 0), 'Enter lost its expression mapping')
call assert_match('coc#pum#visible()', get(enter_mapping, 'rhs', ''), 'Enter lost its CoC-aware mapping')

enew!
call setline(1, '  alpha')
call cursor(1, 5)
call feedkeys("i\<C-a>X\<Esc>", 'xt')
call assert_equal(['X  alpha'], getline(1, '$'), 'Insert Ctrl+A did not move to the absolute line beginning')

enew!
call setline(1, 'alpha')
call cursor(1, 2)
call feedkeys("i\<C-e>X\<Esc>", 'xt')
call assert_equal(['alphaX'], getline(1, '$'), 'Insert Ctrl+E did not move after the current line')

enew!
call setline(1, 'alphaomega')
call cursor(1, 6)
call feedkeys("i\<C-j>X\<Esc>", 'xt')
call assert_equal(['alpha', 'Xomega'], getline(1, '$'), 'Insert Ctrl+J did not insert a newline')

if !empty(v:errors)
    call writefile(v:errors, $DOTFILES_VIM_RESULT)
    cquit
endif

call writefile(['PASS'], $DOTFILES_VIM_RESULT)
qall!
VIM
}

run_editor_probe() {
    local editor_name=$1
    local editor_path=$2
    local tmp home probe result output state_home
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    home="$tmp/home"
    probe="$tmp/keymap-probe.vim"
    result="$tmp/result.txt"
    output="$tmp/editor.out"
    state_home="$tmp/state"

    make_vim_home "$home"
    mkdir -p "$state_home"
    write_keymap_probe "$probe"

    if ! HOME="$home" XDG_STATE_HOME="$state_home" TERM=xterm \
        DOTFILES_VIM_CONFIG="$VIM_CONFIG" DOTFILES_VIM_RESULT="$result" \
        "$editor_path" -Nu NONE -i NONE -n -es -S "$probe" >"$output" 2>&1; then
        if [ -s "$result" ]; then
            sed "s/^/$editor_name: /" "$result" >&2
        fi
        if [ -s "$output" ]; then
            sed "s/^/$editor_name: /" "$output" >&2
        fi
        fail "$editor_name terminal Insert keymap probe failed"
    fi

    [ "$(cat "$result")" = PASS ] || fail "$editor_name probe did not report PASS"
    printf 'PASS: %s terminal Insert keymaps\n' "$editor_name"
}

test_vim_config_avoids_machine_specific_user_paths

editors_run=0
for editor_name in vim nvim; do
    if editor_path=$(command -v "$editor_name" 2>/dev/null); then
        run_editor_probe "$editor_name" "$editor_path"
        editors_run=$((editors_run + 1))
    else
        printf 'SKIP: %s is unavailable\n' "$editor_name"
    fi
done

[ "$editors_run" -gt 0 ] || fail 'neither vim nor nvim is available'
