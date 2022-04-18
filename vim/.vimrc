""" Including common settings
let USERHOME=expand("~")
let VIMHOME=USERHOME . "/.vim"

source ~/.vim/.vimrc_common
set spell
set spellfile=~/.vim/spell/en.utf-8.add
for key in ['<Up>', '<Down>', '<Left>', '<Right>']
  exec 'noremap' key '<Nop>'
  exec 'inoremap' key '<Nop>'
  exec 'cnoremap' key '<Nop>'
endfor

""" UI
colorscheme gruvbox
if has("nvim")
    if has("win32")
        set guifont=PragmataPro\ Mono\ Liga:h18
    endif
else
    " set guifont=JetBrains\ Mono:h14   " :cANSI:qDRAFT
    " set guifont=JetBrainsMono\ NF:h14   " :cANSI:qDRAFT
    " set guifont=PragmataPro\ Liga:h14   " :cANSI:qDRAFT " this form lack
    " NertFont support for Mono Version while vim doesn't support non-Mono font
    if has("win32")
        set guifont=FiraCode\ NF:h14
    endif
        " set guifont=PragmataProMono\ Nerd\ Font:h14
endif

""" Key mappings
nnoremap <leader><leader>src :source $MYVIMRC<CR>
nnoremap <leader><leader>rrc :view $MYVIMRC<CR>
nnoremap <leader><leader>erc :edit $MYVIMRC<CR>
nnoremap <leader><leader>crc :edit ~/.vim/.vimrc_common<CR>

""" Python
if has("win32") 
    if has("nvim")
        let g:python3_host_prog  = '~/Miniconda3/envs/vim/python'
    else
        set pythonthreedll=~/Miniconda3/envs/vim/python39.dll
        set pythonthreehome=~/Miniconda3/envs/vim
    endif
else

endif

""" GUI-Settings
if has("gui")
  autocmd GUIEnter * set vb t_vb=
endif
set guioptions-=T
set guioptions-=m
set guioptions-=L
set guioptions-=r
set guioptions-=b

""" Plugin-Airline
set ambiwidth=double
let g:airline_theme='bubblegum'
let g:airline_powerline_fonts = 1
let g:airline#extensions#tabline#enabled = 1
let g:airline#extensions#tabline#left_sep = ' '
let g:airline#extensions#tabline#left_alt_sep = '|'
let g:airline#extensions#tabline#buffer_nr_show = 1
let g:airline#extensions#tabline#show_splits = 1 " will show buffers opened in this tabs
let g:airline#extensions#tabline#show_tab_count = 1
let g:airline#extensions#tabline#tab_nr_type = 2 " splits and tab number
let g:airline#extensions#tabline#exclude_preview = 1
let g:airline#extensions#tabline#fnamemod = ':t'

""" Plugin-indentLine
" let g:indent_guides_guide_size = 1
" let g:indent_guides_start_level = 2

""" Plugin-Rainbow
" 1. vscode default 2. author default 3. vscode show
"   \   'guifgs': ['#B21212', '#1B9CED','#FFFC00'],
"   \   'guifgs': ['royalblue3', 'darkorange3', 'seagreen3', 'firebrick'],
"   \   'guifgs': ['#C186BF', '#268EDB','#F79318'],
    let g:rainbow_conf = {
    \   'guifgs': ['#C186BF', '#268EDB','#F79318'],
    \   'ctermfgs': ['lightblue', 'lightyellow', 'lightcyan', 'lightmagenta'],
    \   'operators': '_,_',
    \   'parentheses': ['start=/(/ end=/)/ fold', 'start=/\[/ end=/\]/ fold', 'start=/{/ end=/}/ fold'],
    \   'separately': {
    \       '*': {},
    \       'tex': {
    \           'parentheses': ['start=/(/ end=/)/', 'start=/\[/ end=/\]/'],
    \       },
    \       'lisp': {
    \           'guifgs': ['royalblue3', 'darkorange3', 'seagreen3', 'firebrick', 'darkorchid3'],
    \       },
    \       'vim': {
    \           'parentheses': ['start=/(/ end=/)/', 'start=/\[/ end=/\]/', 'start=/{/ end=/}/ fold', 'start=/(/ end=/)/ containedin=vimFuncBody', 'start=/\[/ end=/\]/ containedin=vimFuncBody', 'start=/{/ end=/}/ fold containedin=vimFuncBody'],
    \       },
    \       'html': {
    \           'parentheses': ['start=/\v\<((area|base|br|col|embed|hr|img|input|keygen|link|menuitem|meta|param|source|track|wbr)[ >])@!\z([-_:a-zA-Z0-9]+)(\s+[-_:a-zA-Z0-9]+(\=("[^"]*"|'."'".'[^'."'".']*'."'".'|[^ '."'".'"><=`]*))?)*\>/ end=#</\z1># fold'],
    \       },
    \       'css': 0,
    \   }
    \}
