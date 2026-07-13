# Dotfiles

A collection of personal dotfiles with internal per-config deploy scripts. Each subdirectory holds one config (uv, vim, tmux, agents, ...) and its own `deploy.sh` (Linux/macOS) and/or `deploy.ps1` (Windows).

## Deployment

The top-level `setup.sh` (Linux/macOS) and `setup.ps1` (Windows) are the only supported public deployment entrypoints. They discover every subdirectory containing a deploy script and run them. Pass config names as arguments for selective deployment.

Every run deploys its ordered core configs, `core` and then `uv`, before any selected configs. After `core` succeeds, setup activates the same core environment policy in the current deployment process so uv and every later deployer can resolve executables from the user-local binary directory. Core deploy scripts must exit quickly when their state is already current.

Component deploy scripts are internal implementation files. Direct invocation is rejected before tool probes, installation, network access, or configuration mutation, with an error naming the corresponding top-level setup command.

```sh
./setup.sh              # deploy every config
./setup.sh vim agents   # deploy core then uv, plus the named configs
```

```powershell
.\setup.ps1              # deploy every config
.\setup.ps1 vim agents   # deploy core then uv, plus the named configs
```

## Core

The [core](core) directory owns the shared user-local executable path: `$HOME/.local/bin` on Linux/macOS and `$HOME\.local\bin` on Windows.

On Linux/macOS, [core/deploy.sh](core/deploy.sh) deploys the sourceable PATH policy under `${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/core/` and maintains narrowly marked `dotfiles core` blocks in `$HOME/.bashrc` and `${ZDOTDIR:-$HOME}/.zshenv`. Content outside those markers remains user/tool-owned. On Windows, [core/deploy.ps1](core/deploy.ps1) adds the same directory to the user-scoped `Path` without editing PowerShell profiles.

Top-level setup activates this policy immediately for its own deployment process. Persistent PATH and editor changes do not alter an already-running interactive shell: start a new shell or reload its startup file after deployment. Existing Windows processes must likewise be restarted to read updated user environment values.

## Uv

The [uv](uv) directory installs Astral's uv package manager as a core tool. It is a core config because other deploy scripts can rely on it for Python tooling.

### Deployment

#### Linux/macOS [uv/deploy.sh](uv/deploy.sh)

The Linux/macOS deploy script exits immediately when `uv` is already available, otherwise installs uv into `$HOME/.local/bin` with the official standalone installer. It sets `UV_NO_MODIFY_PATH=1`, so the installer does not edit shell startup files.

#### Windows [uv/deploy.ps1](uv/deploy.ps1)

The Windows deploy script follows the same policy and installs `uv.exe` into `$HOME\.local\bin` with profile edits disabled.

## Vim

The [vim](vim) directory configures Vim, Neovim, and IdeaVim around shared Vim-compatible settings.

### Configurations

- [init.vim](vim/init.vim): Neovim entrypoint. It loads the Vim-compatible [.vimrc](vim/.vimrc).
- [.ideavimrc](vim/.ideavimrc): IdeaVim entrypoint. It loads the shared [.vimrc_common](vim/.vim/.vimrc_common).
- [.vimrc](vim/.vimrc): Vim entrypoint. It loads the shared [.vimrc_common](vim/.vim/.vimrc_common).
- [.vimrc_common](vim/.vim/.vimrc_common): shared Vim and IdeaVim settings. It loads [mswin.vim](vim/.vim/mswin.vim).
- [mswin.vim](vim/.vim/mswin.vim): Windows-style shortcuts.
- [Usnippets](vim/.vim/Usnippets): UltiSnips snippets and extra plugin configuration.
- [requirements-neovim.txt](vim/requirements-neovim.txt): Python packages installed into the dedicated Neovim provider environment.

### Deployment

The plugin manager is installed at `$HOME/.vim/autoload`, which is on Vim's default runtimepath and is added to Neovim by `init.vim`.

#### Linux (Ubuntu) [vim/deploy.sh](vim/deploy.sh)

The Linux deploy script installs Vim if missing, installs the official stable Neovim binary into `$XDG_DATA_HOME/dotfiles/nvim-linux-x86_64` when `nvim` is missing or older than 0.11.3, and symlinks it to `$HOME/.local/bin/nvim`.

After proving Neovim, deployment maintains a narrowly marked editor block at the end of the startup file for the configured shell named by `$SHELL`: `$HOME/.bashrc` for Bash or `${ZDOTDIR:-$HOME}/.zshrc` for Zsh. The block forces `EDITOR=nvim` whenever `nvim` resolves, falls back to `vim` only when Neovim is unavailable and `EDITOR` is empty, and preserves all content outside its markers. The same block unconditionally aliases `vim`, `vi`, and `v` to the escaped `nvim` command because deployment has already proven Neovim; the escape prevents an existing `nvim` alias from redirecting these mappings. Start a new shell or reload that startup file to apply the persisted editor policy.

Before copying configuration, deployment requires uv and resolves a complete Node/npm runtime from the active `PATH` or nvm. It then copies `.vimrc`, `.ideavimrc`, `.vim/`, and `init.vim` into their home/config locations, revalidates `vim-plug` with its saved HTTP ETag and downloads it only when upstream changes, uses uv to create or update a dedicated Neovim Python environment at `$XDG_DATA_HOME/dotfiles/nvim-python`, installs the Neovim Node provider with the selected npm, writes `$HOME/.vim/dotfiles-providers.vim`, and runs `nvim --headless +PlugInstall +qall`.

