# Core Tooling Consolidation Design

## Purpose

Make `core` the repository's single foundational deployment component. Core owns the shared user-local executable path and bootstraps the common command-line tools `jaq`, `uv`, and `pixi` before any selected configuration runs.

This removes the current ambiguity between the `core/` component and the separate set of "core targets." The separate `uv` component is retired without a compatibility alias. The resulting public model is:

```text
setup -> core -> selected configurations
            |
            +-- PATH policy
            +-- jaq
            +-- uv and upstream companion commands
            +-- pixi
```

## Context

The repository currently has two meanings for Core:

- `core/` owns `$HOME/.local/bin`, persistent PATH integration, and `jaq`.
- `setup.sh` and `setup.ps1` treat both `core` and `uv` as always-run core targets.

That distinction is unnecessary for a personal dotfiles repository. `jaq`, `uv`, and `pixi` are all common self-contained command-line distributions that can be installed into the same user-local executable directory and invoked without activating another runtime environment.

The repository favors the upstream latest stable release of personal tools over reproducible version pins. Normal setup must nevertheless remain fast and network-free when a working command is already installed. Opt-in updates are a separate concern tracked by [Issue #5](https://github.com/huweiATgithub/dotfiles/issues/5).

## Decisions

- `core` is the only always-run setup component.
- Core owns PATH policy plus `jaq`, `uv`, and `pixi` installation.
- `uv` is removed as a public or internal setup target. `pixi` is never introduced as one.
- There are no aliases, deprecation warnings, forwarding targets, or other compatibility behavior for `uv`.
- Core-performed installations place primary commands and upstream companion commands in `$HOME/.local/bin` on Unix and `$HOME\.local\bin` on Windows.
- A working Core-owned or PATH-provided command is reused immediately without an upstream lookup, version comparison, relocation, or update.
- A missing or unusable command is installed from its upstream latest-stable channel.
- Pixi's executable location is independent from `PIXI_HOME`. Core does not set, persist, or relocate `PIXI_HOME`.
- Tool-specific installation logic remains in separate internal Core modules rather than being inlined into the PATH deployers or hidden behind a generic manifest abstraction.

## Scope

- Consolidate setup orchestration from the `core`, `uv` target list to one `core` target.
- Move the current uv installation behavior under `core/` on Unix and Windows.
- Add Pixi latest-stable installation under `core/` on Unix and Windows.
- Change jaq from a pinned, checksummed release to latest-stable installation.
- Remove the separate `uv/` component and its standalone component tests.
- Update active setup, Core, Vim-dependency, test, README, and deployment-task language to match the single-Core model.
- Preserve Linux/macOS and Windows behavior parity where each upstream tool supports those platforms.

## Non-goals

- Do not implement `--update`; Issue #5 owns that work.
- Do not query upstream or replace a working command during normal deployment.
- Do not relocate or copy an already-working PATH-provided installation into the Core-owned directory.
- Do not add compatibility for `setup.sh uv`, `setup.ps1 uv`, or a future `pixi` target.
- Do not create, activate, configure, or otherwise manage uv or Pixi project environments.
- Do not set `PIXI_HOME`, `UV_CACHE_DIR`, or other tool runtime-state locations.
- Do not introduce a generic package-manager or manifest-driven installer framework.
- Do not rewrite dated design and plan documents that accurately record the repository's earlier architecture.
- Do not deploy into the real home directory during implementation or verification.

## Public Setup Contract

The supported entrypoints remain:

```sh
./setup.sh
./setup.sh <component>...
```

```powershell
.\setup.ps1
.\setup.ps1 <component>...
```

Every invocation validates all requested component names before deployment. It then runs `core` exactly once, activates Core's environment policy in the setup process, and runs each selected component once in first-occurrence order.

For a selective invocation:

```text
core, explicitly selected components
```

For a full Unix invocation:

```text
core, zsh, remaining discovered components
```

The existing full-deployment Zsh precedence remains unchanged; only the separate uv target disappears. Full Windows setup remains `core` followed by the remaining discovered PowerShell components.

Because `uv/` is removed from component discovery, `uv` is an unknown target. Setup rejects it during normal target validation before Core or any other component runs. Pixi has the same status: it is a Core-owned tool, not a selectable setup component.

## Core Architecture

### Public component boundary

`core/deploy.sh` and `core/deploy.ps1` remain internal component deployers invoked only by top-level setup with the existing private setup-child context. They orchestrate Core-owned concerns but do not absorb the implementation details for every tool.

The Core directory contains focused modules with one responsibility each:

- `env.sh` and `env.ps1`: construct and activate the user-local PATH policy.
- `jaq.sh` and `jaq.ps1`: resolve or install a working `jaq`.
- `uv.sh` and `uv.ps1`: resolve or install a working `uv` distribution.
- `pixi.sh` and `pixi.ps1`: resolve or install a working `pixi`.
- `deploy.sh` and `deploy.ps1`: enforce the component boundary, order the Core operations, and deploy persistent PATH integration.

No tool module is a discovered deployment component or supported direct entrypoint.

### User-local executable destination

Core owns one executable directory:

```text
Unix:   $HOME/.local/bin
Windows: $HOME\.local\bin
```

Fresh Core installations produce the following primary layout:

```text
Unix:
  $HOME/.local/bin/jaq
  $HOME/.local/bin/uv
  $HOME/.local/bin/uvx
  $HOME/.local/bin/pixi

Windows:
  $HOME\.local\bin\jaq.exe
  $HOME\.local\bin\uv.exe
  $HOME\.local\bin\uvx.exe
  $HOME\.local\bin\pixi.exe
```

Additional companion executables emitted by an official upstream installer, such as `uvw.exe`, may remain in the same directory. Core proves the primary `jaq`, `uv`, and `pixi` commands; it does not define a separate compatibility contract for every upstream companion.

The unified directory is the destination for installations performed by Core, not a migration invariant. If a working command already resolves elsewhere on `PATH`, Core deliberately reuses it in place.

### Refined command results

Each tool module accepts the Core-owned executable directory and returns the exact executable path only after that path passes the tool's version probe. The deployer captures these as proven command paths rather than probing and continuing with an unresolved command name.

The primary probes are:

```text
jaq --version
uv --version
pixi --version
```

A missing file, non-application command, non-executable Unix file, launch error, or nonzero version status is not a valid tool result.

## Normal Core Data Flow

Core uses this order on both platforms:

1. Accept and consume the private setup-child context before tool probes, network access, or mutation.
2. Create the Core-owned user-local executable directory if necessary.
3. Resolve or install `jaq`, returning its proven executable path.
4. Resolve or install `uv`, returning its proven executable path.
5. Resolve or install `pixi`, returning its proven executable path.
6. Deploy persistent PATH integration using the existing platform-specific Core policy.
7. Return success to top-level setup.
8. Top-level setup activates `core/env.sh` or `core/env.ps1` in its own process, then starts selected components.

The tool order is deterministic, but the three installations are not a cross-tool transaction. If Pixi fails after Core installed jaq and uv, those proven installations remain available for the next run. Core returns failure, does not deploy later PATH integration in that run, and setup does not start selected components.

## Common Tool Resolution Contract

Each tool follows the same high-level state transition:

1. Probe the relevant working candidates from the active `PATH` and Core-owned destination without invoking shell aliases or functions.
2. If a candidate passes the version probe, return its resolved path immediately. Do not access the network, query a release, compare versions, reinstall, or relocate it.
3. Otherwise, install the tool's latest stable distribution into the Core-owned directory using the tool-specific contract below.
4. Probe the installed primary executable by exact path.
5. Return that exact path on success. If the probe fails, report the tool and expected path and return failure.

Installer downloads use temporary paths and are cleaned up on success or failure. Direct-release installers stage new executable bytes before exposing them at the final path. Where Core delegates final placement to an upstream installer, the upstream installer's file-placement semantics apply; Core still treats the operation as failed until the final primary command passes its probe.

## Tool-Specific Installation Contracts

### jaq

Core retains the existing supported platform mapping for Linux, macOS, and Windows but removes the pinned version constant and `core/jaq-v3.1.0.sha256` manifest.

The installer resolves the platform-specific release asset name and downloads it through jaq's GitHub `releases/latest/download/<asset>` URL. GitHub's latest-release channel selects a non-draft, non-prerelease stable release. Core stages the asset, marks it executable on Unix, proves the staged command with `--version`, and only then replaces the final Core-owned target.

This deliberately trades repository-level reproducibility and checksum pinning for the personal-tooling latest-stable policy. HTTPS transport and a successful executable probe are the acceptance checks; the repository does not record a release version or digest.

### uv

Core downloads and runs Astral's official standalone installer from `https://astral.sh/uv/install.sh` or `https://astral.sh/uv/install.ps1`.

The installer receives the Core-owned directory through `UV_INSTALL_DIR` and receives `UV_NO_MODIFY_PATH=1`. Core owns PATH integration, so the upstream installer must not edit shell startup files or the Windows user environment. Process-scoped installer environment variables are restored after the Windows installer exits.

The official distribution may place `uvx` and platform-specific companions beside `uv`. Core accepts the installation only after the final `uv` path passes `uv --version`.

### Pixi on Linux and macOS

Core downloads and runs Pixi's official shell installer from `https://pixi.sh/install.sh` with:

```text
PIXI_BIN_DIR=$HOME/.local/bin
PIXI_NO_PATH_UPDATE=1
```

`PIXI_BIN_DIR` is Pixi's supported override for the standalone executable destination. It is independent from `PIXI_HOME`, which Pixi defines as the home for configuration and global environments. Core neither sets nor persists `PIXI_HOME`, so Pixi retains its upstream runtime-state default.

The installation succeeds only after `$HOME/.local/bin/pixi --version` succeeds.

### Pixi on Windows

Pixi is a documented single executable that can run after direct extraction from the matching GitHub Release archive. The current official PowerShell installer derives its binary directory only as `<PixiHome>\bin` and does not expose the shell installer's independent `PIXI_BIN_DIR` option.

Core therefore downloads the matching latest-stable Windows release ZIP from Pixi's GitHub `releases/latest/download` channel, extracts `pixi.exe` to a temporary directory, proves the staged executable, and replaces `$HOME\.local\bin\pixi.exe`. It does not set `PIXI_HOME` merely to influence installer placement and does not edit the Windows user PATH outside Core's existing policy.

## Error Handling and State Safety

- All requested setup targets are validated before Core runs. Removed `uv` and nonexistent `pixi` targets therefore cause no deployment.
- Direct Core-deployer invocation remains rejected before probes or mutation.
- A working tool causes no network access and no install-side mutation.
- Unsupported direct-release platform mappings fail before download.
- A download failure, installer failure, archive/extraction failure, or failed final probe causes Core to fail with the affected tool named.
- Direct-release staging for jaq and Windows Pixi does not replace the final executable until the staged command is proven.
- Temporary installer scripts, archives, and extraction directories are removed on success and failure.
- A Core failure prevents persistent PATH deployment later in the Core run and prevents all selected components.
- Successful earlier tool installations are retained if a later tool fails; no cross-tool rollback is attempted or claimed.
- Existing persistent PATH content outside Core's markers remains user- or tool-owned and byte-preserved according to the current Core contract.
- A valid PATH-provided tool remains externally owned and is never overwritten or moved by normal setup.

## Repository Migration

Implementation removes:

- `uv/deploy.sh` and `uv/deploy.ps1`;
- the now-empty `uv/` component directory;
- the pinned jaq checksum manifest;
- standalone uv component tests whose behavior has moved into Core.

It adds or updates the internal Core tool modules and migrates their behavior coverage to Core-owned tests. Vim remains a uv consumer: it resolves and proves uv from the environment established by setup and never invokes an installer or sibling deployer.

Current documentation changes include:

- README deployment examples and ordering;
- README's Core description and removal of the separate uv component section;
- README's Unix and Windows Vim dependency language;
- `vim/DEPLOYMENT_TASKS.md` references to the Core-owned uv tool;
- current tests that assert user-facing README wording or the discovered component list.

Dated documents under `docs/superpowers/specs/` and `docs/superpowers/plans/` remain unchanged as historical records.

## Test Strategy

Implementation follows red-green TDD. All installer behavior is exercised with temporary homes, fake commands, stubbed downloaders or installer payloads, and process-scoped environment changes. Tests do not access the real home or require live network downloads.

### Setup orchestration

Unix and Windows setup fixtures prove:

- `core` runs once before every selected component;
- full Unix deployment remains `core`, `zsh`, then remaining discovered components;
- selected target order and first-occurrence deduplication remain intact;
- Core environment activation occurs before the first selected child;
- `uv` and `pixi` are rejected as unknown targets before deployment;
- Core failure prevents every selected component;
- selected-component failure still prevents later selected components;
- available-target diagnostics no longer list `uv`.

### Core tool modules

Equivalent Unix and PowerShell coverage proves for `jaq`, `uv`, and `pixi`:

- a working Core-owned target and a working PATH-provided target each return a proven path and perform no download;
- a failed version probe is not refined into a working tool result;
- a missing or unusable tool selects the correct latest-stable installation mechanism and Core-owned destination;
- a successful installation is reprobed by exact final path;
- download, installer, extraction, and final-probe failures are reported and cleaned up;
- direct-release platform mapping chooses the expected asset and rejects unsupported combinations before download;
- direct-release staging does not expose unproven jaq or Windows Pixi bytes;
- uv installer variables select the flat Core-owned directory and disable PATH modification;
- Unix Pixi sets `PIXI_BIN_DIR` and disables PATH modification without setting `PIXI_HOME`;
- Windows Pixi extraction leaves `PIXI_HOME` and user PATH untouched;
- Core calls the modules in `jaq`, `uv`, `pixi` order and stops at the first failure;
- persistent PATH deployment occurs only after all three primary commands are proven.

Existing jaq and uv cases are migrated rather than duplicated. Test files may be split by responsibility between Core environment/deployer behavior and Core tooling behavior; they remain under the `tests/core_*` surface.

### Dependency and documentation coverage

Vim fixtures continue to prove that a valid uv is required and that Vim never deploys uv itself. README-focused assertions prove the single-Core setup examples, the unified executable destination, latest-stable fresh installation, fast reuse, and the absence of a separate uv component.

Final verification includes the complete affected Bash and Windows PowerShell 5.1 fixture suites, Bash syntax checks, PowerShell parse checks, focused static searches for stale active references, and `git diff --check`. Historical design and plan references are excluded from stale-current-document assertions.

## Follow-up: Opt-in Updates

[Issue #5](https://github.com/huweiATgithub/dotfiles/issues/5) tracks an explicit update mode for Core-managed `jaq`, `uv`, and `pixi`. That work must preserve normal setup's immediate reuse, define exact update failure and reporting semantics, retain usable existing installations when an update fails, and provide equivalent Unix and Windows interfaces.

This design does not reserve syntax or add dormant update plumbing.

## Completion Criteria

- `core` is the only always-run component and the only setup target representing common tooling.
- `uv` and `pixi` are invalid setup targets with no compatibility behavior.
- Core owns focused jaq, uv, and Pixi installer modules on Unix and Windows.
- Fresh Core installations place the tools in the shared user-local executable directory and leave Pixi runtime home independent.
- A working command is returned and reused without network access, version comparison, relocation, or update.
- Missing or unusable commands are installed through their upstream latest-stable channels and proven before Core succeeds.
- The pinned jaq version and checksum manifest are removed.
- Core failure prevents selected deployment; no cross-tool rollback is claimed.
- Vim continues to consume a proven uv without deploying it.
- Active documentation and tests describe one Core, while historical design records remain unchanged.
- The affected Unix and Windows fixture, syntax, parse, static-reference, and whitespace checks pass without live-home deployment.
