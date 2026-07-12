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
- [x] Create a GitHub issue for clipboard behavior; do not solve clipboard in this pass. Issue: https://github.com/huweiATgithub/dotfiles/issues/2
- [x] Update and test README deployment notes.
- [x] Guard repeatable installations and provider environment creation, and stop on checked deployment failures.
- [x] Add cross-platform `core`, ordered before `uv`, to own the user-local-bin PATH and activate it for the current canonical setup process.
- [x] Persist the Neovim editor policy through the active Bash/Zsh startup file on Linux and the user environment on Windows; on Unix, also persist `vim`, `vi`, and `v` aliases to Neovim, with Zsh independently enforcing the editor result and an ordered `nvim > vim > vi` command fallback.
- [x] Document the new-shell requirement and defer direct component-call enforcement to issue #3: https://github.com/huweiATgithub/dotfiles/issues/3

## Current Decisions

- Vim, Neovim, and IdeaVim config files are repo-owned and may be overwritten by deployment.
- Shell entrypoints remain user/tool-owned outside narrowly managed blocks. Core owns only its marked PATH blocks in `.bashrc` and `.zshenv`; Vim owns only its marked editor and command-alias block in the configured `.bashrc` or `.zshrc`, and both preserve content outside their markers.
- `setup.sh` and `setup.ps1` are the canonical deployment entrypoints. Direct component invocation remains technically possible until issue #3 is implemented.
- Clipboard support is deferred to a later session.
- A full Lua migration is out of scope for this pass.