let g:rainbow_active = 1

""" Vim-Tex
let g:tex_flavor = 'latex'
if has("nvim")
    if has("win32")
        let g:vimtex_compiler_progname = '~/Miniconda3/envs/vim/Scripts/nvr.exe'
    else
        let g:vimtex_compiler_progname = 'nvr'
    endif
endif
if has("win32")
    """ In windows, let us configure the viewer through the general interface.
    let g:vimtex_view_general_viewer = 'C:/Users/huwei/AppData/Local/SumatraPDF/SumatraPDF.exe'
    let g:vimtex_view_general_options = '-reuse-instance -forward-search @tex @line @pdf'
    let g:vimtex_view_general_options_latexmk = '-reuse-instance'
else
    """ In linux, zathura is the supported viewer. We simply set the view method.
    let g:vimtex_view_method = 'zathura'
endif
let g:vimtex_quickfix_open_on_warning = 0
let g:vimtex_format_enabled = 1
let g:vimtex_fold_enabled = 1
let g:vimtex_fold_manual = 1
set conceallevel=2
let g:tex_conceal= "abdmgs"
nnoremap <localleader>lf :call vimtex#fzf#run()<cr>

""" NerdCommenter
let g:NERDSpaceDelims = 1 " add space after comment
let g:NERDCompactSexyComs = 1
let g:NERDCommentEmptyLines = 1
let g:NERDTrimTrailingWhitespace = 1
let g:NERDToggleCheckAllLines = 1
" nmap <C-/> <Plug>NERDCommenterToggle
" vmap <C-/> <Plug>NERDCommenterToggle<CR>gv

""" FZF
let g:fzf_layout = {'window': {'width': 0.9, 'height': 0.85} }
let g:fzf_preview_window = ''

""" UltiSnips
let g:UltiSnipsExpandTrigger = '<tab>'
let g:UltiSnipsJumpForwardTrigger = '<tab>'
let g:UltiSnipsJumpBackwardTrigger = '<s-tab>'
let g:UltiSnipsSnippetDirectories = [$HOME.'/.vim/Usnippets']
let g:UltiSnipsSnippetStorageDirectoryForUltiSnipsEdit = "~/.vim/Usnippets"

""" COC
inoremap <silent><expr> <cr> pumvisible() ? coc#_select_confirm()
                              \: "\<C-g>u\<CR>\<c-r>=coc#on_enter()\<CR>"
if !executable("node")
    let g:coc_node_path = "/home/huwei/.nvm/versions/node/v16.14.2/bin/node"
endif

""" DevIcons
let g:WebDevIconsNerdTreeAfterGlyphPadding = ''
let g:DevIconsEnableFoldersOpenClose = 1
let g:WebDevIconsTabAirLineBeforeGlyphPadding = ' '
let g:WebDevIconsNerdTreeGitPluginForceVAlign = 1
let g:webdevicons_conceal_nerdtree_brackets = 1
let g:WebDevIconsUnicodeGlyphDoubleWidth = 0
let g:WebDevIconsUnicodeDecorateFileNodes = 0
let g:DevIconsEnableFolderPatternMatching = 1

