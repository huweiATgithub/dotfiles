# Dotfiles

A collection of personal dotfiles with internal per-config deploy scripts. Each subdirectory holds one config (core, zsh, vim, orca, agents, ...) and its own `deploy.sh` (Linux/macOS) and/or `deploy.ps1` (Windows).

## Deployment

The top-level `setup.sh` (Linux/macOS) and `setup.ps1` (Windows) are the only supported public deployment entrypoints. They discover every subdirectory containing a deploy script and run them. Pass config names as arguments for selective deployment.

Every invocation deploys `core` once before any other configs. A full Unix invocation deploys `zsh` next, then the remaining discovered components in discovery order. A selective Unix invocation preserves the requested order after `core`. `./setup.sh orca` deploys only `core` and `orca`.

After `core` succeeds, setup activates the same Core environment policy in the current deployment process so every later deployer can resolve executables from the user-local binary directory.

Component deploy scripts are internal implementation files. Direct invocation is rejected before tool probes, installation, network access, or configuration mutation, with an error naming the corresponding top-level setup command.

```sh
./setup.sh              # deploy every config
./setup.sh vim agents   # deploy core, plus the named configs
```

```powershell
.\setup.ps1              # deploy every config
.\setup.ps1 vim agents   # deploy core, plus the named configs
```

在 Linux/macOS 上运行 `./setup.sh skills`，通过已安装的 `skills` CLI 将 [skills/](skills/) 下的个人 Skill 安装到 Codex 用户目录 `~/.agents/skills/`。新增或修改 `skills/<name>/SKILL.md` 后重新运行即可。全量部署也包含此步骤。

[check-git-outpost-before-pr-review-ci-push-or-sync](skills/check-git-outpost-before-pr-review-ci-push-or-sync/SKILL.md) 仅在明确要求使用 Git Outpost，或当前操作依赖 outpost 与源仓库的关系时加载 `$using-git-outpost`。请先安装 `gop`。如需安装上游 Skill，运行 `skills add OptimalCNC/git-outpost --skill using-git-outpost --agent codex --global --yes --copy`。

单独调用 [`$handoff-to-orca`](skills/handoff-to-orca/SKILL.md) 即可从当前对话提取任务，准备 Git Outpost 和 Orca 工作区，并按 `$handoff` 的约定将交接全文填入 Codex Chat，供用户审阅后发送。自动填入草稿需要 WSL 能访问已配对的 Windows Orca 桌面，否则在当前对话中提供 Prompt。

## Core

The [core](core) directory is the single foundational component. It owns the shared user-local executable path: `$HOME/.local/bin` on Linux/macOS and `$HOME\.local\bin` on Windows. Core owns the common tools `jaq`, `uv`, and `pixi`.

For each tool, a working application from `PATH` or the Core-owned directory is proven with its version command and reused immediately without a network or update check. A missing or unusable tool is installed from its upstream latest stable release into the Core-owned directory: jaq through its GitHub latest-release asset, uv through Astral's official standalone installer, and Pixi through its official shell installer on Linux/macOS or latest-release ZIP on Windows. Core disables upstream PATH/profile edits because it owns that policy.

Pixi's executable destination is independent from its runtime-state home. Core does not set or relocate `PIXI_HOME`.

On Linux/macOS, [core/deploy.sh](core/deploy.sh) deploys the sourceable PATH policy under `${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/core/` and maintains narrowly marked `dotfiles core` blocks in `$HOME/.bashrc` and `${ZDOTDIR:-$HOME}/.zshenv`. Setup detects WSL once and installs the `win` shell function in the selected shell's `.bashrc` or `.zshrc`: Zsh when deploying Zsh, otherwise the configured `$SHELL`. Shell startup only defines the function. Run `win` when Windows programs are needed; it reads Windows CMD's combined system and user PATH and appends missing entries after the existing PATH. It also detects and exports `WSL_DISTRO_NAME` when missing so Windows editor launchers can use their WSL connection. The result applies to the current shell and its children, and repeated invocation adds no identical entries. Content outside managed markers remains user/tool-owned. On Windows, [core/deploy.ps1](core/deploy.ps1) adds the same directory to the user-scoped `Path` without editing PowerShell profiles.

WSL's own PATH inheritance is configured separately. To start shells launched through `wsl.exe` with Linux-only paths, set `appendWindowsPath=false` under `[interop]` in `/etc/wsl.conf` and restart the distribution when convenient. The `win` function preserves paths inherited from its parent process.

Top-level setup activates Core's user-local executable PATH immediately for its own deployment process. Persistent PATH and editor changes do not alter an already-running interactive shell: start a new shell or reload its startup file after deployment. Existing Windows processes must likewise be restarted to read updated user environment values.

