# Dotfiles

A collection of personal dotfiles with per-config deploy scripts. Each subdirectory holds one config (vim, tmux, agents, ...) and its own `deploy.sh` (Linux/macOS) and/or `deploy.ps1` (Windows).

## Deployment

The top-level `setup.sh` (Linux/macOS) and `setup.ps1` (Windows) discover every subdirectory containing a deploy script and run them. Pass config names as arguments for selective deployment.

```sh
./setup.sh              # deploy every config
./setup.sh vim agents   # deploy only the named configs
```

```powershell
.\setup.ps1              # deploy every config
.\setup.ps1 vim agents   # deploy only the named configs
```

## Vim
All vim related files are put in the folder [vim](vim).
### Configurations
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
### Plugins extra configurations
- [Ultrasnips](vim/.vim/Usnippets)

### Scripts development
Note that the Plugin manager is always installed to `$HOME/.vim/autoload` (which is in the default [runtimepath](https://thevaluable.dev/vim-runtime-guide-example/) of vim and added to nvim in init.vim).
#### Linux (Ubuntu) [vim/deploy.sh](vim/deploy.sh)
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
#### Windows [deploy.bat](deploy.bat)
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

## Tmux
All tmux related files are put in the folder [tmux](tmux).

### Configurations
- [.tmux.conf](tmux/.tmux.conf): vi-style copy mode, mouse support, 30k scrollback, vim-like selection bindings, and mouse drag/copy bindings.

### Scripts development
#### Linux (Ubuntu) [tmux/deploy.sh](tmux/deploy.sh)
- [x] Install tmux via apt if missing
- [x] Copy `.tmux.conf` to `$HOME/`

## Zsh
All zsh related files are put in the folder [zsh](zsh).

### Configurations
- [dotfiles.zsh](zsh/dotfiles.zsh): shell defaults, Atuin-backed history, `$HOME/.local/bin` PATH setup, prompt fallback, completion setup, phased Antidote loading, and tool-generated Atuin/Starship/zoxide initialization.
- [.zsh_plugins.txt](zsh/.zsh_plugins.txt): version-controlled Antidote plugin manifest grouped by load phase.
- [starship.toml](zsh/starship.toml): managed Starship config with repo status disabled.

### Scripts development
#### Linux (Ubuntu) [zsh/deploy.sh](zsh/deploy.sh)
- [x] Install zsh and git via apt if missing
- [x] Install or update Antidote at `$HOME/.antidote`
- [x] Install latest fzf, Starship, zoxide, and Atuin from official GitHub release binaries into `$HOME/.local/bin` if missing
- [x] Copy repo-owned `dotfiles.zsh`, `.zsh_plugins.txt`, and `starship.toml` to `$HOME/.config/dotfiles/zsh/`
- [x] Add or update a marked `$HOME/.zshenv` block that disables Ubuntu's global `compinit`
- [x] Add or update a marked source block in `$HOME/.zshrc`
- [x] Generate runtime `$HOME/.config/dotfiles/zsh/plugins.pre-compinit.zsh` and `plugins.post-compinit.zsh`
- [x] Set zsh as the login shell with `chsh`

## Agents
A global [AGENTS.md](https://developers.openai.com/codex/guides/agents-md) so AI coding agents (Codex, Claude Code, etc.) pick up shared instructions in any project. Files are in the folder [agents](agents).

### Configurations
- [AGENTS.md](agents/AGENTS.md): global agent guidelines. Codex reads it directly at `~/.codex/AGENTS.md`. Claude Code reads `~/.claude/CLAUDE.md`, so deployment writes a one-line stub there (`@~/.codex/AGENTS.md`) that imports the canonical file — keeping a single source of content on disk.

### Scripts development
Each deploy compares the target to its expected content:
- Match → no-op.
- Differs but the target's git blob hash exists as an object in this repo (i.e. it's a previously committed version) → overwrite silently. This is the common "source updated, redeploy" case.
- Differs and unknown → back up the target to `target.bak` then overwrite, so manual local edits are never lost without a copy.

#### Linux (Ubuntu) [agents/deploy.sh](agents/deploy.sh)
- [x] Deploy `AGENTS.md` to `~/.codex/AGENTS.md`
- [x] Deploy `@~/.codex/AGENTS.md` stub to `~/.claude/CLAUDE.md`
#### Windows [agents/deploy.ps1](agents/deploy.ps1)
- [x] Deploy `AGENTS.md` to `$HOME\.codex\AGENTS.md`
- [x] Deploy `@~/.codex/AGENTS.md` stub to `$HOME\.claude\CLAUDE.md`

# Trouble Shootings

## [coc.nvim] build/index.js not found, please install dependencies and compile coc.nvim by: npm ci

Occationally, the `coc.nvim` plugin will complain that the `build/index.js` is not found.
This is due to the plugin manager does NOT checkout `coc.nvim` to the `release` branch.
You can cd to the `coc.nvim` directory and checkout the `release` branch manually.
