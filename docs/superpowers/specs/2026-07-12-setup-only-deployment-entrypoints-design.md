# Setup-Only Deployment Entrypoints Design

## Purpose

Make `setup.sh` and `setup.ps1` the only supported public deployment entrypoints. Component deployers remain separate child processes, but they reject accidental direct invocation before probing tools, accessing the network, installing packages, or changing configuration.

The top-level setup scripts own dependency ordering. In particular, Vim consumes a uv installation that setup has already deployed and proven; Vim never invokes the uv deployer itself.

## Scope

- Enforce the setup-only boundary for every tracked `*/deploy.sh` and `*/deploy.ps1` component script.
- Give setup an explicit private argument for legitimate component invocation.
- Preserve target validation, `core` then `uv` ordering, deduplication, current-run core environment activation, process isolation, and child failure propagation.
- Remove the Unix and Windows Vim-to-uv deployer calls.
- Make Vim prove uv as an input without deploying or repairing it.
- Add equivalent Linux and Windows tests for direct rejection and orchestrated success.
- Update current deployment documentation to describe setup as the only supported interface.

## Non-goals

- Do not turn the private invocation argument into a security or authentication mechanism. A determined local user can reproduce it; its purpose is to prevent careless unsupported calls.
- Do not change component discovery, selected-target syntax, core membership, installation destinations, or configuration ownership.
- Do not source component deployers into setup. They remain isolated child processes.
- Do not add a shared run ID, completed-target serialization, parent-process inspection, nonce, or inherited authorization environment variable.
- Do not add macOS installation guarantees beyond the existing shell-script surface.
- Do not perform a live deployment against the real home directory as part of this change.
- Do not rewrite dated design and plan documents that accurately recorded issue #3 as deferred at the time.

## Public Deployment Contract

The supported commands are:

```sh
./setup.sh
./setup.sh <component>...
```

```powershell
.\setup.ps1
.\setup.ps1 <component>...
```

Every supported invocation validates all requested targets before deployment. It resolves the execution list as `core`, then `uv`, then each selected target in its existing order, with duplicates removed. A full deployment uses the discovered component set while still running each core target exactly once and before every non-core target.

“Exactly once” means at most one component-deployer process per target in the complete setup invocation graph, not merely one state-changing execution. Component deployers therefore never invoke one another.

## Architecture

Setup is the sole orchestrator. It parses public target names into a deduplicated execution list, passes a private setup-child argument to each component, activates the core environment after core succeeds, and propagates child failures.

Each component deployer owns a small guard at its own process boundary. The guard parses the private argument into an accepted internal invocation before any component-specific work. Keeping this check in every deployer makes the proof local and ensures a newly discovered component cannot silently become a public entrypoint.

Vim has a dependency-consumer boundary rather than a dependency-deployer boundary. It resolves and proves uv from the current process environment or the managed local-bin location. Missing or unusable uv is an orchestration failure; Vim reports the canonical setup command and exits without trying to repair uv.

## Invocation Contract

### Unix

`setup.sh` passes exactly one private argument to every child:

```text
--dotfiles-setup-child
```

Each tracked component deployer requires that exact argument, consumes it, and rejects a missing, different, or additional argument. The guard runs after only the shebang, strict-mode declaration where present, and enough path calculation to name the repository setup script. It runs before sourcing `core/env.sh`, executing a discovered tool, creating a directory or temporary file, reading the network, invoking a package manager, or changing configuration.

The private argument is not documented as a user command.

### Windows

`setup.ps1` passes a private switch after the child script path:

```text
-DotfilesSetupChild
```

Every tracked PowerShell deployer declares the switch in its top-level `param` block. `core/deploy.ps1` and `vim/deploy.ps1` retain their validated `-EnvironmentTarget User|Process` parameters. Immediately after parameter binding and `$ErrorActionPreference`, each deployer refines the switch into an accepted internal invocation or emits the replacement command and exits.

The switch is deliberately optional to PowerShell's parameter binder so omission reaches the repository's clear custom error instead of an interactive mandatory-parameter prompt or generic binding error.

### Rejection behavior

