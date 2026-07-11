# Core Environment and Neovim Editor Deployment Design

## Purpose

Make every canonical dotfiles deployment establish the shared user-local executable path before deploying tools, and make Neovim the authoritative `EDITOR` whenever Neovim is installed. The result must be independent of whether Vim or Zsh is selected first and must behave consistently on Linux and Windows.

## Scope

- Add a cross-platform `core` component that always runs before `uv` and selected components through `setup.sh` and `setup.ps1`.
- Give `core` sole ownership of persistent `$HOME/.local/bin` PATH setup on Linux and `$HOME\.local\bin` user-PATH setup on Windows.
- Activate the same core PATH policy inside the setup process so later child deployers see it during the current run.
- Make Linux Vim deployment write an idempotent Neovim editor block to the configured Bash or Zsh login shell.
- Make repo-managed Zsh force `EDITOR=nvim` whenever `nvim` is available.
- Make Windows Vim deployment persist user-level `EDITOR=nvim` after proving Neovim is installed.
- Update tests and deployment documentation for the new ownership and behavior.
- Deploy and observe the completed Linux path in this WSL Ubuntu environment. Windows behavior receives static and fixture-based verification here, not a real Windows deployment.

## Non-goals

- Do not prevent direct execution of component `deploy.sh` or `deploy.ps1` scripts in this change. GitHub issue [#3](https://github.com/huweiATgithub/dotfiles/issues/3) tracks making the setup entrypoints the only supported public deployment interface.
- Do not remove or rewrite unmanaged PATH or `EDITOR` lines outside dotfiles-managed markers.
- Do not migrate unrelated Zsh defaults into the core component.
- Do not change clipboard behavior or migrate Vim configuration to Lua.

## Public Deployment Contract

`setup.sh` and `setup.ps1` are the canonical deployment entrypoints. Their ordered core lists become `core`, then `uv`. Core targets run once even when explicitly selected, and both precede every selected component.

Direct component invocation remains technically possible until issue #3 is implemented. Component scripts may reuse sourceable core environment policy for their private process, but they do not trigger persistent core deployment themselves.

## Architecture

The new `core` component owns shared process and persistent environment setup. Its sourceable environment files contain the canonical rule for adding the user-local binary directory to PATH exactly once. Its deployers persist that rule for future shells or user processes. The top-level setup entrypoints activate the same rule after core deployment so child deployers inherit it immediately.

Editor policy stays editor-specific. Vim deployment owns the active-shell editor block because it proves and installs Neovim. Zsh independently enforces the same Neovim-first result for any Zsh session. On Windows, Vim deployment writes the user-level editor environment value after Neovim is proven.

This separation avoids assigning shell environment ownership to `uv`, avoids duplicating PATH algorithms across components, and keeps deployment order from determining the final editor.

## Components

### Unix core environment policy

`core/env.sh` is safe to source from Bash, Zsh, `setup.sh`, and component deployers. It:

- computes `$HOME/.local/bin` from the active `HOME`;
- prepends it only when the exact path is absent from `PATH`;
- handles an unset or empty `PATH` under nounset mode;
- exports the refined `PATH` for child processes;
- performs no filesystem, network, or package-manager mutation.

`core/deploy.sh`:

- creates `$HOME/.local/bin`;
- deploys `core/env.sh` to `${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/core/env.sh`;
- maintains a `dotfiles core` source block at the beginning of `$HOME/.bashrc`;
- maintains the same independently marked source block at the beginning of `${ZDOTDIR:-$HOME}/.zshenv`;
- preserves every line outside its markers;
- creates a timestamped backup before the first insertion into an existing file;
- rejects missing, duplicate, reversed, or otherwise malformed marker pairs without changing the target;
- uses a temporary sibling file and rename for updates;
- exits quickly when the directory, deployed policy, and both managed blocks are already current.

Both Bash and Zsh are configured deterministically. The setup script itself always executes under Bash, so its process identity is not evidence of the user shell. PATH is placed in `.zshenv` so it exists before `.zshrc` evaluates the editor policy.

### Windows core environment policy

`core/env.ps1` is dot-sourceable. It computes `$HOME\.local\bin` and prepends it to process `Path` only when no case-insensitive, separator-normalized equivalent is present.

`core/deploy.ps1`:

- creates `$HOME\.local\bin`;
- activates `core/env.ps1` in its own process;
- adds the directory to user-scoped `Path` idempotently;
- preserves the order and spelling of unrelated entries;
- avoids `setx` and PowerShell profile edits;
- accepts `-EnvironmentTarget User|Process`, represented by a validated string parameter that defaults to `User`; tests pass `Process` explicitly.

### Setup orchestration

`setup.sh` changes its core list to `core uv`. It executes `core/deploy.sh` first and, only after that child succeeds, sources the repository `core/env.sh` into the setup process. The subsequent uv and selected deployers therefore inherit the refined PATH.

`setup.ps1` follows the same order. After a successful `core/deploy.ps1` child, it dot-sources `core/env.ps1` into the setup process before launching uv or selected components.

Failure of core deployment or environment activation stops orchestration before uv or any selected target. Existing target validation, deduplication, and child exit-code propagation remain intact.

### Linux Vim editor deployment

`vim/deploy.sh` sources the repository `core/env.sh` for its private process instead of implementing a separate local-bin prepend. Its existing `LOCAL_BIN` value remains the Neovim installation destination.

Before editor-related mutation, Vim deployment parses `${SHELL##*/}` into one of two supported targets:

- `bash` maps to `$HOME/.bashrc`;
- `zsh` maps to `${ZDOTDIR:-$HOME}/.zshrc`.

An unset or unsupported configured shell is an error with a message naming Bash and Zsh as the supported values. The parsed target path, rather than the original shell string, is passed downstream.

After `ensure_nvim` proves a sufficiently new executable, deployment maintains a `dotfiles nvim editor` block at the end of the selected rc file. The block applies this runtime policy:

1. If `nvim` resolves, export `EDITOR=nvim` unconditionally.
2. Otherwise, if `EDITOR` is unset or empty, export `EDITOR=vim`.
3. Otherwise preserve the existing editor because Neovim is unavailable.

The block uses the same marker, backup, malformed-marker rejection, temporary-file, and idempotence guarantees as the core blocks. Keeping it last ensures it supersedes earlier unmanaged `EDITOR=vim` lines without deleting user-owned content.

### Zsh editor policy

`zsh/dotfiles.zsh` stops adding `$HOME/.local/bin` itself. It retains Zsh-specific PATH uniqueness handling but relies on the core environment for the shared insertion.

Its editor logic uses the same result policy as the Vim-managed block: an available `nvim` always forces `EDITOR=nvim`; `vim` is only the default when Neovim is unavailable and `EDITOR` is empty.

`zsh/deploy.sh` continues to own deployment of `zsh/dotfiles.zsh`; it does not duplicate the editor decision in deployment code.

### Windows Vim editor deployment

After `vim/deploy.ps1` resolves and proves `nvim.exe`, it sets process `EDITOR` to `nvim` and persists user-scoped `EDITOR=nvim`. Existing values, including `vim`, `emacs`, or `code`, are overwritten because Neovim availability is authoritative.

`vim/deploy.ps1` accepts the same validated `-EnvironmentTarget User|Process` parameter. Fixtures pass `Process` so they do not modify the real Windows user environment; production and setup invocation use the default `User`. Existing shells do not change retroactively and must be restarted.

## Data Flow

For a canonical Linux deployment:

1. `setup.sh` validates targets and resolves `core uv <selected...>`.
2. `core/deploy.sh` persists the common PATH policy for Bash and Zsh.
3. `setup.sh` sources `core/env.sh`, refining its own PATH.
4. `uv/deploy.sh` and selected deployers inherit the refined PATH.
5. Vim proves Neovim and writes the active-shell editor block.
6. Zsh deployment copies its independent Neovim-first editor policy if selected.
7. A new or reloaded shell sources core PATH setup before applying editor policy, yielding `EDITOR=nvim` whenever Neovim exists.

Windows follows the same orchestration sequence, with user environment persistence replacing shell rc blocks.

## Error Handling and State Safety

- Parse the configured Unix shell before using it; unsupported values do not silently fall back to a guessed rc file.
- Validate all marker counts and ordering before writing. Malformed managed regions fail without partial replacement.
- Back up pre-existing user files only on first managed insertion; routine idempotent updates do not create backup noise.
- Write managed files and rc updates through temporary sibling files, then rename them into place.
- A failed core target prevents uv and selected deployments from starting.
- A failed Neovim proof prevents any `EDITOR=nvim` persistence.
- Windows user-environment failures are terminating errors and do not get reported as successful deployment.
- Deployment cannot mutate the parent interactive shell. Verification must use a new shell or explicitly reload its startup file.

## Test Strategy

### Core component tests

Add Linux and PowerShell core test suites covering:

- empty, missing, already-present, and duplicate-looking PATH inputs;
- spaces and case differences where platform rules require them;
- creation of the local-bin directory;
- first insertion, backup creation, managed-block replacement, and no-op redeployment;
- preservation of unmanaged rc and user-PATH content;
- rejection of missing, duplicate, or reversed markers without mutation;
- Bash and Zsh startup resolving the local-bin directory exactly once;
- Windows process-target fixtures that never modify the real user registry.

### Orchestration tests

Update Linux and PowerShell setup tests to prove:

- exact `core`, `uv`, selected-target ordering;
- once-only behavior when core targets are explicitly selected or repeated;
- later child deployers receive local-bin in PATH during the same setup run;
- core failure stops uv and selected targets;
- existing unknown-target and child-failure behavior remains unchanged.

### Editor tests

Update Zsh tests to prove:

- inherited `EDITOR=vim`, `emacs`, or `code` becomes `nvim` when Neovim resolves;
- unset `EDITOR` becomes `vim` when Neovim is unavailable;
- an explicit non-Neovim editor is preserved only when Neovim is unavailable.

Extend Linux Vim deployment fixtures to cover Bash and Zsh target parsing, unsupported shells, first insertion and backup, idempotence, malformed markers, preservation of unmanaged content, and forcing Neovim over inherited values.

Extend PowerShell Vim fixtures to prove user-target editor persistence is requested only after Neovim succeeds and that inherited editor values are overwritten. Static Linux checks continue to verify the Windows deployment contract when WSL cannot execute Windows PowerShell.

### Order and live verification

Fixture tests exercise both `vim zsh` and `zsh vim` selected orders and require the same final editor result.

After all automated tests pass, deploy through the canonical WSL entrypoint with Vim and Zsh selected. Observe new Bash and Zsh processes with inherited `EDITOR=vim` and `EDITOR=emacs`; both must report `EDITOR=nvim`, resolve `nvim` from `$HOME/.local/bin`, and pass the existing Neovim provider health checks.

## Documentation Changes

- Update README core deployment prose and examples to name `core` and `uv` in order.
- Document cross-platform user-local-bin ownership under the new core component.
- Change Zsh documentation from owning local-bin insertion to consuming the core environment.
- Document Vim and Windows editor persistence and the need to start or reload a shell.
- Update `vim/DEPLOYMENT_TASKS.md` because its current shell-entrypoint ownership decision is superseded by the narrowly managed core and editor blocks.
- Link issue #3 as the deferred direct-invocation enforcement work.

## Completion Criteria

- All new and existing Linux test suites pass.
- Available PowerShell fixture/static suites pass; unavailable Windows runtime checks are reported accurately.
- Repeated canonical deployment is idempotent.
- Both supported Linux shells resolve local-bin exactly once and force Neovim as editor when it exists.
- Windows code persists local-bin in user PATH and Neovim in user `EDITOR` without profile mutation.
- The real WSL deployment succeeds and fresh-shell observations match the contract.