## Vim

The [vim](vim) directory configures Vim and Neovim around shared Vim-compatible settings.

### Configurations

- [init.vim](vim/init.vim): Neovim entrypoint. It loads the Vim-compatible [.vimrc](vim/.vimrc).
- [.vimrc](vim/.vimrc): Vim entrypoint. It loads the shared [.vimrc_common](vim/.vim/.vimrc_common).
- [.vimrc_common](vim/.vim/.vimrc_common): settings shared by Vim and Neovim. It loads [mswin.vim](vim/.vim/mswin.vim).
- [clipboard.vim](vim/.vim/clipboard.vim): yank-only OSC 52 system-clipboard integration for terminal Vim and Neovim.
- [mswin.vim](vim/.vim/mswin.vim): Windows-style shortcuts.
- [Usnippets](vim/.vim/Usnippets): UltiSnips snippets and extra plugin configuration.
- [requirements-neovim.txt](vim/requirements-neovim.txt): Python packages installed into the dedicated Neovim provider environment.

### Deployment

The plugin manager is installed at `$HOME/.vim/autoload`, which is on Vim's default runtimepath and is added to Neovim by `init.vim`.

The `clipboard` option remains empty, so deletes, changes, and puts retain Vim's internal register behavior. Completed yanks additionally copy to the system clipboard only when OSC 52 is proven: Neovim uses its native OSC 52 writer directly after terminal capability detection, while classic Vim performs one local `tput -x Ms` terminfo probe during startup. Automatic yanks do not discover or invoke platform clipboard tools. Ctrl+V is not mapped by the repo; the terminal emulator owns native system-clipboard paste, and Ctrl+Q remains available for blockwise Visual mode.

#### Linux (Ubuntu) [vim/deploy.sh](vim/deploy.sh)

The Linux deploy script installs Vim if missing, installs the official stable Neovim binary into `$XDG_DATA_HOME/dotfiles/nvim-linux-x86_64` when `nvim` is missing or older than 0.11.3, and symlinks it to `$HOME/.local/bin/nvim`.

After proving Neovim, deployment maintains a narrowly marked editor block at the end of the startup file for the configured shell named by `$SHELL`: `$HOME/.bashrc` for Bash or `${ZDOTDIR:-$HOME}/.zshrc` for Zsh. The block forces `EDITOR=nvim` whenever `nvim` resolves, falls back to `vim` only when Neovim is unavailable and `EDITOR` is empty, and preserves all content outside its markers. The same block unconditionally aliases `vim`, `vi`, and `v` to the escaped `nvim` command because deployment has already proven Neovim; the escape prevents an existing `nvim` alias from redirecting these mappings. Start a new shell or reload that startup file to apply the persisted editor policy.

Before copying configuration, deployment requires uv and resolves a complete Node/npm runtime from the active `PATH` or nvm. It then copies `.vimrc`, `.vim/`, and `init.vim` into their home/config locations, revalidates `vim-plug` with its saved HTTP ETag and downloads it only when upstream changes, uses uv to create or update a dedicated Neovim Python environment at `$XDG_DATA_HOME/dotfiles/nvim-python`, installs the Neovim Node provider with the selected npm, writes `$HOME/.vim/dotfiles-providers.vim`, and runs `nvim --headless +PlugInstall +qall`.

The generated provider file records the dedicated Python interpreter as `g:python3_host_prog`, writes the proven Node path as `g:coc_node_path`, prepends the proven Node directory to the editor process `PATH`, and points `g:node_host_prog` to the npm package's JavaScript host entrypoint. These paths remain authoritative when Neovim starts from an environment with a smaller `PATH`.

Vim/Neovim installation and provider environment/host creation are guarded. Python requirements are installed on every run, and plugin installation runs each time. Failed commands or missing required runtimes stop deployment.

#### Windows [vim/deploy.ps1](vim/deploy.ps1)

The Windows deploy script installs Vim, Neovim, and Node through Scoop only when they are missing. After proving Neovim, it sets `EDITOR=nvim` in its deployment process and persists `EDITOR=nvim` in the Windows user environment; newly started processes receive the persisted value. It resolves and proves uv from `PATH` or `$HOME\.local\bin`, after Core has established a proven uv command, creates the dedicated Python environment at `%LOCALAPPDATA%\dotfiles\nvim-python` only when its interpreter is missing, and reconciles [requirements-neovim.txt](vim/requirements-neovim.txt) on every run.

