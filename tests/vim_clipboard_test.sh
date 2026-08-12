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

write_nvim_provider() {
    local runtime=$1
    mkdir -p "$runtime/autoload/provider"
    cat > "$runtime/autoload/provider/clipboard.vim" <<'VIM'
let g:loaded_clipboard_provider = 0

function! provider#clipboard#Executable() abort
    let g:dotfiles_provider_resolutions += 1
    return g:dotfiles_provider_name
endfunction

function! provider#clipboard#Call(method, args) abort
    if a:method ==# 'set'
        let g:dotfiles_provider_sets += 1
        if get(g:, 'dotfiles_provider_set_fails', 0)
            throw 'fixture clipboard write failure'
        endif
        call add(g:dotfiles_provider_payloads, deepcopy(a:args))
    endif
    return 0
endfunction
VIM
}

write_nvim_probe() {
    local probe=$1
    local provider_name=$2
    local failing_copy=$3
    cat > "$probe" <<VIM
let g:dotfiles_provider_resolutions = 0
let g:dotfiles_provider_sets = 0
let g:dotfiles_provider_payloads = []
let g:dotfiles_provider_name = '$provider_name'
let g:dotfiles_provider_set_fails = $failing_copy
execute 'set runtimepath^=' . fnameescape(\$DOTFILES_FAKE_RUNTIME)

try
    execute 'source ' . fnameescape(\$DOTFILES_CLIPBOARD_CONFIG)
    execute 'source ' . fnameescape(\$DOTFILES_CLIPBOARD_CONFIG)
catch
    call writefile(['configuration error: ' . v:exception, 'at ' . v:throwpoint], \$DOTFILES_VIM_RESULT)
    cquit
endtry

call assert_equal('', &clipboard, 'clipboard option changed')
call assert_equal(0, g:dotfiles_provider_resolutions, 'provider resolved while configuration loaded')

let g:termfeatures = {'osc52': v:true}
doautocmd TermResponse
sleep 10m
call assert_equal(1, g:dotfiles_provider_resolutions, 'provider was not resolved once after terminal detection')
if '$provider_name' ==# 'OSC 52'
    call assert_equal(2, g:loaded_clipboard_provider, 'late OSC 52 detection did not activate the provider')
else
    call assert_equal(0, g:loaded_clipboard_provider, 'non-OSC provider was activated')
endif
doautocmd TermResponse
sleep 10m
call assert_equal(1, g:dotfiles_provider_resolutions, 'provider resolution was not cached')

enew!
call setline(1, 'alpha beta')
normal! 0yiw
call assert_equal('alpha', getreg('"'), 'word yank changed the unnamed register')

if '$provider_name' ==# 'OSC 52' && !$failing_copy
    call assert_equal(1, g:dotfiles_provider_sets, 'word yank did not copy exactly once')
    call assert_equal([['alpha'], 'v', '+'], g:dotfiles_provider_payloads[0], 'word yank copied the wrong provider payload')
elseif '$provider_name' !=# 'OSC 52'
    call assert_equal(0, g:dotfiles_provider_sets, 'non-OSC provider received a yank')
endif

let copies_after_yank = g:dotfiles_provider_sets
enew!
call setline(1, 'alpha beta')
normal! 0diw
call assert_equal('alpha', getreg('"'), 'delete stopped using the unnamed register')
call assert_equal(copies_after_yank, g:dotfiles_provider_sets, 'delete reached the clipboard provider')

enew!
call setline(1, 'alpha beta')
execute "normal! 0ciwchanged\<Esc>"
call assert_equal(copies_after_yank, g:dotfiles_provider_sets, 'change reached the clipboard provider')

call setreg('"', 'internal')
normal! p
call assert_equal(copies_after_yank, g:dotfiles_provider_sets, 'put reached the clipboard provider')

if '$provider_name' ==# 'OSC 52' && !$failing_copy
    enew!
    call setline(1, 'alpha beta')
    normal! 0"ayiw
    call assert_equal('alpha', getreg('a'), 'named yank changed its target register')
    call assert_equal(2, g:dotfiles_provider_sets, 'named yank did not copy exactly once')

    enew!
    call setline(1, 'alpha beta')
    normal! yy
    call assert_equal(3, g:dotfiles_provider_sets, 'line yank did not copy exactly once')
    call assert_equal([['alpha beta', ''], 'V', '+'], g:dotfiles_provider_payloads[2], 'line yank copied the wrong provider payload')

    enew!
    call setline(1, 'alpha beta')
    normal! 0vey
    call assert_equal(4, g:dotfiles_provider_sets, 'Visual yank did not copy exactly once')
endif

if '$provider_name' ==# 'OSC 52' && $failing_copy
    enew!
    call setline(1, 'gamma delta')
    normal! 0yiw
    call assert_equal(1, g:dotfiles_provider_sets, 'failed provider was invoked more than once')
endif

call assert_equal(1, g:dotfiles_provider_resolutions, 'yanks resolved the provider again')

if !empty(v:errors)
    call writefile(v:errors, \$DOTFILES_VIM_RESULT)
    cquit
endif
call writefile(['PASS'], \$DOTFILES_VIM_RESULT)
qall!
VIM
}

run_nvim_probe() {
    local name=$1
    local provider_name=$2
    local failing_copy=${3:-0}
    local tmp runtime probe result output
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    runtime="$tmp/runtime"
    probe="$tmp/probe.vim"
    result="$tmp/result.txt"
    output="$tmp/nvim.out"

    write_nvim_provider "$runtime"
    write_nvim_probe "$probe" "$provider_name" "$failing_copy"

    if ! NVIM_LOG_FILE=/dev/null DOTFILES_FAKE_RUNTIME="$runtime" \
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

run_nvim_probe 'Neovim OSC 52 yank behavior' 'OSC 52'
run_nvim_probe 'Neovim rejects non-OSC providers' 'xclip'
run_nvim_probe 'Neovim disables a failed OSC 52 provider' 'OSC 52' 1
run_classic_probe 'classic Vim OSC 52 yank behavior'
run_classic_probe 'classic Vim preserves linewise yank boundaries' 0 0 1 1
run_classic_probe 'classic Vim ignores missing Ms capability' 1
run_classic_probe 'classic Vim disables a failed OSC 52 copy' 0 1 2