The generated provider file records the dedicated Python interpreter as `g:python3_host_prog`, writes the proven Node path as `g:coc_node_path`, prepends the proven Node directory to the editor process `PATH`, and points `g:node_host_prog` to the npm package's JavaScript host entrypoint. These paths remain authoritative when Neovim starts from an environment with a smaller `PATH`.

Vim/Neovim installation and provider environment/host creation are guarded. Python requirements are installed on every run, and plugin installation runs each time. Failed commands or missing required runtimes stop deployment.

#### Windows [vim/deploy.ps1](vim/deploy.ps1)

The Windows deploy script installs Vim, Neovim, and Node through Scoop only when they are missing. After proving Neovim, it sets `EDITOR=nvim` in its deployment process and persists `EDITOR=nvim` in the Windows user environment; newly started processes receive the persisted value. It resolves and proves uv from `PATH` or `$HOME\.local\bin`, after top-level setup has deployed the core uv component, creates the dedicated Python environment at `%LOCALAPPDATA%\dotfiles\nvim-python` only when its interpreter is missing, and reconciles [requirements-neovim.txt](vim/requirements-neovim.txt) on every run.

Deployment resolves and proves Node and its matching npm, derives the Node-provider JavaScript entrypoint from npm's global root, and installs the global `neovim` package only when that entrypoint is missing. It prepends the proven Node directory to the editor process `PATH` and writes `g:python3_host_prog`, `g:coc_node_path`, and `g:node_host_prog` to `$HOME\.vim\dotfiles-providers.vim`, with `g:node_host_prog` naming the JavaScript entrypoint.

Only when deployment finds a matching `python3*.dll` under Python's resolved `sys.base_prefix` does it add `pythonthreedll` and `pythonthreehome` settings for classic Vim. The script installs `vim-plug`, copies the Vim, IdeaVim, and Neovim configuration files into their Windows locations, and runs plugin installation. Guarded installations and environment creation reuse existing state; checked native-command failures and unresolved required commands stop deployment. Program installation may require elevation; [deploy_install_vim_nvim.ps1](vim/deploy_install_vim_nvim.ps1) remains an internal prerequisite installer helper, not a full deployment entrypoint.

### Modernization Candidates

The current plugin set stays Vim-compatible. If the Neovim config is split into a Neovim-first Lua config later, these are the main candidates to evaluate:

- `vim-plug` -> `lazy.nvim` or built-in `vim.pack` when targeting Neovim 0.12+.
- `coc.nvim` -> built-in LSP plus `nvim-lspconfig` and a completion plugin such as `blink.cmp`.
- `vim-airline` -> `lualine.nvim`.
- `preservim/nerdtree` -> `oil.nvim`, `mini.files`, `nvim-tree`, or `neo-tree`, depending on whether buffer-style editing or tree browsing is preferred.
- `luochen1990/rainbow` -> `rainbow-delimiters.nvim` with Tree-sitter parsers.
- `sirver/ultisnips` -> `LuaSnip` or native `vim.snippet`, after snippet compatibility is checked.
- Duplicate commenting plugins (`nerdcommenter` and `vim-commentary`) -> keep one, or replace with a Lua commenting plugin during Neovim migration.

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

- [dotfiles.zsh](zsh/dotfiles.zsh): shell defaults, a Neovim-first `EDITOR` policy and ordered `nvim > vim > vi` command aliases that consume the core-provided user-local-bin PATH, Atuin-backed history, prompt fallback, completion setup, phased Antidote loading, and tool-generated Atuin/Starship/zoxide initialization.
- [.zsh_plugins.txt](zsh/.zsh_plugins.txt): version-controlled Antidote plugin manifest grouped by load phase.
- [starship.toml](zsh/starship.toml): managed Starship config with repo status disabled.

### Deployment

#### Linux (Ubuntu) [zsh/deploy.sh](zsh/deploy.sh)

The Linux deploy script installs `zsh` and `git` if they are missing, installs or updates Antidote at `$HOME/.antidote`, and installs missing `fzf`, `starship`, `zoxide`, and `atuin` release binaries into `$HOME/.local/bin`.

Deployment copies the repo-owned Zsh files to `$HOME/.config/dotfiles/zsh/`, writes marked blocks in `$HOME/.zshenv` and `$HOME/.zshrc`, generates `plugins.pre-compinit.zsh` and `plugins.post-compinit.zsh` from the phased Antidote manifest, and sets Zsh as the login shell with `chsh`.

The core component supplies `$HOME/.local/bin` through `.zshenv` before the repo-managed Zsh config loads. Zsh independently forces `EDITOR=nvim` whenever `nvim` is available; only when Neovim is unavailable does it preserve a non-empty inherited editor or default an empty value to `vim`. It separately selects the first available external command in `nvim`, `vim`, `vi` order, aliases lower-priority editor names to that selection, and maps `v` to it.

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

# Troubleshooting

## Plugin Installation

The Vim deployment component expects network access for Neovim, `vim-plug`, plugin downloads, Python packages, and the Neovim Node provider. It also expects Node and npm to be available, normally from nvm. If `coc.nvim` reports missing build artifacts after deployment, rerun `./setup.sh vim`; if it still fails, inspect `$HOME/.vim/plugged/coc.nvim` and run `npm install` there.