Unauthorized invocation exits with status `2` and writes one component-specific error to standard error. The error identifies the attempted component deployer and names the supported replacement command derived from the repository root, for example:

```text
Error: direct invocation of vim/deploy.sh is unsupported. Run: <repo-root>/setup.sh vim
```

```text
Error: direct invocation of vim\deploy.ps1 is unsupported. Run: & "<repo-root>\setup.ps1" vim
```

An explicitly false PowerShell switch or a wrong Unix context value follows the same custom rejection path. PowerShell may reject an unknown parameter during parameter binding before the script body runs. This is an interface guard, not proof of process ancestry.

## Component Boundaries

The guarded Unix deployers are:

- `agents/deploy.sh`
- `core/deploy.sh`
- `tmux/deploy.sh`
- `uv/deploy.sh`
- `vim/deploy.sh`
- `zsh/deploy.sh`

The guarded Windows deployers are:

- `agents/deploy.ps1`
- `core/deploy.ps1`
- `uv/deploy.ps1`
- `vim/deploy.ps1`

`core/env.sh` and `core/env.ps1` remain sourceable environment-policy helpers and do not receive deployment guards. `vim/deploy_dot_vim_dir.bat` and `vim/deploy_install_vim_nvim.ps1` are Vim-specific helpers rather than discovered component deployers; this change does not make them public deployment entrypoints or add the component guard to them. README wording must not present the elevated installer helper as an alternative full deployment path.

## Setup Data Flow

For Unix:

1. `setup.sh` discovers component deployers and validates core and selected targets.
2. It constructs the deduplicated `core`, `uv`, selected-target list.
3. It starts `core/deploy.sh --dotfiles-setup-child`.
4. After core succeeds, it sources `core/env.sh` into the setup process.
5. It starts uv and each selected component with the same private argument.
6. If any child fails, `set -e` stops setup with that child status; no later target starts.

Windows follows the same sequence. Each deployer remains a fresh Windows PowerShell process, setup passes `-DotfilesSetupChild`, checks `$LASTEXITCODE`, and dot-sources `core/env.ps1` only after the core child succeeds.

## Vim and uv Data Flow

Vim no longer contains a path to `uv/deploy.sh` or `uv/deploy.ps1` and never launches a PowerShell child for uv deployment.

After accepting its setup-child context, Vim resolves candidates from the active `PATH` and the managed local-bin location at its existing uv dependency boundary. It proves a candidate by running `uv --version`. Removing the child deployer does not otherwise reorder unrelated Vim, Neovim, editor, provider, or plugin work.

If no candidate passes, Vim exits with an error explaining that uv should have been established by the orchestrator and tells the user to rerun the platform's setup command for Vim. It does not invoke an installer or another deployer.

Because setup runs uv first and stops on uv failure, a supported `setup.* vim` path normally cannot reach this error. The check protects the internal dependency assumption from being silently discarded.

## Error Handling and State Safety

- Setup continues to validate all named targets before starting core, preserving the current no-partial-deployment behavior for unknown targets.
- A missing setup-child context fails before any component probe or mutation.
- A component guard failure caused by an orchestration regression propagates through setup as a child failure.
- Core failure prevents environment activation, uv, and selected components.
- Uv failure prevents Vim and all later selected components.
- A selected-component failure prevents later selected components and preserves the existing platform-specific child status behavior.
- PowerShell fixtures continue to use `-EnvironmentTarget Process`; production setup retains the default `User` behavior.
- No authorization marker is inherited through the process environment, so unrelated descendants cannot accidentally gain component-deployer access.

## Test Strategy

### Direct-entrypoint contract

Add one table-driven Bash suite and one table-driven PowerShell suite that enumerate the same tracked `*/deploy.sh` or `*/deploy.ps1` surface as setup. For every component they must prove:

- invocation without the private context fails with status `2`;
- the recognized but false or wrong context form also fails with the custom rejection;
- stderr names the attempted deployer and the exact setup replacement command;
- no filesystem mutation appears in a temporary home;
- package-manager, network, installer, executable-probe, and environment-write tripwires remain untouched.

