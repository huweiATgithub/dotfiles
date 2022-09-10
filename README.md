# Vim
All vim related files are put in the folder [vim](vim).
## Configurations
---
For using neovim, deploy the init.vim,
- [init.vim](vim/init.vim): configuration of neovim, it will load vim's compatible configuration files, namely the [.vimrc](vim/.vimrc)
---
- [.ideavimrc](vim/.ideavimrc): configuration file of ideavim, will load .vimrc_common
---
Configuration for running vim. They will also be loaded by neovim and ideavim.
- [.vimrc](vim/.vimrc): configuration file of vim, will load .vimrc_common
- [.vimrc_common](vim/.vim/.vimrc_common): configuration file that both applied to vim and ideavim. Will load configuration mswin.vim.
- [mswin.vim](vim/.vim/mswin.vim): cofniguration file for Windows like shortcuts.
---
## Plugins extra configurations
- [Ultrasnips](vim/.vim/Usnippets)

## Scripts development
### Linux (Ubuntu) [vim/deploy.sh](vim/deploy.sh)
- Vim: 
    - [x] Deploy vim configurations (whole .vim folder and .vimrc file)
    - [x] Installation of plugins. Use nvim to install is the easiest one. (Also we silent the selection of colorscheme, see the [issue](https://github.com/junegunn/vim-plug/issues/225))
    - [x] Installation of vim
    - [x] Plugin's extra configs
- nvim
    - [x] Install nvim (through nvim's package repo)
    - [x] Deploy its configuration
- ideavim
    - [x] Copy .ideavimrc file so that it will be respect automatically.
### Windows [deploy.bat](deploy.bat)
- [ ] Move script to vim folder
- [ ] Use Powershell instead of bat
- Vim: 
    - [ ] Deploy vim configurations (whole .vim folder and .vimrc file)
    - [ ] Installation of plugins
    - [ ] Installation of vim
    - [x] Plugin's extra configs
- nvim
    - [ ] Install nvim (through nvim's package repo)
    - [ ] Deploy its configuration
- ideavim
    - [ ] Copy .ideavimrc file so that it will be respect automatically.
# TODO
- Add Zsh dotfile
- Add Tmux conf
