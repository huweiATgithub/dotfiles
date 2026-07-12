# Unix Editor Command Aliases Design

## Purpose

Make Unix shells consistently prefer available editors in the order `nvim`, `vim`, then `vi`, while allowing both Vim deployment and Zsh deployment to establish the requested command aliases.

## Scope

- Extend the existing Vim-managed Bash/Zsh startup block with aliases after Vim deployment has proven Neovim.
- Add independent ordered alias selection to the repo-managed Zsh configuration.
- Preserve the existing `EDITOR` policy and managed-block safety guarantees.
- Update focused tests and the deployment documentation that describes these shell behaviors.

## Non-goals

- Do not change `vim/deploy.ps1` or any other Windows behavior.
- Do not create executable wrappers or symlinks for `vim`, `vi`, or `v`.
- Do not add support for shells other than the Bash and Zsh targets already parsed from `$SHELL` by `vim/deploy.sh`.
- Do not change the current `EDITOR` selection or fallback behavior.

## Alias Policy

Zsh selects the highest-priority external editor available on `PATH`. Existing aliases must not count as executable availability.

| Highest available editor | Aliases defined |
| --- | --- |
| `nvim` | `vim=\nvim`, `vi=\nvim`, `v=\nvim` |
| `vim` | `vi=\vim`, `v=\vim` |
| `vi` | `v=\vi` |
| none | none |

Only lower-priority editor names are replaced, and `v` always names the selected editor. The leading backslash suppresses alias expansion on the selected command word, so these mappings dispatch the external executable even when the user already has an alias on `nvim`, `vim`, or `vi`. The selected editor's own alias, if any, remains untouched for direct use.

## Vim Deployment

`vim/deploy.sh` keeps its existing `$SHELL` parsing:

- Bash targets `$HOME/.bashrc`.
- Zsh targets `${ZDOTDIR:-$HOME}/.zshrc`.
- An unset or unsupported shell remains an error.

After `ensure_nvim` proves a sufficiently new Neovim executable, the existing `dotfiles nvim editor` block also writes these unconditional aliases:

```sh
# Escape nvim so an existing alias cannot redirect these mappings.
alias vim='\nvim'
alias vi='\nvim'
alias v='\nvim'
```

No additional availability selection is needed in this block because Vim deployment has already established Neovim. If Neovim is later removed manually without redeployment, these aliases can point to a missing command; that is the accepted consequence of the unconditional deployment policy.

The existing marker validation, backup, temporary-file commit, end-of-file placement, and idempotence behavior remain unchanged.

## Zsh Deployment

`zsh/dotfiles.zsh` performs ordered executable lookup when it is sourced. It must use Zsh executable-command state rather than `command -v` results that could be satisfied by an existing alias, and it must use escaped command words in the resulting aliases so a selected-name alias cannot redirect dispatch. An adjacent comment explains the escape.

It defines exactly the aliases in the policy table. This allows standalone Zsh deployment to select `vim` or `vi` when Neovim has not been deployed, while producing the same Neovim mappings as Vim deployment when `nvim` exists.

`zsh/deploy.sh` needs no separate alias algorithm: it already deploys `zsh/dotfiles.zsh` and sources that managed file from `.zshrc`.

## Interaction and Ordering

When both Vim and Zsh are deployed, both startup surfaces may define the Neovim aliases. Because Vim deployment proves `nvim` and Zsh selects `nvim` when it exists, their final mappings are identical regardless of component deployment order.

When only Zsh is deployed, its runtime lookup provides the `nvim > vim > vi` fallback behavior. When only Vim is deployed, its `$SHELL`-selected startup block provides the unconditional Neovim aliases.

## Error Handling and State Safety

- Alias selection itself has no error state; if Zsh finds no supported executable, it defines no aliases.
- Unsupported `$SHELL` values continue to stop Vim deployment before RC mutation.
- Malformed or symlinked Vim-managed RC targets continue to fail without replacement.
- Content outside the existing Vim-managed markers remains untouched.

## Test Strategy

Follow red-green TDD by extending tests before production configuration:

- Zsh tests cover all four availability rows and prove pre-existing aliases neither satisfy executable selection nor redirect dispatch through the selected command name.
- Zsh tests verify the resulting aliases dispatch to the selected executable.
- Vim deployment tests verify both Bash and Zsh managed blocks dispatch `vim`, `vi`, and `v` to Neovim.
- Existing Vim managed-block tests continue to cover idempotence, marker rejection, backup behavior, atomic failure, and `$SHELL` rejection.
- Shell syntax checks and the complete Linux test suite run after the focused tests pass.

## Documentation

Update the Vim and Zsh deployment descriptions in `README.md` and the relevant current decision in `vim/DEPLOYMENT_TASKS.md`. Documentation must distinguish Vim's unconditional post-install aliases from Zsh's ordered runtime fallback.

## Completion Criteria

- Vim deployment persists the three Neovim aliases in the RC file selected by `$SHELL`.
- Zsh implements the exact priority table using executable availability.
- Existing `EDITOR` and Windows behavior remain unchanged.
- Focused and full Linux verification pass with a clean diff check.
