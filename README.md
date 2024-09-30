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
Note that the Plugin manager is always installed to `$HOME/.vim/autoload` (which is in the default [runtimepath](https://thevaluable.dev/vim-runtime-guide-example/) of vim and added to nvim in init.vim).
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
Note: Install programs may require elevated privileges. Instead of elevating in a script, it is much easier to run manually from user.
Either call the [script](vim/deploy_install_vim_nvim.ps1) elevated or install vim/neovim through other options.
- [x] fzf not work with Vimtex, has no idea why. There is some encoding issue, see [fzf-not-work-windows](https://github.com/lervag/vimtex/issues/2486).
      This is fixed by using delimiter that is ASCII compatible.
- Vim: 
    - [x] Deploy vim configurations (whole .vim folder and .vimrc file)
    - [x] Installation of plugins 
    - [x] Installation of vim
    - [x] Plugin's extra configs
- nvim
    - [x] Install nvim
    - [x] Deploy its configuration
- ideavim
    - [x] Copy .ideavimrc file so that it will be respect automatically.

# Trouble Shootings

## [coc.nvim] build/index.js not found, please install dependencies and compile coc.nvim by: npm ci

Occationally, the `coc.nvim` plugin will complain that the `build/index.js` is not found.
This is due to the plugin manager does NOT checkout `coc.nvim` to the `release` branch.
You can cd to the `coc.nvim` directory and checkout the `release` branch manually.

# TODO
- Add Zsh dotfile
- Add Tmux conf
