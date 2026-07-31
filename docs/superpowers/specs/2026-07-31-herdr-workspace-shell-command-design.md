# Herdr Workspace Shell Command Design

## Purpose

Provide a Zsh command named `hr` that opens Herdr on a newly created workspace rooted at the current directory, while keeping Herdr shell integration inside an explicitly managed startup-file block. Move the remaining tmux-to-Herdr gaps into a README TODO list and make full Unix deployment establish Zsh before other non-core components.

## Scope

- Extend `herdr/deploy.sh` to maintain a Herdr-owned block in `${ZDOTDIR:-$HOME}/.zshrc`.
- Define the Zsh `hr` command in that block.
- Make full `setup.sh` deployment run `zsh` after the existing `core` and `uv` prerequisites and before every other non-core component.
- Remove tmux migration commentary from `herdr/config.toml` while preserving its active settings.
- Add a focused Herdr migration TODO list to `README.md`, including Herdr discussion #651.
- Add focused tests for shell behavior, managed-block safety, setup ordering, and documentation/config consistency.

## Non-goals

- Do not add Bash integration.
- Do not replace, remove, or redefine `tm`, `tmc`, or `tmo`.
- Do not make `zsh` an implicit prerequisite of selective `setup.sh` invocations.
- Do not reuse an existing Herdr workspace or prevent duplicate workspace labels.
- Do not implement independent per-client Herdr views, right-click copy, rectangular selection, tab reordering, or additional tmux-style bindings in this change.
- Do not deploy the completed configuration into the live home directory as part of implementation verification.

## `hr` Command Contract

`hr` is a Zsh function rather than a literal alias because its behavior depends on Herdr server and caller state. It always uses the invocation-time value of `$PWD`.

When called outside Herdr, `hr` first inspects `command herdr status server`. Herdr 0.7.5 exits successfully for both `status: running` and `status: not running`, so the function distinguishes those reported states rather than relying only on the command's exit status. A running server must also report `compatible: yes`; a failed, incompatible, or unrecognized status stops the function without starting another server or attaching a UI.

When a compatible default server is already running, `hr` first runs:

```sh
command herdr workspace create --cwd "$PWD" --focus
```

It suppresses the successful JSON response, preserves error output and status, and attaches the full UI with `command herdr` only after workspace creation succeeds.

When the default server is stopped, `hr` starts `command herdr server` as a detached Zsh job with `&!`. It waits up to five seconds for `${XDG_CONFIG_HOME:-$HOME/.config}/herdr/herdr-client.sock`, which signals that the terminal client host is ready, before issuing the same workspace-creation command and attaching. Waiting only for the API socket is insufficient: Herdr 0.7.5 exposes that socket before workspace creation is ready and can transiently return `NotFound`. The function reports a timeout instead of launching the full UI when readiness is not reached.

When called from a Herdr-managed pane (`HERDR_ENV=1`), `hr` creates and focuses the cwd-rooted workspace through the same CLI command and returns without starting a nested Herdr UI.

Every running-server invocation creates a new workspace. This matches the creation-oriented behavior of the previous `tmux new` alias without introducing JSON parsing, a `jq` dependency, label-based identity, or ambiguous reuse rules. Herdr derives the displayed workspace label from its cwd when no explicit label is supplied.

Calling a command through `command` prevents an alias or shell function named `herdr` from redirecting the managed behavior. If `herdr` is unavailable, Zsh reports the normal command-not-found failure.

## Zsh Startup Ownership

`herdr/deploy.sh` owns exactly one block:

```zsh
# >>> dotfiles herdr >>>
...
# <<< dotfiles herdr <<<
```

The block first runs `unalias hr 2>/dev/null`, then defines the function. Removing a pre-existing alias is necessary because Zsh performs alias expansion while parsing function definitions. The block does not inspect or alter `tm`, `tmc`, or `tmo`.

The deployer follows the established startup-file policy:

- A missing `.zshrc` is created with the managed block.
- An existing file with no Herdr markers is backed up and receives the block at the end.
- Exactly one correctly ordered marker pair is replaced in place.
- A lone marker, duplicate markers, or a reversed marker pair stops deployment without changing the target or creating a backup.
- Repeated deployment with the same block is byte-stable.
- Content outside the Herdr markers remains untouched.

Appending the first block places it after the current machine-local tmux aliases, but `hr` has a distinct name and does not rely on their ordering. The separate marker identifies Herdr as the owner and avoids adding this behavior to the broader `dotfiles zsh` block.

