# Vim Deployment Tasks

## Active Scope

- [x] Modernize Linux Neovim installation and provider setup.
- [x] Install Linux Neovim through the official prebuilt binary archive.
- [x] Promote uv to a core deploy category that always runs before selected configs.
- [x] Use a dedicated Neovim Python environment and make Neovim select it reliably.
- [x] Use uv, installed by the core uv component, to create/update the Neovim Python environment.
- [x] Resolve Node, npm, and Node-provider paths on Linux and Windows.
- [x] Fix Windows deployment caller-path bug and remove the hardcoded Python 3.12 DLL assumption.
- [x] Rework Windows deployment to create the same `dotfiles-providers.vim` provider file as Linux.
- [x] Consolidate Python provider settings in `dotfiles-providers.vim` instead of `.vimrc`.
- [x] Update Linux dependency handling for Node-backed plugins.
- [x] Review current plugins and record likely modern Neovim alternatives.
- [x] Implement yank-only OSC 52 clipboard behavior for Vim and Neovim without platform-specific fallbacks. Issue: https://github.com/huweiATgithub/dotfiles/issues/2
- [x] Update and test README deployment notes.
- [x] Guard repeatable installations and provider environment creation, and stop on checked deployment failures.
- [x] Add cross-platform `core`, ordered before `uv`, to own the user-local-bin PATH and activate it for the current top-level setup process.
- [x] Persist the Neovim editor policy through the active Bash/Zsh startup file on Linux and the user environment on Windows; on Unix, also persist `vim`, `vi`, and `v` aliases to Neovim, with Zsh independently enforcing the editor result and an ordered `nvim > vim > vi` command fallback.
- [x] Make `setup.sh` and `setup.ps1` the only supported public deployment entrypoints and reject direct component calls before probes or mutation. Issue: https://github.com/huweiATgithub/dotfiles/issues/3

## Current Decisions

- Vim and Neovim config files are repo-owned and may be overwritten by deployment. IdeaVim is retired; deployment neither installs nor deletes user-side remnants.
- Shell entrypoints remain user/tool-owned outside narrowly managed blocks. Core owns only its marked PATH blocks in `.bashrc` and `.zshenv`; Vim owns only its marked editor and command-alias block in the configured `.bashrc` or `.zshrc`, and both preserve content outside their markers.
- `setup.sh` and `setup.ps1` are the only supported public deployment entrypoints. Direct component invocation is rejected before probes or mutation. The error names the corresponding setup command.
- Only completed yanks copy to the system clipboard, and only through a proven OSC 52 path. Deletes, changes, and puts remain internal; the terminal owns system-clipboard paste.
- A full Lua migration is out of scope for this pass.
