""" Include common settings
let USERHOME=expand("~")
let VIMHOME=USERHOME . "/.vim"
source ~/.vim/.vimrc_common
set spell
set spellfile=~/.vim/spell/en.utf-8.add


""" UI
silent! colorscheme gruvbox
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
" GUI-Settings
if has("gui")
  autocmd GUIEnter * set vb t_vb=
endif
set guioptions-=T
set guioptions-=m
set guioptions-=L
set guioptions-=r
set guioptions-=b

""" Key mappings
nnoremap <leader><leader>src :source $MYVIMRC<CR>
nnoremap <leader><leader>rrc :view $MYVIMRC<CR>
nnoremap <leader><leader>erc :edit $MYVIMRC<CR>
nnoremap <leader><leader>crc :edit ~/.vim/.vimrc_common<CR>
" Discourage the usage of Arrows
for key in ['<Up>', '<Down>', '<Left>', '<Right>']
  exec 'noremap' key '<Nop>'
  exec 'inoremap' key '<Nop>'
  exec 'cnoremap' key '<Nop>'
endfor
" In insert or command mode, move normally by using Ctrl
inoremap <C-h> <Left>
inoremap <C-j> <Down>
inoremap <C-k> <Up>
inoremap <C-l> <Right>
cnoremap <C-h> <Left>
cnoremap <C-j> <Down>
cnoremap <C-k> <Up>
cnoremap <C-l> <Right>

""" Python-executable-config-for-windows
if has("win32") 
    let s:envs_prefix = substitute(expand('$MAMBA_ROOT_PREFIX'), '\\', '/', 'g') . '/envs/vim'
    let g:python3_host_prog  = s:envs_prefix . '/python.exe'
    if !has("nvim")
        set pythonthreedll= s:envs_prefix . '/python312.dll'
        set pythonthreehome= s:envs_prefix
    endif
endif

""" Plugin-Airline
set ambiwidth=double
let g:airline_theme='bubblegum'
let g:airline_powerline_fonts = 1
if !exists('g:airline_symbols')
    let g:airline_symbols = {}
endif
" some special symbols in default airline might not available even after installing the powerline fonts
" To make things symbol as well as for personal taste, we decide to adjust symbols as follows.
let g:airline_symbols.linenr = ' Ln '
let g:airline_symbols.colnr = 'Col '
let g:airline_symbols.whitespace = ' '
let g:airline_symbols.maxlinenr = ' '
" extension-tabline
let g:airline#extensions#tabline#enabled = 1
let g:airline#extensions#tabline#left_sep = ' '
let g:airline#extensions#tabline#left_alt_sep = '|'
let g:airline#extensions#tabline#buffer_nr_show = 1
let g:airline#extensions#tabline#show_splits = 1 " will show buffers opened in this tabs
let g:airline#extensions#tabline#show_tab_count = 1
let g:airline#extensions#tabline#tab_nr_type = 2 " splits and tab number
let g:airline#extensions#tabline#exclude_preview = 1
let g:airline#extensions#tabline#fnamemod = ':t'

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

""" Plugin-VimTex
let g:tex_flavor = 'latex'
if has("win32")
    """ In windows, let us configure the viewer through the general interface.
    let g:vimtex_view_general_viewer = 'C:/Users/huwei/AppData/Local/SumatraPDF/SumatraPDF.exe'
    let g:vimtex_view_general_options = '-reuse-instance -forward-search @tex @line @pdf'
    " Set the reverse search command in SumatraPDF
    " cmd /c for /F %i in ('type %UserProfile%\.vim\curnvimserver.txt') do %UserProfile%\Miniconda3\envs\vim\Scripts\nvr.exe --servername %i -c "normal! zzzv" +"%l" "%f"
    " Note that we have written the server info into the txt file, see init.vim

else
    """ In linux, zathura is the supported viewer. We simply set the view method.
    let g:vimtex_view_method = 'zathura'
endif
let g:vimtex_quickfix_open_on_warning = 0
let g:vimtex_format_enabled = 1
let g:vimtex_fold_enabled = 1
let g:vimtex_fold_manual = 1
set conceallevel=0
let g:tex_conceal= "abdmgs"
nnoremap <localleader>lf :call vimtex#fzf#run('ctli', g:fzf_layout)<cr>

""" Plugin-NerdCommenter
let g:NERDSpaceDelims = 1 " add space after comment
let g:NERDCompactSexyComs = 1
let g:NERDCommentEmptyLines = 1
let g:NERDTrimTrailingWhitespace = 1
let g:NERDToggleCheckAllLines = 1
" nmap <C-/> <Plug>NERDCommenterToggle
" vmap <C-/> <Plug>NERDCommenterToggle<CR>gv

""" Plugin-FZF
let g:fzf_layout = {'window': {'width': 0.9, 'height': 0.85} }
let g:fzf_preview_window = ''

""" Plugin-UltiSnips
let g:UltiSnipsExpandTrigger = '<tab>'
let g:UltiSnipsJumpForwardTrigger = '<tab>'
let g:UltiSnipsJumpBackwardTrigger = '<s-tab>'
let g:UltiSnipsSnippetDirectories = [$HOME.'/.vim/Usnippets']
let g:UltiSnipsSnippetStorageDirectoryForUltiSnipsEdit = "~/.vim/Usnippets"

""" Plugin-COC
inoremap <silent><expr> <TAB>
      \ coc#pum#visible() ? coc#pum#next(1) :
      \ CheckBackspace() ? "\<Tab>" :
      \ coc#refresh()
inoremap <expr><S-TAB> coc#pum#visible() ? coc#pum#prev(1) : "\<C-h>"
inoremap <silent><expr> <CR> coc#pum#visible() ? coc#pum#confirm()
                              \: "\<C-g>u\<CR>\<c-r>=coc#on_enter()\<CR>"
                            
function! CheckBackspace() abort
  let col = col('.') - 1
  return !col || getline('.')[col - 1]  =~# '\s'
endfunction

if !executable("node")
    let g:coc_node_path = "/home/huwei/.nvm/versions/node/v16.14.2/bin/node"
endif
" we can also vim -c 'CocInstall -sync coc-json ...' to install extensions from cml.
" It is simpler to keep it in the .vimrc file. Coc will automatically download missing extensions when started.
let g:coc_global_extensions = ['coc-json', 'coc-vimtex', 'coc-ultisnips']

""" Plugin-DevIcons
if $TERM==""
    let g:WebDevIconsNerdTreeAfterGlyphPadding = ''
    let g:DevIconsEnableFoldersOpenClose = 1
    let g:WebDevIconsTabAirLineBeforeGlyphPadding = ' '
    let g:WebDevIconsNerdTreeGitPluginForceVAlign = 1
    let g:webdevicons_conceal_nerdtree_brackets = 1
    let g:WebDevIconsUnicodeGlyphDoubleWidth = 0
    let g:WebDevIconsUnicodeDecorateFileNodes = 0
    let g:DevIconsEnableFolderPatternMatching = 1
else
    let g:webdevicons_enable = 0
endif

""" Plugin-NERDTree
nnoremap <leader>dt :NERDTreeToggle<CR>
nnoremap <leader>df :NERDTreeFind<CR>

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

""" Restore last open files
command! LoadSession if filereadable(expand("~/.vim/session.vim", 1)) | source ~/.vim/session.vim
    \ | else | Obsession ~/.vim/session.vim | endif
if $TERM == ""
    autocmd VimEnter * nested LoadSession
endif