Deployment resolves and proves Node and its matching npm, derives the Node-provider JavaScript entrypoint from npm's global root, and installs the global `neovim` package only when that entrypoint is missing. It prepends the proven Node directory to the editor process `PATH` and writes `g:python3_host_prog`, `g:coc_node_path`, and `g:node_host_prog` to `$HOME\.vim\dotfiles-providers.vim`, with `g:node_host_prog` naming the JavaScript entrypoint.

Only when deployment finds a matching `python3*.dll` under Python's resolved `sys.base_prefix` does it add `pythonthreedll` and `pythonthreehome` settings for classic Vim. The script installs `vim-plug`, copies the Vim and Neovim configuration files into their Windows locations, and runs plugin installation. Guarded installations and environment creation reuse existing state; checked native-command failures and unresolved required commands stop deployment. Program installation may require elevation; [deploy_install_vim_nvim.ps1](vim/deploy_install_vim_nvim.ps1) remains an internal prerequisite installer helper, not a full deployment entrypoint.

### Modernization Candidates

The current plugin set stays Vim-compatible. If the Neovim config is split into a Neovim-first Lua config later, these are the main candidates to evaluate:

- `vim-plug` -> `lazy.nvim` or built-in `vim.pack` when targeting Neovim 0.12+.
- `coc.nvim` -> built-in LSP plus `nvim-lspconfig` and a completion plugin such as `blink.cmp`.
- `vim-airline` -> `lualine.nvim`.
- `preservim/nerdtree` -> `oil.nvim`, `mini.files`, `nvim-tree`, or `neo-tree`, depending on whether buffer-style editing or tree browsing is preferred.
- `luochen1990/rainbow` -> `rainbow-delimiters.nvim` with Tree-sitter parsers.
- `sirver/ultisnips` -> `LuaSnip` or native `vim.snippet`, after snippet compatibility is checked.
- Duplicate commenting plugins (`nerdcommenter` and `vim-commentary`) -> keep one, or replace with a Lua commenting plugin during Neovim migration.

## Orca

Use [Orca](orca) with a shared WSL2 Remote Server. Pair each desktop with that server to access its sessions. Each desktop reads its own shortcuts and terminal preferences.

### Configurations

- [keybindings.json](orca/keybindings.json) defines the tab, split and navigation keys. The deployers merge them into the active platform in `~/.orca/keybindings.json`, preserve other actions and platforms, and back up changed files.
- [or.zsh](orca/or.zsh) defines `or` for the current directory. It uses the local Orca runtime in WSL even when the shell inherits a remote target.

### Deployment

#### WSL/Linux/macOS [deploy.sh](orca/deploy.sh) and Windows [deploy.ps1](orca/deploy.ps1)

In WSL, run `./setup.sh orca` to install `or` in Zsh and update `%USERPROFILE%\.orca\keybindings.json` on the Windows host. If Windows interop is unavailable, setup installs `or` and prints a warning. In that case and on other Windows computers, run `.\setup.ps1 orca` on the desktop. On native Linux and macOS, `./setup.sh orca` installs both components locally.

If Orca is already open, go to **Settings → Keyboard shortcuts** and select **Reload from disk** from the menu next to **Edit file in Orca**. In each desktop profile choose **Settings → Terminal → Scrollback rows → Custom** and enter `30000`. Keep the Orca-first shortcut policy. Setup leaves desktop profile preferences unchanged.

The Unix deployer backs up `${ZDOTDIR:-$HOME}/.zshrc` when replacing the old Herdr block or appending the first Orca block. Duplicate or mismatched markers stop deployment. Start a new Zsh session to use `or`. It needs the Orca CLI (`orca-ide` on Linux) and starts an unavailable WSL service via `systemctl --user start orca-serve.service`. For the project-local agent skill run `orca-ide skills install --local --agent universal --skill orca-cli`.

### Migration from Herdr and tmux

`or` registers the current directory and requests a focused terminal. It replaces dots in the directory name with underscores. An existing local path or matching normalized workspace name stops creation. A Git root with a `.git` directory becomes a Git project. Subdirectories, ordinary folders and linked checkouts use folder mode so the terminal starts in the requested directory without creating a checkout or revealing sibling worktrees. On a headless server the terminal may open in the background. Use Ctrl+K on the paired desktop to find it by name.

