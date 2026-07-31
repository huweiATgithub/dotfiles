# Herdr Cutover Design

## Purpose

Complete the repository-owned tmux-to-Herdr cutover while preserving the familiar parts of the old workflow and recording every remaining gap in the README. The change gives Herdr one active configuration, a Zsh `hr` workspace command, and a Core-owned JSON parser, then removes tmux from deployment discovery without uninstalling tmux or changing machine-local tmux aliases.

The dependency order is:

```text
Core jaq -> full-setup Zsh ordering -> Herdr config and hr
          -> README migration record -> remove tmux deployment
```

## Context and Confirmed Behavior

The design targets Herdr 0.7.5 and `jaq` 3.1.0. Disposable-session checks established these Herdr behaviors:

- `herdr workspace create` requires an already-running server and returns `NotFound` otherwise.
- Bare `herdr` launches the default server and client when needed.
- A fresh bare launch creates an initial workspace rooted at the caller's current directory.
- A bare launch with persisted server state restores that state instead of guaranteeing a new current-directory workspace.
- Herdr accepts duplicate workspace labels and duplicate workspace current directories.
- A fresh bare launch from a directory named `foo.bar` labels the workspace `foo.bar`.
- `herdr status server` exits successfully for both running and not-running states, so its output must be interpreted.
- A running compatible server reports exact lines `status: running` and `compatible: yes`.
- Workspace labels are returned as `.result.workspaces[].label` by `herdr workspace list`.

The current machine-local `tm` alias uses the current directory's basename with every dot replaced by an underscore. `hr` preserves that label identity rule rather than deduplicating by current-directory path.

## Scope

- Install a pinned, checksum-verified `jaq` from Core on supported Unix and Windows platforms.
- Make full Unix setup deploy `zsh` immediately after `core` and `uv`.
- Keep only active Herdr settings in `herdr/config.toml`.
- Extend `herdr/deploy.sh` to maintain a Herdr-owned Zsh startup block containing `hr`.
- Implement label-based workspace creation and duplicate prevention in `hr`.
- Move the tmux migration record and unsupported behaviors into `README.md`.
- Delete the repository's tmux deployer and tracked `.tmux.conf` after the README owns that record.
- Add focused fixture-backed tests and verify the cutover without deploying to the live home directory.

## Non-goals

- Do not uninstall the system `tmux` package.
- Do not delete or rewrite the live `~/.tmux.conf`.
- Do not remove, redefine, or otherwise alter the machine-local `tm`, `tmc`, or `tmo` aliases.
- Do not add Bash integration for `hr`.
- Do not make `zsh` an implicit dependency of selective `setup.sh` invocations.
- Do not add a Herdr PowerShell deployment component.
- Do not implement right-click copy, rectangular selection, tab reordering, or independent client views before Herdr exposes suitable behavior.
- Do not focus or attach an already-existing workspace when `hr` detects a duplicate label.
- Do not change named Herdr sessions; `hr` operates on the default session only.
- Do not deploy into the live home directory during implementation or verification.

## Deployment Ownership and Ordering

### Core

Core owns the user-local executable directory and therefore owns `jaq`. Both `core/deploy.sh` and `core/deploy.ps1` install it before completing their existing environment setup. The Core environment continues to put `$HOME/.local/bin` first on Unix and `%USERPROFILE%\.local\bin` first on Windows.

### Full Unix setup

For `./setup.sh` with no target arguments, the execution list becomes:

```text
core, uv, zsh, remaining discovered components
```

The remaining components retain discovery order after `core`, `uv`, and `zsh` are removed from that discovered list. Every component still runs at most once. If Zsh deployment fails, `set -e` prevents later components, including Herdr, from running.

Selective setup retains the existing contract:

```text
core, uv, explicitly selected components in first-occurrence order
```

Thus `./setup.sh herdr` installs or proves Core's `jaq` but does not deploy the full Zsh component. Herdr remains responsible for its own block in `.zshrc`.

Windows setup ordering remains `core`, `uv`, then selected or discovered PowerShell components. There is no Windows Zsh or Herdr component to reorder.

## Core-owned `jaq`

### Version and supported assets

Core pins `jaq` 3.1.0 and records the supported GitHub Release assets and SHA-256 digests in `core/jaq-v3.1.0.sha256`. Both deployers consume that manifest; the scripts do not trust mutable release discovery at deployment time.

