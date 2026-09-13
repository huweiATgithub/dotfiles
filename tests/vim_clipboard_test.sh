#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
CLIPBOARD_CONFIG="$ROOT_DIR/vim/.vim/clipboard.vim"

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

assert_count() {
    local expected=$1
    local pattern=$2
    local file=$3
    local actual
    actual=$(grep -cFx -- "$pattern" "$file" || true)
    [ "$actual" -eq "$expected" ] || fail "expected $expected '$pattern' entries in $file, got $actual"
}

write_nvim_boundary() {
    local runtime=$1
    mkdir -p "$runtime/autoload/provider"
    cat > "$runtime/autoload/provider/clipboard.vim" <<'VIM'
let g:loaded_clipboard_provider = 0

function! provider#clipboard#Executable() abort
    let g:dotfiles_provider_resolutions += 1
    throw 'clipboard executable discovery is forbidden'
endfunction

function! provider#clipboard#Call(method, args) abort
    let g:dotfiles_provider_calls += 1
    throw 'generic clipboard provider calls are forbidden'
endfunction
VIM
}

write_nvim_probe() {
    local probe=$1
    cat > "$probe" <<'VIM'
let g:dotfiles_provider_resolutions = 0
let g:dotfiles_provider_calls = 0
let g:dotfiles_copy_calls = 0
let g:dotfiles_osc52_payloads = []
execute 'set runtimepath^=' . fnameescape($DOTFILES_FAKE_RUNTIME)

lua << LUA
vim.api.nvim_ui_send = function(sequence)
    vim.g.dotfiles_copy_calls = vim.g.dotfiles_copy_calls + 1
    if vim.env.DOTFILES_COPY_FAILS == '1' then
        error('fixture terminal write failure')
    end
    local payloads = vim.g.dotfiles_osc52_payloads
    payloads[#payloads + 1] = sequence
    vim.g.dotfiles_osc52_payloads = payloads
end
LUA

try
    execute 'source ' . fnameescape($DOTFILES_CLIPBOARD_CONFIG)
    execute 'source ' . fnameescape($DOTFILES_CLIPBOARD_CONFIG)
catch
    call writefile(['configuration error: ' . v:exception, 'at ' . v:throwpoint], $DOTFILES_VIM_RESULT)
    cquit
endtry

function! s:assert_payload(index, base64) abort
    call assert_equal("\<Esc>]52;c;" . a:base64 . "\<Esc>\\", get(g:dotfiles_osc52_payloads, a:index, ''), 'wrong OSC 52 bytes for yank ' . a:index)
endfunction

call assert_equal('', &clipboard, 'clipboard option changed')
call assert_equal(0, g:dotfiles_provider_resolutions, 'provider resolved while configuration loaded')

doautocmd UIEnter
sleep 10m
enew!
call setline(1, 'before detection')
normal! yy
call assert_equal(0, g:dotfiles_copy_calls, 'yank copied before terminal support was detected')

let g:termfeatures = {'osc52': str2nr($DOTFILES_HAS_OSC52) ? v:true : v:false}
doautocmd TermResponse
sleep 10m
doautocmd TermResponse
sleep 10m
call assert_equal(0, g:dotfiles_provider_resolutions, 'terminal detection searched clipboard executables')
call assert_false(exists('g:loaded_clipboard_provider'), 'terminal detection initialized the generic provider')

enew!
call setline(1, 'alpha beta')
normal! 0yiw
call assert_equal('alpha', getreg('"'), 'word yank changed the unnamed register')
call assert_equal('v', getregtype('"'), 'word yank changed register type')
call assert_equal('alpha', getreg('0'), 'word yank changed the numbered yank register')

if $DOTFILES_HAS_OSC52 ==# '1' && $DOTFILES_COPY_FAILS !=# '1'
    call assert_equal(1, g:dotfiles_copy_calls, 'word yank did not copy exactly once')
    call s:assert_payload(0, 'YWxwaGE=')
elseif $DOTFILES_HAS_OSC52 !=# '1'
    call assert_equal(0, g:dotfiles_copy_calls, 'unsupported terminal received a yank')
endif

let copies_after_yank = g:dotfiles_copy_calls
enew!
call setline(1, 'alpha beta')
normal! 0diw
call assert_equal('alpha', getreg('"'), 'delete stopped using the unnamed register')
call assert_equal('alpha', getreg('-'), 'delete changed the small-delete register')
call assert_equal(copies_after_yank, g:dotfiles_copy_calls, 'delete reached the terminal clipboard')

enew!
call setline(1, 'alpha beta')
execute "normal! 0ciwchanged\<Esc>"
call assert_equal(copies_after_yank, g:dotfiles_copy_calls, 'change reached the terminal clipboard')

call setreg('"', 'internal')
normal! p
call assert_equal(copies_after_yank, g:dotfiles_copy_calls, 'put reached the terminal clipboard')

if $DOTFILES_HAS_OSC52 ==# '1' && $DOTFILES_COPY_FAILS !=# '1'
    enew!
    call setline(1, 'alpha beta')
    let yank_register_before = getreg('0', 1, 1)
    normal! 0"ayiw
    call assert_equal('alpha', getreg('a'), 'named yank changed its target register')
    call assert_equal(yank_register_before, getreg('0', 1, 1), 'named yank changed the numbered yank register')
    call assert_equal(2, g:dotfiles_copy_calls, 'named yank did not copy exactly once')
    call s:assert_payload(1, 'YWxwaGE=')

    enew!
    call setline(1, 'alpha beta')
    normal! yy
    call assert_equal("alpha beta\n", getreg('"'), 'line yank changed the unnamed register')
    call assert_equal('V', getregtype('"'), 'line yank changed register type')
    call assert_equal(3, g:dotfiles_copy_calls, 'line yank did not copy exactly once')
    call s:assert_payload(2, 'YWxwaGEgYmV0YQo=')

    enew!
    call setline(1, 'alpha beta')
    normal! 0vey
    call assert_equal(4, g:dotfiles_copy_calls, 'Visual yank did not copy exactly once')
    call s:assert_payload(3, 'YWxwaGE=')

    enew!
    call setline(1, ['alpha', 'gamma'])
    execute "normal! gg0\<C-v>jly"
    call assert_equal(['al', 'ga'], getreg('"', 1, 1), 'block yank changed the unnamed register')
    call assert_equal("\<C-v>2", getregtype('"'), 'block yank changed register type')
    call assert_equal(5, g:dotfiles_copy_calls, 'block yank did not copy exactly once')
    call s:assert_payload(4, 'YWwKZ2E=')

    enew!
    call setline(1, ['alpha', 'beta'])
    normal! gg0vj$y
    call assert_equal('v', getregtype('"'), 'multiline yank changed register type')
    call assert_equal(6, g:dotfiles_copy_calls, 'multiline yank did not copy exactly once')
    call s:assert_payload(5, 'YWxwaGEKYmV0YQ==')
endif

if $DOTFILES_HAS_OSC52 ==# '1' && $DOTFILES_COPY_FAILS ==# '1'
    enew!
    call setline(1, 'gamma delta')
    normal! 0yiw
    call assert_equal('gamma', getreg('"'), 'failed copy altered the internal yank')
    call assert_equal(1, g:dotfiles_copy_calls, 'failed copy was attempted more than once')
    let warnings = filter(split(execute('messages'), "\n"), 'v:val =~# "dotfiles clipboard: OSC 52 copy failed"')
    call assert_equal(1, len(warnings), 'failed copy did not warn exactly once')
endif

call assert_equal(0, g:dotfiles_provider_resolutions, 'automatic yanks searched clipboard executables')
call assert_equal(0, g:dotfiles_provider_calls, 'automatic yanks accessed the generic provider')
call assert_false(exists('g:loaded_clipboard_provider'), 'automatic yanks initialized the generic provider')
call assert_equal('', &clipboard, 'automatic yanks changed the clipboard option')

if !empty(v:errors)
    call writefile(v:errors, $DOTFILES_VIM_RESULT)
    cquit
endif
call writefile(['PASS'], $DOTFILES_VIM_RESULT)
qall!
VIM
}

run_nvim_probe() {
    local name=$1
    local has_osc52=$2
    local failing_copy=${3:-0}
    local tmp runtime probe result output
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    runtime="$tmp/runtime"
    probe="$tmp/probe.vim"
    result="$tmp/result.txt"
    output="$tmp/nvim.out"

    write_nvim_boundary "$runtime"
    write_nvim_probe "$probe"

    if ! NVIM_LOG_FILE=/dev/null DOTFILES_FAKE_RUNTIME="$runtime" \
        DOTFILES_HAS_OSC52="$has_osc52" DOTFILES_COPY_FAILS="$failing_copy" \
        DOTFILES_CLIPBOARD_CONFIG="$CLIPBOARD_CONFIG" DOTFILES_VIM_RESULT="$result" \
        nvim -Nu NONE -i NONE -n -es -S "$probe" >"$output" 2>&1; then
        [ ! -s "$result" ] || sed 's/^/nvim: /' "$result" >&2
        [ ! -s "$output" ] || sed 's/^/nvim: /' "$output" >&2
        fail "$name"
    fi
    [ "$(cat "$result")" = PASS ] || fail "$name did not report PASS"
    printf 'PASS: %s\n' "$name"
}

write_classic_tools() {
    local bin=$1
    mkdir -p "$bin"
    cat > "$bin/tput" <<'SH'
#!/usr/bin/env bash
if [ "$#" -eq 2 ] && [ "$1" = -x ] && [ "$2" = Ms ]; then
    printf 'probe\n' >> "$DOTFILES_CLIPBOARD_LOG"
    if [ "${DOTFILES_NO_MS:-0}" -eq 1 ]; then
        exit 4
    fi
    printf '\033]52;%%p1%%s;%%p2%%s\007'
    exit 0
fi
if [ "$#" -eq 4 ] && [ "$1" = -x ] && [ "$2" = Ms ] && [ "$3" = c ]; then
    printf 'copy %s\n' "$4" >> "$DOTFILES_CLIPBOARD_LOG"
    if [ "${DOTFILES_COPY_FAILS:-0}" -eq 1 ]; then
        exit 5
    fi
    printf '\033]52;c;%s\007' "$4"
    exit 0
fi
exit 6
SH
    chmod +x "$bin/tput"

    cat > "$bin/base64" <<'SH'
#!/usr/bin/env bash
printf 'base64\n' >> "$DOTFILES_CLIPBOARD_LOG"
exec /usr/bin/base64 "$@"
SH
    chmod +x "$bin/base64"
}

write_classic_probe() {
    local probe=$1
    local yanks=$2
    local linewise=$3
    cat > "$probe" <<VIM
try
    execute 'source ' . fnameescape(\$DOTFILES_CLIPBOARD_CONFIG)
    execute 'source ' . fnameescape(\$DOTFILES_CLIPBOARD_CONFIG)
catch
    call writefile(['configuration error: ' . v:exception, 'at ' . v:throwpoint], \$DOTFILES_VIM_RESULT)
    cquit
endtry

call assert_equal('', &clipboard, 'clipboard option changed')
enew!
call setline(1, 'alpha beta')
if $linewise
    normal! yy
    call assert_equal("alpha beta\n", getreg('"'), 'line yank changed the unnamed register')
    call assert_equal('V', getregtype('"'), 'line yank changed register type')
else
    normal! 0yiw
    call assert_equal('alpha', getreg('"'), 'word yank changed the unnamed register')
endif

enew!
call setline(1, 'alpha beta')
normal! 0diw
call assert_equal('alpha', getreg('"'), 'delete stopped using the unnamed register')

enew!
call setline(1, 'alpha beta')
execute "normal! 0ciwchanged\<Esc>"
call setreg('"', 'internal')
normal! p

if $yanks > 1
    enew!
    call setline(1, 'gamma delta')
    normal! 0yiw
    call assert_equal('gamma', getreg('"'), 'second yank changed the unnamed register')
endif

if !empty(v:errors)
    call writefile(v:errors, \$DOTFILES_VIM_RESULT)
    cquit
endif
call writefile(['PASS'], \$DOTFILES_VIM_RESULT)
qall!
VIM
}

run_classic_probe() {
    local name=$1
    local no_ms=${2:-0}
    local copy_fails=${3:-0}
    local yanks=${4:-1}
    local linewise=${5:-0}
    local tmp bin probe result capture output log expected
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    bin="$tmp/bin"
    probe="$tmp/probe.vim"
    result="$tmp/result.txt"
    capture="$tmp/terminal.capture"
    output="$tmp/vim.out"
    log="$tmp/clipboard.log"
    : > "$log"

    write_classic_tools "$bin"
    write_classic_probe "$probe" "$yanks" "$linewise"

    if ! PATH="$bin:$PATH" TERM=xterm-256color DOTFILES_NO_MS="$no_ms" \
        DOTFILES_COPY_FAILS="$copy_fails" DOTFILES_CLIPBOARD_LOG="$log" \
        DOTFILES_CLIPBOARD_CONFIG="$CLIPBOARD_CONFIG" DOTFILES_VIM_RESULT="$result" \
        script -qefc "vim -Nu NONE -i NONE -n -es -S '$probe'" "$capture" >"$output" 2>&1; then
        [ ! -s "$result" ] || sed 's/^/vim: /' "$result" >&2
        [ ! -s "$output" ] || sed 's/^/vim: /' "$output" >&2
        fail "$name"
    fi
    [ "$(cat "$result")" = PASS ] || fail "$name did not report PASS"
    assert_count 1 probe "$log"

    if [ "$no_ms" -eq 1 ]; then
        assert_count 0 base64 "$log"
        [ "$(grep -c '^copy ' "$log" || true)" -eq 0 ] || fail "unsupported classic Vim emitted an OSC 52 copy"
    elif [ "$copy_fails" -eq 1 ]; then
        assert_count 1 base64 "$log"
        [ "$(grep -c '^copy ' "$log" || true)" -eq 1 ] || fail "failed classic Vim copy path was not disabled"
    else
        assert_count 1 base64 "$log"
        [ "$(grep -c '^copy ' "$log" || true)" -eq 1 ] || fail "classic Vim copied a non-yank operation"
        if [ "$linewise" -eq 1 ]; then
            expected=$(printf '\033]52;c;YWxwaGEgYmV0YQo=\007')
        else
            expected=$(printf '\033]52;c;YWxwaGE=\007')
        fi
        LC_ALL=C grep -aFq -- "$expected" "$capture" || fail "classic Vim did not emit the expected OSC 52 bytes"
    fi

    printf 'PASS: %s\n' "$name"
}

[ -f "$CLIPBOARD_CONFIG" ] || fail "missing terminal clipboard config: $CLIPBOARD_CONFIG"
command -v nvim >/dev/null 2>&1 || fail 'nvim is required'
command -v vim >/dev/null 2>&1 || fail 'vim is required'
command -v script >/dev/null 2>&1 || fail 'script is required for the classic Vim terminal fixture'

run_nvim_probe 'Neovim copies OSC 52 directly without provider discovery' 1
run_nvim_probe 'Neovim ignores missing terminal OSC 52 support' 0
run_nvim_probe 'Neovim disables a failed OSC 52 copy' 1 1
run_classic_probe 'classic Vim OSC 52 yank behavior'
run_classic_probe 'classic Vim preserves linewise yank boundaries' 0 0 1 1
run_classic_probe 'classic Vim ignores missing Ms capability' 1
run_classic_probe 'classic Vim disables a failed OSC 52 copy' 0 1 2
