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

The [vim](vim) directory configures Vim, Neovim, and IdeaVim around shared Vim-compatible settings.

### Configurations

- [init.vim](vim/init.vim): Neovim entrypoint. It loads the Vim-compatible [.vimrc](vim/.vimrc).
- [.ideavimrc](vim/.ideavimrc): IdeaVim entrypoint. It loads the shared [.vimrc_common](vim/.vim/.vimrc_common).
- [.vimrc](vim/.vimrc): Vim entrypoint. It loads the shared [.vimrc_common](vim/.vim/.vimrc_common).
- [.vimrc_common](vim/.vim/.vimrc_common): shared Vim and IdeaVim settings. It loads [mswin.vim](vim/.vim/mswin.vim).
- [mswin.vim](vim/.vim/mswin.vim): Windows-style shortcuts.
- [Usnippets](vim/.vim/Usnippets): UltiSnips snippets and extra plugin configuration.

### Deployment

The plugin manager is installed at `$HOME/.vim/autoload`, which is on Vim's default [runtimepath](https://thevaluable.dev/vim-runtime-guide-example/) and is added to Neovim by `init.vim`.

#### Linux (Ubuntu) [vim/deploy.sh](vim/deploy.sh)

The Linux deploy script installs Vim and Neovim if they are missing, copies `.vimrc`, `.ideavimrc`, `.vim/`, and `init.vim` into their home/config locations, installs `vim-plug`, and runs `nvim --headless +PlugInstall +qall`.

#### Windows [vim/deploy.ps1](vim/deploy.ps1)

The Windows deploy script installs Vim and Neovim through Scoop if needed, installs `vim-plug`, copies the Vim, IdeaVim, and Neovim configuration files into their Windows locations, prepares a `vim` micromamba environment with `pynvim` when micromamba is available, and runs plugin installation. Program installation may require elevation; [deploy_install_vim_nvim.ps1](vim/deploy_install_vim_nvim.ps1) remains available for manual elevated installs.

## Tmux

The [tmux](tmux) directory configures tmux and deploys the config to the home directory.

### Configurations

- [.tmux.conf](tmux/.tmux.conf): vi-style copy mode, mouse support, 30k scrollback, vim-like selection bindings, and mouse drag/copy bindings.

### Deployment

#### Linux (Ubuntu) [tmux/deploy.sh](tmux/deploy.sh)

The Linux deploy script installs tmux through apt if it is missing and copies `.tmux.conf` to `$HOME/.tmux.conf`.

## Zsh

The [zsh](zsh) directory manages a Zsh login-shell setup with Antidote plugins and locally installed prompt/navigation tools.

### Configurations

- [dotfiles.zsh](zsh/dotfiles.zsh): shell defaults, Atuin-backed history, `$HOME/.local/bin` PATH setup, prompt fallback, completion setup, phased Antidote loading, and tool-generated Atuin/Starship/zoxide initialization.
- [.zsh_plugins.txt](zsh/.zsh_plugins.txt): version-controlled Antidote plugin manifest grouped by load phase.
- [starship.toml](zsh/starship.toml): managed Starship config with repo status disabled.

### Deployment

#### Linux (Ubuntu) [zsh/deploy.sh](zsh/deploy.sh)

The Linux deploy script installs `zsh` and `git` if they are missing, installs or updates Antidote at `$HOME/.antidote`, and installs missing `fzf`, `starship`, `zoxide`, and `atuin` release binaries into `$HOME/.local/bin`.

Deployment copies the repo-owned Zsh files to `$HOME/.config/dotfiles/zsh/`, writes marked blocks in `$HOME/.zshenv` and `$HOME/.zshrc`, generates `plugins.pre-compinit.zsh` and `plugins.post-compinit.zsh` from the phased Antidote manifest, and sets Zsh as the login shell with `chsh`.

## Agents
A global [AGENTS.md](https://developers.openai.com/codex/guides/agents-md) so AI coding agents (Codex, Claude Code, etc.) pick up shared instructions in any project. Files are in the folder [agents](agents).

### Configurations

- [AGENTS.md](agents/AGENTS.md): global agent guidelines. Codex reads it directly at `~/.codex/AGENTS.md`. Claude Code reads `~/.claude/CLAUDE.md`, so deployment writes a one-line stub there (`@~/.codex/AGENTS.md`) that imports the canonical file and keeps a single source of content on disk.

### Deployment

Each deploy compares the target to its expected content:

- Match: no-op.
- Differs but the target's git blob hash exists as an object in this repo, meaning it is a previously committed version: overwrite silently. This is the common "source updated, redeploy" case.
- Differs and unknown: back up the target to `target.bak` then overwrite, so manual local edits are never lost without a copy.

#### Linux (Ubuntu) [agents/deploy.sh](agents/deploy.sh)

The Linux deploy script deploys `AGENTS.md` to `~/.codex/AGENTS.md` and writes the Claude Code import stub to `~/.claude/CLAUDE.md`.

#### Windows [agents/deploy.ps1](agents/deploy.ps1)

The Windows deploy script deploys `AGENTS.md` to `$HOME\.codex\AGENTS.md` and writes the Claude Code import stub to `$HOME\.claude\CLAUDE.md`.

# Trouble Shootings

## [coc.nvim] build/index.js not found, please install dependencies and compile coc.nvim by: npm ci

Occationally, the `coc.nvim` plugin will complain that the `build/index.js` is not found.
This is due to the plugin manager does NOT checkout `coc.nvim` to the `release` branch.
You can cd to the `coc.nvim` directory and checkout the `release` branch manually.