| Platform | Release asset | SHA-256 |
| --- | --- | --- |
| Linux x86_64, glibc | `jaq-x86_64-unknown-linux-gnu` | `093d741fdd262467f33a4c326acf989e05b03e36677ba190220ca6798326be86` |
| Linux x86_64, musl | `jaq-x86_64-unknown-linux-musl` | `e860b9d74cdc5a55327415ba7b7897843dbfb74aa2d1ebfe15f27102848104ea` |
| Linux AArch64, glibc | `jaq-aarch64-unknown-linux-gnu` | `80fbbb82008d5f4dd3bb378740faf784445184429f2ba082e6b1fbf76360c251` |
| macOS x86_64 | `jaq-x86_64-apple-darwin` | `7ef31a6f506e23be8ffee1116a4764b8761628432928aea4db2e9b8a22c28999` |
| macOS Apple Silicon | `jaq-aarch64-apple-darwin` | `56dd7006a4d8d9d5a0b599fba844e94fc9c4013551a0c997cf93e0950dd3736d` |
| Windows x86_64 | `jaq-x86_64-pc-windows-msvc.exe` | `8f4acdbd567f5f4615d95c64b0409f6d73d1597a8b1d847efae50aeacde5a43a` |

Other operating-system, architecture, and libc combinations are unsupported by this cutover and fail with a precise platform error before any download begins. Linux libc detection distinguishes the supported GNU and musl x86_64 assets; AArch64 musl is rejected because the 3.1.0 release has no matching asset.

### Installation contract

The Unix and Windows installers follow the same state transition:

1. If the Core-owned target is executable, reuse it. Otherwise, if an executable `jaq` is already resolvable on `PATH`, reuse that command without downloading or replacing it.
2. Resolve the supported release asset from the operating system, architecture, and, on Linux, libc.
3. Look up that exact asset in the pinned manifest. A missing or duplicate manifest entry is an internal error.
4. Download the direct release binary to a unique temporary path on the destination filesystem.
5. Calculate SHA-256 with an available native tool and compare it with the pinned digest before making the file executable or visible at the final path.
6. Atomically move the verified binary to `$HOME/.local/bin/jaq` or `%USERPROFILE%\.local\bin\jaq.exe` and ensure it is executable where applicable.
7. Clean up temporary files on success or failure.

A failed download, checksum mismatch, or install step preserves any pre-existing destination bytes. No latest-release lookup occurs. An existing executable is deliberately reused without replacing or version-pinning it; if it cannot parse the runtime filter, `hr` treats that as a parser failure and performs no Herdr mutation. GitHub's v3.1.0 release API supplied the pinned digests, and the Linux x86_64 GNU artifact was independently downloaded and matched its published digest before this specification was written.

## Active Herdr Configuration

`herdr/config.toml` contains only settings consumed by Herdr:

```toml
onboarding = false

[keys]
previous_tab = ["prefix+p", "alt+left"]
next_tab = ["prefix+n", "alt+right"]

[ui]
copy_on_select = false

[advanced]
scrollback_limit_bytes = 20000000
```

The 20,000,000-byte scrollback cap is the practical replacement for tmux's 30,000-line history limit. Explanations, built-in behavior, unsupported actions, and future work belong in the README rather than in the runtime configuration.

## Herdr Deployment and Zsh Ownership

`herdr/deploy.sh` continues to require an installed executable `herdr`. Before changing either target, it validates the tracked config with `HERDR_CONFIG_PATH=<source> herdr config check` and validates the current `.zshrc` marker structure.

The deployer owns exactly one block in `${ZDOTDIR:-$HOME}/.zshrc`:

```zsh
# >>> dotfiles herdr >>>
...
# <<< dotfiles herdr <<<
```

The block starts with `unalias hr 2>/dev/null` and defines the Zsh `hr` function. Removing a pre-existing alias is required because Zsh expands aliases while parsing function definitions. Herdr uses a separate block instead of adding behavior to the broader `dotfiles zsh` block, and it never inspects or changes `tm`, `tmc`, or `tmo`.

The deployer follows the repository's managed-startup-file convention:

- A missing `.zshrc` is created with the block and no backup.
- An existing marker-free `.zshrc` is backed up once, then receives the block at the end.
- Exactly one correctly ordered marker pair is replaced in place.
- A lone marker, duplicate markers, or a reversed pair stops deployment before either managed target changes.
- Repeated deployment with identical inputs is byte-stable.
- Bytes outside the marker pair remain unchanged, including an unterminated final line.