| Previous behavior | Orca on Windows/Linux |
| --- | --- |
| `Alt+←/→` or `prefix+p/n` | `Alt+←/→` switches tabs across types. The editor and browser can use these keys for local navigation. |
| `Ctrl+Alt+←/→` | Move the tab left or right. Workspace history uses `Ctrl+Alt+-/=`. Bot Back uses `Alt+Shift+←`. |
| `prefix+\|` | `Ctrl+Shift+\` or `Ctrl+Shift+D` splits to the right. |
| `prefix+,` | `Ctrl+Shift+,` renames the tab. |
| `prefix+d` | Disconnect the client to leave the remote session running. Closing a terminal tab can end its shell. |
| Drag selection and vi Copy Mode | Select with the mouse and copy with `Ctrl+Shift+C`. Herdr's vi motions and copy-mode keys have no direct mapping. |
| 20,000,000 bytes of history | Use 30,000 terminal rows per pane, matching the former tmux limit. |
| Pane history | Reconnect to live Orca terminals. Older Herdr sessions and pane history stay in Herdr. |

## Zsh

The [zsh](zsh) directory manages a Zsh login-shell setup with Antidote plugins and locally installed prompt/navigation tools.

### Configurations

- [dotfiles.zsh](zsh/dotfiles.zsh): shell defaults, a Neovim-first `EDITOR` policy and ordered `nvim > vim > vi` command aliases that consume the core-provided user-local-bin PATH, Atuin-backed history, prompt fallback, completion setup, phased Antidote loading, and tool-generated Atuin/Starship/zoxide initialization.
- [codex-key.zsh](zsh/codex-key.zsh) defines `codex-key` to edit and select local API keys. Run `codex-key --help` for the Codex provider configuration.
- [.zsh_plugins.txt](zsh/.zsh_plugins.txt): version-controlled Antidote plugin manifest grouped by load phase.
- [starship.toml](zsh/starship.toml): managed Starship config with repo status disabled.

### Deployment

#### Linux (Ubuntu) [zsh/deploy.sh](zsh/deploy.sh)

The Linux deploy script installs `zsh` and `git` if they are missing, installs or updates Antidote at `$HOME/.antidote`, and installs missing `fzf`, `starship`, `zoxide`, and `atuin` release binaries into `$HOME/.local/bin`.

Deployment copies the repo-owned Zsh files to `$HOME/.config/dotfiles/zsh/`, writes marked blocks in `$HOME/.zshenv` and `$HOME/.zshrc`, generates `plugins.pre-compinit.zsh` and `plugins.post-compinit.zsh` from the phased Antidote manifest, and sets Zsh as the login shell with `chsh`.

The core component supplies `$HOME/.local/bin` through `.zshenv` before the repo-managed Zsh config loads. Zsh independently forces `EDITOR=nvim` whenever `nvim` is available; only when Neovim is unavailable does it preserve a non-empty inherited editor or default an empty value to `vim`. It separately selects the first available external command in `nvim`, `vim`, `vi` order, aliases lower-priority editor names to that selection, and maps `v` to it.

## Agents
Shared guidance and agent-specific configuration so AI coding agents (Codex, Claude Code, etc.) use the same managed defaults in any project. Files are in the folder [agents](agents).

### Configurations

- [AGENTS.md](agents/AGENTS.md): global agent guidelines. Codex reads it directly at `~/.codex/AGENTS.md`. Claude Code reads `~/.claude/CLAUDE.md`, so deployment writes a one-line stub there (`@~/.codex/AGENTS.md`) that imports the canonical file and keeps a single source of content on disk.
- [gh-cli.rules](agents/codex/rules/gh-cli.rules): Codex command policy that requires approval for direct GitHub CLI operations, including commands covered by narrower allow rules.

### Deployment

Each deploy compares the target to its expected content:

- Match: no-op.
- Differs but the target's git blob hash exists as an object in this repo, meaning it is a previously committed version: overwrite silently. This is the common "source updated, redeploy" case.
- Differs and unknown: back up the target to `target.bak` then overwrite, so manual local edits are never lost without a copy.

#### Linux (Ubuntu) [agents/deploy.sh](agents/deploy.sh)

The Linux deploy script deploys `AGENTS.md` to `~/.codex/AGENTS.md`, deploys `gh-cli.rules` to `~/.codex/rules/gh-cli.rules`, and writes the Claude Code import stub to `~/.claude/CLAUDE.md`.

#### Windows [agents/deploy.ps1](agents/deploy.ps1)

The Windows deploy script deploys `AGENTS.md` to `$HOME\.codex\AGENTS.md`, deploys `gh-cli.rules` to `$HOME\.codex\rules\gh-cli.rules`, and writes the Claude Code import stub to `$HOME\.claude\CLAUDE.md`.

Restart Codex after deploying Agents so it reloads command rules.

# Troubleshooting

## Plugin Installation

The Vim deployment component expects network access for Neovim, `vim-plug`, plugin downloads, Python packages, and the Neovim Node provider. It also expects Node and npm to be available, normally from nvm. If `coc.nvim` reports missing build artifacts after deployment, rerun `./setup.sh vim`; if it still fails, inspect `$HOME/.vim/plugged/coc.nvim` and run `npm install` there.
