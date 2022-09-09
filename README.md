# dotfiles 
## Vim
### Vim configurations
- init.vim: configuration of neovim, it will load vim's compatible configuration files, will load .vimrc
---
- .vimrc: configuration file of vim, will load .vimrc_common
- .ideavimrc: configuration file of ideavim, will load .vimrc_common
---
- .vimrc_common: configuration file that both applied to vim and ideavim
---
- msvin.vim: cofniguration file for Windows
### Plugins configurations
- [Ultrasnips](vim/.vim/Usnippets)

# Scripts development
- Deploy vim configurations in linux
    - Vim will automatically configure through the .vimrc file in the Home directory
    - Installation of color-scheme?
    - Installation of plugins?
- Deploy nvim?
- ideavim will also respect the .ideavimrc file automatically.

# TODO
- Deploy scripts (Windows, Linux) that configure related software according to these dotfiles.
- Add Zsh dotfile
- Add Tmux conf
