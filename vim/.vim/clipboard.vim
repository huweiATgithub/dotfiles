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
        call setreg('+', a:event.regcontents, a:event.regtype)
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
    let s:nvim_provider_checked = v:false

    function! s:ResolveNvimProvider(timer) abort
        if s:nvim_provider_checked
            return
        endif
        if !get(get(g:, 'termfeatures', {}), 'osc52', v:false)
            return
        endif

        let s:nvim_provider_checked = v:true
        try
            let s:osc52_available = provider#clipboard#Executable() ==# 'OSC 52'
            if s:osc52_available
                let g:loaded_clipboard_provider = 2
            endif
        catch
            call s:DisableCopy('provider detection failed: ' . v:exception)
        endtry

        augroup dotfiles_osc52_provider_init
            autocmd!
        augroup END
    endfunction

    augroup dotfiles_osc52_provider_init
        autocmd!
        autocmd UIEnter * call timer_start(0, function('<SID>ResolveNvimProvider'))
        autocmd TermResponse * call timer_start(0, function('<SID>ResolveNvimProvider'))
    augroup END
else
    if has('unix') && executable('tput') && executable('base64') && filewritable('/dev/tty') == 1
        let s:capability = system('tput -x Ms')
        let s:osc52_available = v:shell_error == 0
                    \ && stridx(s:capability, nr2char(27) . ']52;') == 0
        unlet s:capability
    endif
endif