Configuration validation remains a prerequisite: if `herdr config check` fails, the deployer does not copy the config or change `.zshrc`.

## Full Setup Ordering

`core` and `uv` remain the ordered prerequisites for every supported Unix setup invocation.

For a full invocation with no target arguments, `setup.sh` resolves the execution list as:

```text
core, uv, zsh, remaining discovered non-core components
```

Each component still runs at most once. The remaining components retain discovery order after `zsh` is removed from that discovered list.

For an invocation with explicit targets, setup preserves the current contract:

```text
core, uv, explicitly selected targets in first-occurrence order
```

Thus `./setup.sh herdr` does not silently deploy Zsh, while `./setup.sh` establishes the Zsh-owned startup surface before the full run reaches Herdr.

## Configuration and Documentation

`herdr/config.toml` retains only active Herdr configuration. The tmux cutover record and the scrollback migration explanation move out of the runtime config.

The Herdr section of `README.md` describes the active settings, the `hr` command, its Zsh-only managed block, and the full-deployment ordering dependency. Its migration TODO list has three top-level unchecked items:

1. Find a copy-selection solution that keeps drag selection visible while supporting an explicit copy action. Track direct right-click copy and `Ctrl-v` rectangular selection as the known gaps.
2. Add familiar tmux bindings where Herdr exposes a matching action. Track `prefix+,` for tab rename and Ctrl-Alt-Left/Right tab reordering separately because rename has a configurable action while tab reordering does not in Herdr 0.7.5.
3. Support independent workspace views for multiple clients attached to one Herdr session. Link [Herdr discussion #651](https://github.com/herdrdev/herdr/discussions/651) and state that stock 0.7.5 mirrors one shared full-UI view.

The Tmux section points readers to the README TODO list rather than claiming that unsupported behavior is recorded in `herdr/config.toml`.

## Error Handling and State Safety

- Herdr configuration validation failure leaves both the deployed config and `.zshrc` unchanged.
- Malformed Herdr markers leave `.zshrc` unchanged and produce a clear error.
- A failed, incompatible, or unrecognized server status does not start a server or attach a UI.
- A failed workspace creation does not launch another Herdr client.
- A cold start waits boundedly for the detached server's terminal client host before explicitly creating the cwd workspace.
- The wrapper never launches a nested Herdr UI from a Herdr-managed pane.
- Full setup stops on Zsh failure before running later non-core components, preserving `set -e` failure propagation.
- Selective setup ordering and core environment activation remain unchanged.

## Test Strategy

Follow red-green TDD during implementation.

Extend the Herdr deployment tests to prove:

- config validation happens before config or startup-file mutation;
- missing, unmarked, validly marked, malformed, duplicate, and reversed `.zshrc` cases follow the managed-block contract;
- first append creates one backup, updates do not create extra backups, and a second identical deployment is byte-stable;
- content outside the markers is preserved;
- the emitted block parses in Zsh;
- server status distinguishes a compatible running server, a stopped server, and unsupported/error output;
- cold-start `hr` starts a detached server, waits for client-host readiness, creates the cwd workspace, then attaches;
- cold-start readiness timeout prevents workspace creation and attach;
- running-server `hr` creates a focused workspace with the exact invocation cwd before attaching;
- in-Herdr `hr` creates the workspace without attaching;
- workspace-creation failure propagates and prevents attach;
- existing `tm`, `tmc`, and `tmo` definitions remain unchanged.

Extend `tests/setup_test.sh` so its full-deployment fixture includes Zsh and asserts `core`, `uv`, `zsh`, then the remaining discovered targets. Preserve the selected-order, deduplication, environment activation, validation, and failure-propagation assertions.

Run focused tests, Zsh and Bash syntax checks for changed shell files, `herdr config check`, the complete relevant Unix test suite, and `git diff --check` before completion.

## Completion Criteria

- Full Unix deployment runs `core`, `uv`, and then `zsh` before other components.
- Herdr deployment safely maintains one `dotfiles herdr` block in `.zshrc`.
- `hr` implements bounded cold-start, running-server, and in-Herdr cwd-workspace behaviors without touching tmux aliases.
- Runtime Herdr config contains active settings rather than migration TODO commentary.
- README tracks the three remaining migration areas and links discussion #651.
- Focused and relevant full verification pass without deploying to the live home directory.