After preflight succeeds, config deployment and `.zshrc` deployment each use a temporary file on the target filesystem followed by an atomic move. The two target files are independently atomic; the design does not claim an impossible cross-file transaction if the second filesystem operation fails after the first succeeds.

## `hr` Workspace Command

`hr` is a Zsh function because its behavior depends on invocation-time current directory, caller context, server state, and existing workspace labels.

### Label identity

At each invocation, the desired label is derived exactly like the previous `tm` alias:

```sh
basename "$PWD" | tr . _
```

Deduplication is label-based, never cwd-based. `hr` obtains `herdr workspace list` JSON and uses `jaq` 3.1.0 to evaluate whether any `.result.workspaces[].label`, after the same dot-to-underscore normalization, equals the desired label. Normalizing both sides treats the cold-start label `foo.bar` as the same identity as the tm-compatible desired label `foo_bar`.

The `jaq` result must be exactly `true` or `false`. A missing parser, malformed JSON, unexpected response shape, or any workspace-list/parser failure stops the function without creating, focusing, or attaching anything. When the result is `true`, `hr` writes a warning to standard error and returns nonzero. It does not create a duplicate, focus the existing workspace, or attach another client.

All managed external invocations use `command herdr` and `command jaq` so shell aliases or functions with those names cannot redirect the workflow.

### Caller and server branches

| Caller state | Default-server state | Result |
| --- | --- | --- |
| Inside Herdr (`HERDR_ENV=1`) | Current server is implied | Deduplicate labels, then create with explicit `--cwd`, `--label`, and `--focus`; return without launching a nested UI. |
| Outside Herdr | Exact `status: running` and `compatible: yes` | Deduplicate labels, create with explicit `--cwd`, `--label`, and `--focus`, then attach by invoking bare `herdr`. |
| Outside Herdr | Exact `status: not running` | Invoke bare `herdr` and accept Herdr's normal initialize-or-restore behavior. |
| Outside Herdr | Status command failure, incompatible running server, contradictory fields, or unrecognized output | Report the problem and return without listing, creating, focusing, starting, or attaching. |

The status parser matches complete field lines rather than loose substrings. A running report without `compatible: yes` is rejected. A not-running report must not be mistaken for a command failure merely because Herdr uses exit status zero for that state.

The not-running branch cannot query or warn about persisted labels before the server exists. It also does not issue an explicit create: bare `herdr` either creates the normal initial cwd workspace for a fresh session or restores the persisted workspaces.

Workspace creation failures preserve Herdr's diagnostics and status and prevent the outside-Herdr attach. A bare cold start returns the eventual bare `herdr` status. There is no detached `herdr server` process, readiness polling, or retry loop: bare `herdr` already owns default-server startup and restoration.

## README Migration Record

The README becomes the durable human-facing cutover record. Its Herdr section describes:

- the active config values and the 20 MB scrollback replacement;
- Zsh-only `hr`, its tm-compatible label normalization, duplicate warning, and server-state behavior;
- full Unix deployment ordering and the fact that selective `./setup.sh herdr` does not deploy all of Zsh;
- Herdr's built-in vi-style copy behavior: `v` begins character selection, `V` begins line selection, `y` and Enter copy, mouse capture is already enabled, and a later left click clears the visible mouse selection;
- the removed tmux settings and whether each became active Herdr configuration, built-in Herdr behavior, or tracked follow-up work.

The README tracks three unchecked migration areas:

1. **Copy selection:** preserve a useful drag selection, add an explicit action such as direct right-click copy, and recover `Ctrl-v` rectangular selection when Herdr exposes suitable bindings or behavior.
2. **Familiar tmux bindings:** add `prefix+,` for tab rename and Ctrl-Alt-Left/Right for tab reordering when configurable matching actions exist.
3. **Independent client workspace views:** allow clients attached to one server to show different workspaces instead of mirroring one shared full-UI view; track [Herdr discussion #651](https://github.com/herdrdev/herdr/discussions/651).

The README does not claim unsupported behavior is recorded in `herdr/config.toml` and does not retain an obsolete tmux deployment section after that deployment is removed.

## Tmux Deployment Removal

After the README contains the complete migration record, delete:

- `tmux/deploy.sh`;
- `tmux/.tmux.conf`.

Those are the directory's only tracked deployment files, so `setup.sh` no longer discovers a `tmux` component. The removal affects future repository-driven deployments only. It neither uninstalls tmux nor deletes or modifies the user's live `~/.tmux.conf` and shell aliases.

## Error Handling and State Safety

- Unsupported `jaq` platforms fail before download.
- Download, checksum, and install failures never expose an unverified final binary or destroy an existing target.
- Herdr config validation or malformed Zsh markers stop before config or `.zshrc` mutation.
- Each Herdr target update is atomic and idempotent; content outside the managed block is preserved.
- Server-status failure or ambiguity causes no Herdr mutation.
- Workspace-list or `jaq` failure causes no Herdr mutation.
- Duplicate normalized labels warn and return nonzero without creation, focus, or attach.
- Workspace-creation failure prevents outside-Herdr attachment.
- `HERDR_ENV=1` prevents a nested Herdr UI.
- Full setup stops on Core, uv, or Zsh failure before later components.

## Test Strategy

Implementation follows red-green TDD with temporary homes, fake binaries, and fixture repositories. Tests must not depend on live home files, mutate the current Herdr session, or require network access.

### Core installer tests

Unix and PowerShell coverage proves:

- each supported OS, architecture, and libc maps to the intended asset and pinned checksum;
- unsupported combinations fail before the download stub is called;
- an executable Core-owned target and an executable PATH-provided `jaq` each skip download;
- downloads use the pinned v3.1.0 asset URL;
- a matching digest installs the expected bytes and executable name;
- download failure, checksum mismatch, and final-install failure preserve any existing destination and remove staging files;
- repeated deployment is idempotent;
- the shared manifest has one digest for every supported asset and no duplicate asset names.

The `hr` fixtures exercise representative workspace-list JSON, including `foo.bar` versus `foo_bar`, through a controllable `jaq` stub. The production filter's `--arg`, `any`, and `gsub` syntax was separately executed successfully with the checksum-verified v3.1.0 Linux binary during design validation; the network-free suite does not download that artifact again.

### Setup tests

Extend the full Unix fixture with Zsh and prove `core`, `uv`, `zsh`, then the remaining discovered components. Preserve selected ordering, first-occurrence deduplication, Core environment activation, unknown-target rejection, and failure propagation. Add a fixture proving the deleted tmux deployer is absent from repository discovery.

### Herdr deployment and `hr` tests

Fixture coverage proves:

- config validation occurs before either target mutation;
- missing, marker-free, correctly marked, lone-marker, duplicate-marker, and reversed-marker `.zshrc` cases follow the managed-block contract;
- first append creates one backup, managed updates create no extra backups, outside content is preserved, and identical redeployment is byte-stable;
- emitted startup content parses in Zsh and does not change fixture `tm`, `tmc`, or `tmo` definitions;
- labels use the invocation-time basename and replace every dot with an underscore;
- existing labels receive the same normalization before comparison;
- duplicates warn and perform no create, focus, or attach;
- inside-Herdr creation uses explicit cwd, label, and focus without a nested UI;
- a compatible running server lists, deduplicates, creates, then attaches in order;
- a stopped server invokes bare `herdr` without workspace-list or create calls;
- failed, incompatible, contradictory, and unrecognized status reports cause no mutation;
- workspace-list, `jaq`, and create failures stop the flow at their boundary.

### Documentation and final checks

Tests or focused assertions prove the config has only the five active values, README records the three TODO areas and discussion #651, every deleted tmux setting is accounted for, and no `tmux/deploy.sh` remains discoverable.

Before completion, run focused Core, setup, and Herdr tests; Bash and Zsh syntax checks for changed shell content; PowerShell parse and fixture tests where the available environment supports them; `herdr config check` against the tracked config; the complete relevant deployment test suite; and `git diff --check`.

## Completion Criteria

- Core installs pinned `jaq` 3.1.0 when needed or deliberately reuses an existing executable, without exposing partial install state.
- Full Unix setup orders `core`, `uv`, and `zsh` before every remaining component, while selective behavior is unchanged.
- `herdr/config.toml` contains only the approved active configuration.
- Herdr deployment safely owns one Zsh block containing `hr`.
- `hr` preserves tm-style label identity, prevents normalized duplicates, handles all server branches, and never nests the UI.
- README owns the complete migration record and the three remaining TODO areas.
- The repository no longer deploys tmux, while live tmux files, packages, and aliases remain untouched.
- Focused and relevant full verification passes without live-home deployment.