""" NERDTree File highlighting
function! NERDTreeHighlightFile(extension, fg, bg, guifg, guibg)
 exec 'autocmd FileType nerdtree highlight ' . a:extension .' ctermbg='. a:bg .' ctermfg='. a:fg .' guibg='. a:guibg .' guifg='. a:guifg
 exec 'autocmd FileType nerdtree syn match ' . a:extension .' #^\s\+.*'. a:extension .'$#'
endfunction
call NERDTreeHighlightFile('jade', 'green', 'none', 'green', '#151515')
call NERDTreeHighlightFile('ini', 'yellow', 'none', 'yellow', '#151515')
call NERDTreeHighlightFile('md', 'blue', 'none', '#3366FF', '#151515')
call NERDTreeHighlightFile('yml', 'yellow', 'none', 'yellow', '#151515')
call NERDTreeHighlightFile('config', 'yellow', 'none', 'yellow', '#151515')
call NERDTreeHighlightFile('conf', 'yellow', 'none', 'yellow', '#151515')
call NERDTreeHighlightFile('json', 'yellow', 'none', 'yellow', '#151515')
call NERDTreeHighlightFile('html', 'yellow', 'none', 'yellow', '#151515')
call NERDTreeHighlightFile('styl', 'cyan', 'none', 'cyan', '#151515')
call NERDTreeHighlightFile('css', 'cyan', 'none', 'cyan', '#151515')
call NERDTreeHighlightFile('coffee', 'Red', 'none', 'red', '#151515')
call NERDTreeHighlightFile('js', 'Red', 'none', '#ffa500', '#151515')
call NERDTreeHighlightFile('php', 'Magenta', 'none', '#ff00ff', '#151515')
call NERDTreeHighlightFile('ds_store', 'Gray', 'none', '#686868', '#151515')
call NERDTreeHighlightFile('gitconfig', 'Gray', 'none', '#686868', '#151515')
call NERDTreeHighlightFile('gitignore', 'Gray', 'none', '#686868', '#151515')
call NERDTreeHighlightFile('bashrc', 'Gray', 'none', '#686868', '#151515')
call NERDTreeHighlightFile('bashprofile', 'Gray', 'none', '#686868', '#151515')

"""
command! LoadSession if filereadable(expand("~/.vim/session.vim", 1)) | source ~/.vim/session.vim
    \ | else | Obsession ~/.vim/session.vim | endif
autocmd VimEnter * nested LoadSession

"""
function! SaveWithDateToUnamed(filename, filedir)
    let allBuf = getbufinfo()
    let bufinfo = allBuf[-1]
    if ( len(bufinfo.name) == 0 ) && ( bufinfo.listed == 1 ) && ( len(allBuf) > 1 || bufinfo.bufnr != 1 )
        " if there is more than one buffer, we believe it is what we manually
        " added. Or if the buffer number is not 1.
        let l:filename = fnameescape(a:filedir . fnamemodify(a:filename, ':r') . strftime("%y%m%d_%H%M"))
        " execute string(bufinfo.bufnr) . "w " . l:filename " As we are in
        " BufAdd stage, current buffer is still the previous one. We cannot
        " save it.
        execute string(bufinfo.bufnr) . "bw"
        echom printf("wiped %s: %s!", bufinfo.bufnr, bufinfo.name)
        execute "e " . l:filename
    endif
    " if len(expand("%:t")) == 0 && len(getbufinfo({'buflisted':1})) > 1 " we will save No Name Buffer only if there is also other buffer there.
        " " When vim enter, it will create an empty buffer, which we will not save.
        " let l:filename = fnameescape(a:filedir . fnamemodify(a:filename, ':r') . strftime("%y%m%d_%H%M"))
        " execute "save " . l:filename
        " execute "bw #"
    " endif
endfunction
" We don't use BufNew event as at that time, the buffer is not yet created we
" cannot get the created buffer's info.
" BufAdd might be a better choice.
" autocmd BufEnter * call SaveWithDateToUnamed("unnamed", "~\\.vim\\unnamed\\")
if has("win32")
    autocmd BufAdd * call SaveWithDateToUnamed("unnamed", "~\\.vim\\unnamed\\") " This will replace all unnamed, manually added,  listed buffer with a `named` one.
else
    autocmd BufAdd * call SaveWithDateToUnamed("unnamed", "~/.vim/unnamed/") " This will replace all unnamed, manually added,  listed buffer with a `named` one.
endif
" TODO: need to make another autocmd that delete saved unnamed file if they
" are saved to another place.
" TODO: need to exclude NERDTree from creating new file.
" TODO: need to exclude FZF in Vimtex from creating new file.
" TODO: need to exclude checkhealth 