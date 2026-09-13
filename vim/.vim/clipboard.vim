" Terminal clipboard integration shared by Vim and Neovim.

if exists('g:loaded_dotfiles_osc52_clipboard')
    finish
endif
let g:loaded_dotfiles_osc52_clipboard = 1

let s:osc52_available = v:false
let s:copy_failed = v:false
let s:failure_warned = v:false

function! s:DisableCopy(message) abort
    let s:osc52_available = v:false
    let s:copy_failed = v:true
    if !s:failure_warned
        echohl WarningMsg
        echomsg 'dotfiles clipboard: ' . a:message
        echohl None
        let s:failure_warned = v:true
    endif
endfunction

function! s:CopyWithNeovim(event) abort
    try
        let lines = copy(a:event.regcontents)
        if a:event.regtype ==# 'V'
            call add(lines, '')
        endif
        call luaeval("require('vim.ui.clipboard.osc52').copy('+')(_A)", lines)
    catch
        call s:DisableCopy('OSC 52 copy failed: ' . v:exception)
    endtry
endfunction

function! s:CopyWithClassicVim(event) abort
    let text = join(a:event.regcontents, "\n")
    if a:event.regtype ==# 'V'
        let text .= "\n"
    endif

    let encoded = system('base64', text)
    if v:shell_error != 0
        call s:DisableCopy('base64 failed')
        return
    endif
    let encoded = substitute(encoded, '\_s', '', 'g')

    let sequence = system('tput -x Ms c ' . shellescape(encoded))
    if v:shell_error != 0
        call s:DisableCopy('OSC 52 sequence generation failed')
        return
    endif

    try
        if writefile([sequence], '/dev/tty', 'b') != 0
            call s:DisableCopy('could not write OSC 52 sequence to the terminal')
        endif
    catch
        call s:DisableCopy('could not write OSC 52 sequence to the terminal: ' . v:exception)
    endtry
endfunction

function! s:CopyYank() abort
    if s:copy_failed || !s:osc52_available || get(v:event, 'operator', '') !=# 'y'
        return
    endif

    let event = deepcopy(v:event)
    if has('nvim')
        call s:CopyWithNeovim(event)
    else
        call s:CopyWithClassicVim(event)
    endif
endfunction

augroup dotfiles_osc52_yank
    autocmd!
    autocmd TextYankPost * call <SID>CopyYank()
augroup END

if has('nvim')
    function! s:DetectNvimOsc52(timer) abort
        if !get(get(g:, 'termfeatures', {}), 'osc52', v:false)
            return
        endif

        let s:osc52_available = v:true

        augroup dotfiles_osc52_capability_init
            autocmd!
        augroup END
    endfunction

    augroup dotfiles_osc52_capability_init
        autocmd!
        autocmd UIEnter * call timer_start(0, function('<SID>DetectNvimOsc52'))
        autocmd TermResponse * call timer_start(0, function('<SID>DetectNvimOsc52'))
    augroup END
else
    if has('unix') && executable('tput') && executable('base64') && filewritable('/dev/tty') == 1
        let s:capability = system('tput -x Ms')
        let s:osc52_available = v:shell_error == 0
                    \ && stridx(s:capability, nr2char(27) . ']52;') == 0
        unlet s:capability
    endif
endif
