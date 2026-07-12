# Command-Line and Vim Insert Keybindings Design

## Purpose

Make line-boundary shortcuts consistent between interactive Zsh and terminal Vim/Neovim, and make Ctrl+J insert a newline in Vim/Neovim Insert mode.

## Scope

- Add explicit Ctrl+A and Ctrl+E bindings to the repo-managed interactive Zsh configuration.
- Add Ctrl+A, Ctrl+E, and Ctrl+J bindings to terminal Vim/Neovim Insert mode.
- Add focused regression tests for both configuration surfaces.

## Non-goals

- Do not switch Zsh wholesale from vi bindings to Emacs bindings.
- Do not change Zsh vi command mode or any Zsh shortcut other than Ctrl+A and Ctrl+E.
- Do not change Vim/Neovim Normal mode or `:` command-line mode.
- Do not change IdeaVim configuration or handlers.
- Do not change Enter's existing CoC-aware mapping.

## Binding Contract

| Environment | Mode | Key | Result |
| --- | --- | --- | --- |
| Zsh | `viins` and `emacs` | Ctrl+A | Move to the beginning of the edit buffer |
| Zsh | `viins` and `emacs` | Ctrl+E | Move to the end of the edit buffer |
| Vim/Neovim | Insert | Ctrl+A | Move to the absolute beginning of the current line |
| Vim/Neovim | Insert | Ctrl+E | Move to the end of the current line |
| Vim/Neovim | Insert | Ctrl+J | Insert a newline |

## Zsh Configuration

`zsh/dotfiles.zsh` defines Ctrl+A as `beginning-of-line` and Ctrl+E as `end-of-line` in both standard insertion keymaps. Binding both `viins` and `emacs` makes the two shortcuts stable if the active main keymap changes while leaving every other key on its existing map.

The bindings belong after plugin and tool initialization so the repo's final interactive behavior is authoritative. They run only in interactive shells; sourcing the managed file from a non-interactive process must not initialize or mutate ZLE keymaps.

Ctrl+J remains unchanged in Zsh, where it already accepts the command line.

## Vim and Neovim Configuration

`vim/.vimrc` owns these terminal-editor mappings because both Vim and Neovim load it, while IdeaVim sources only `vim/.vim/.vimrc_common`. Keeping the new mappings in `vim/.vimrc` therefore enforces the terminal-only scope.

Insert-mode Ctrl+A and Ctrl+E use non-recursive mappings to Vim's native beginning and end motions. Insert-mode Ctrl+J replaces the existing Down mapping with a non-recursive newline mapping. Because the mapping is non-recursive, Ctrl+J inserts a newline even when the CoC completion menu is visible; Enter retains its existing completion-confirmation behavior.

The existing Insert-mode Ctrl+H, Ctrl+K, and Ctrl+L movement mappings remain unchanged.

## Error Handling and Compatibility

- The Zsh bindings target standard built-in keymaps and widgets; no plugin or external command is required.
- The Vim mappings use built-in keys and work in both Vim and Neovim on Unix and Windows terminal deployments.
- Vim's original Insert-mode Ctrl+A and Ctrl+E functions are intentionally replaced. Normal-mode Ctrl+A and Ctrl+E retain their existing functions.
- No deployment script changes are needed because the existing Zsh and Vim deployers already copy the edited managed configuration files.

## Test Strategy

Follow red-green TDD by adding focused assertions before changing the managed configurations:

- Extend the Zsh test surface to source the managed configuration interactively and verify Ctrl+A/Ctrl+E resolve to the expected widgets in both `viins` and `emacs`.
- Add a focused terminal Vim/Neovim keymap test that verifies the three Insert-mode mappings and confirms the IdeaVim configuration surfaces do not acquire them.
- Run Zsh and Vim syntax checks, the focused tests, and the existing relevant deployment suites.
- Run `git diff --check` after implementation.

## Completion Criteria

- Ctrl+A and Ctrl+E move to line boundaries at an interactive Zsh prompt without changing the rest of the active editing style.
- Ctrl+A, Ctrl+E, and Ctrl+J implement the approved Insert-mode behavior in terminal Vim and Neovim.
- Normal mode, Vim command-line mode, Zsh Ctrl+J, Enter's CoC behavior, and IdeaVim remain unchanged.
- Focused and relevant regression tests pass.
