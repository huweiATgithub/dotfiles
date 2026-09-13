#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
PLUGIN_HOME=${DOTFILES_VIM_PLUGIN_HOME:-$HOME/.vim}

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

# Exercise installed plugins without installing anything or loading personal state.
plugins=(nerdtree vim-airline vim-airline-themes vimtex)
if [ ! -f "$PLUGIN_HOME/autoload/plug.vim" ]; then
    printf 'SKIP: vim-plug is unavailable in %s\n' "$PLUGIN_HOME"
    exit 0
fi
for plugin in "${plugins[@]}"; do
    if [ ! -d "$PLUGIN_HOME/plugged/$plugin" ]; then
        printf 'SKIP: %s is unavailable in %s\n' "$plugin" "$PLUGIN_HOME"
        exit 0
    fi
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fixture_home="$tmp/home"
mkdir -p "$fixture_home/.vim/autoload" "$fixture_home/.vim/plugged" "$tmp/tree" "$tmp/bin"
printf '#!/bin/sh\nexit 0\n' > "$tmp/bin/msgfmt"
chmod +x "$tmp/bin/msgfmt"
cp "$ROOT_DIR/vim/.vimrc" "$fixture_home/.vimrc"
cp "$ROOT_DIR/vim/.vim/"{.vimrc_common,mswin.vim,clipboard.vim} "$fixture_home/.vim/"
cp "$PLUGIN_HOME/autoload/plug.vim" "$fixture_home/.vim/autoload/plug.vim"
for plugin in "${plugins[@]}"; do
    ln -s "$PLUGIN_HOME/plugged/$plugin" "$fixture_home/.vim/plugged/$plugin"
done
printf 'alpha beta\n' > "$tmp/tree/example.txt"
printf '\\documentclass{article}\n\\begin{document}\nExample\n\\end{document}\n' > "$tmp/example.tex"

cat > "$tmp/probe.vim" <<'VIM'
function! s:probe() abort
    try
        call assert_equal(-1, index(airline#extensions#get_loaded_extensions(), 'po'), 'Airline PO extension loaded')
        if $DOTFILES_VIM_CASE ==# 'directory_startup'
            call assert_equal('nerdtree', &filetype, 'startup directory did not open NERDTree')
        elseif $DOTFILES_VIM_CASE ==# 'directory_missing_plugin'
            call assert_equal('netrw', &filetype, 'missing NERDTree did not leave directory browsing to netrw')
            call assert_false(exists('g:loaded_nerd_tree'), 'missing NERDTree appears loaded')
        else
            call assert_false(exists('g:loaded_nerd_tree'), 'NERDTree loaded before use')
            if $DOTFILES_VIM_CASE ==# 'directory_edit'
                execute 'edit ' . fnameescape($DOTFILES_VIM_ROOT . '/tree')
                call assert_equal('nerdtree', &filetype, ':edit directory did not open NERDTree')
            elseif $DOTFILES_VIM_CASE ==# 'tree_mapping'
                call feedkeys("\\dt", 'xt')
                call assert_equal('nerdtree', &filetype, 'NERDTree toggle mapping did not activate the tree')
                call assert_equal(1, get(g:, 'loaded_nerdtree_fs_menu', 0), 'NERDTree filesystem menu is unavailable')
                NERDTreeClose
                execute 'edit ' . fnameescape($DOTFILES_VIM_ROOT . '/tree/example.txt')
                call feedkeys("\\df", 'xt')
                call assert_equal('nerdtree', &filetype, 'NERDTree find mapping did not activate the tree')
            elseif $DOTFILES_VIM_CASE ==# 'resourced'
                NERDTree
                NERDTreeClose
                source ~/.vimrc
                call assert_false(exists('#dotfiles_lazy_plugins#BufEnter'), 're-sourcing reinstated the NERDTree loader')
                execute 'edit ' . fnameescape($DOTFILES_VIM_ROOT . '/tree')
                call assert_equal('nerdtree', &filetype, 'directory browsing failed after re-sourcing')
            elseif $DOTFILES_VIM_CASE ==# 'tex'
                execute 'edit ' . fnameescape($DOTFILES_VIM_ROOT . '/example.tex')
                call assert_true(exists('b:vimtex'), 'VimTeX native filetype initialization did not run')
            endif
        endif
    catch
        call add(v:errors, v:exception . ' at ' . v:throwpoint)
    endtry
    call writefile(empty(v:errors) ? ['PASS'] : v:errors, $DOTFILES_VIM_RESULT)
    if !empty(v:errors)
        cquit
    endif
    qall!
endfunction
autocmd VimEnter * nested call <SID>probe()
VIM

editors_run=0
for editor_name in vim nvim; do
    if ! editor_path=$(command -v "$editor_name" 2>/dev/null); then
        printf 'SKIP: %s is unavailable\n' "$editor_name"
        continue
    fi
    editors_run=$((editors_run + 1))
    for test_case in blank directory_startup directory_edit tree_mapping resourced directory_missing_plugin tex; do
        result="$tmp/result.txt"
        output="$tmp/editor.out"
        rm -f "$result"
        args=(-N --cmd 'set runtimepath^=~/.vim' -u "$fixture_home/.vimrc" -i NONE -n -es -S "$tmp/probe.vim")
        case "$test_case" in
            directory_startup) args+=("$tmp/tree") ;;
            directory_missing_plugin)
                rm "$fixture_home/.vim/plugged/nerdtree"
                args+=("$tmp/tree")
                ;;
        esac
        if ! HOME="$fixture_home" PATH="$tmp/bin:/usr/local/bin:/usr/bin:/bin" TERM=xterm \
            XDG_CONFIG_HOME="$tmp/config" XDG_DATA_HOME="$tmp/data" XDG_STATE_HOME="$tmp/state" XDG_CACHE_HOME="$tmp/cache" \
            DOTFILES_VIM_CASE="$test_case" DOTFILES_VIM_ROOT="$tmp" \
            DOTFILES_VIM_RESULT="$result" \
            "$editor_path" "${args[@]}" >"$output" 2>&1; then
            [ ! -s "$result" ] || cat "$result" >&2
            [ ! -s "$output" ] || cat "$output" >&2
            fail "$editor_name $test_case lazy activation failed"
        fi
        [ -f "$result" ] && [ "$(cat "$result")" = PASS ] || fail "$editor_name $test_case did not report PASS"
        if [ "$test_case" = directory_missing_plugin ]; then
            ln -s "$PLUGIN_HOME/plugged/nerdtree" "$fixture_home/.vim/plugged/nerdtree"
        fi
        printf 'PASS: %s %s lazy activation\n' "$editor_name" "$test_case"
    done
done
[ "$editors_run" -gt 0 ] || fail 'neither vim nor nvim is available'