The fixtures must prevent a missing guard from reaching real package managers, network endpoints, the real home directory, or Windows user environment persistence.

### Setup orchestration

Update the synthetic deployers in `tests/setup_test.sh` and `tests/setup_test.ps1` to reject calls that do not carry the private context. Preserve and extend assertions for:

- selected deployment order `core`, `uv`, selected targets;
- full deployment with core first and each discovered target once;
- repeated and explicitly selected core targets running once;
- repeated selected targets running once in first-occurrence order;
- current-run core PATH activation for uv and later children;
- unknown-target rejection before deployment;
- exact core, uv, and selected-child failure propagation;
- no later target after any child failure.

### Component fixtures

Existing core, uv, and Vim success fixtures are internal component tests, so they pass the private context explicitly. They continue using temporary homes and process-scoped Windows environment targets. The setup-only contract is tested separately; component behavior tests do not pretend to be public invocations.

### Vim dependency tests

Replace tests that require Vim to invoke the sibling uv deployer with tests proving:

- a valid PATH uv is proven and no sibling deployer process starts;
- a broken PATH uv can fall back to a valid managed local uv without deploying anything;
- missing or wholly unusable uv stops the remaining downstream Vim deployment work;
- the error names `setup.sh vim` or `setup.ps1 vim`;
- no uv installer or sibling deployer runs, and no downstream configuration copy, provider generation, or plugin installation occurs after uv proof failure;
- static Windows assertions no longer require `$uvDeploy` or `$corePowerShellCommand`.

### Verification matrix

Run all existing Bash and Windows PowerShell 5.1 fixture suites, the two new entrypoint suites, shell syntax checks, PowerShell parse checks, and `git diff --check`. PowerShell 7 remains supplemental because the existing executable-fixture harness is not fully compatible with it.

No test invokes the real top-level setup against the user's home directory.

## Documentation Changes

- Change README's deployment contract from “canonical” to “the only supported public deployment entrypoints.”
- Replace the issue-#3 deferral with the enforced behavior and top-level replacement examples.
- Describe per-component deployers as internal implementation files rather than alternative commands.
- Remove Windows and Unix claims that Vim can deploy uv; state that setup establishes uv before Vim.
- Clarify that the elevated Vim installer helper is not a full deployment entrypoint.
- Update `vim/DEPLOYMENT_TASKS.md` to mark direct component-call enforcement complete and record setup-only orchestration.
- Preserve the dated `docs/superpowers/specs/2026-07-12-core-environment-nvim-editor-design.md` and its corresponding plan as historical scope records.

## File Responsibilities

- `setup.sh`, `setup.ps1`: public parsing, ordering, deduplication, context issuance, process execution, and failure propagation.
- Each tracked component `deploy.sh` or `deploy.ps1`: local context parsing followed by existing component behavior.
- `vim/deploy.sh`, `vim/deploy.ps1`: uv dependency proof without uv deployment.
- `tests/deploy_entrypoint_test.sh`, `tests/deploy_entrypoint_test.ps1`: complete direct-rejection surface and pre-mutation proof.
- Existing setup tests: context propagation plus orchestration invariants.
- Existing core, uv, and Vim tests: authorized internal component behavior.
- `README.md`, `vim/DEPLOYMENT_TASKS.md`: current user-facing and current-decision documentation.

No shared deployment-context library is introduced. The small guard is intentionally local to each executable boundary, while its externally observable behavior is kept consistent by the table-driven contract tests.

## Completion Criteria

- Both setup entrypoints are the only documented public deployment interface.
- Every tracked component deployer rejects a missing private context before probes or mutation and names the correct setup replacement; recognized false or wrong context forms do the same.
- Selective and full setup fixtures prove core-first, once-only execution across the complete invocation graph.
- Vim never invokes a uv deployer and still proves uv before consuming it for provider work.
- Core, uv, and selected-child failures stop later targets on Linux and Windows.
- All Bash and Windows PowerShell 5.1 suites, syntax/parse checks, and whitespace checks pass.
- Current README and deployment decisions match the implemented boundary; historical planning artifacts remain unchanged.
