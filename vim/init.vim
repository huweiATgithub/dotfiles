set runtimepath^=~/.vim runtimepath+=~/.vim/after
let &packpath = &runtimepath
set inccommand=nosplit
source ~/.vimrc

if exists('g:fvim_loaded')
    nnoremap <silent> <C-ScrollWheelUp> :set guifont=+<CR>
    nnoremap <silent> <C-ScrollWheelDown> :set guifont=-<CR>
    FVimCursorSmoothMove v:true
    Python (:python) support seems to be automatically installed

    Python (:python) support seems to be automatically installed

    FVimCursorSmoothBlink v:true
    FVimFontLigature v:true
    FVimFontAntialias v:true
    FVimFontAutohint v:true
    FVimFontHintLevel 'full'
end


function! SetServerName()
    let nvim_server_file = VIMHOME . "/curnvimserver.txt"
    let cmd = printf("echo %s > %s", v:servername, nvim_server_file)
    echo cmd
    call system(cmd)
endfunction


augroup vimtex_common
    autocmd!
    autocmd VimEnter * call SetServerName()
augroup END
