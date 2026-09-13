# Vim and Neovim OSC 52 Yank Design

## Purpose

Copy Vim and Neovim yanks to the terminal emulator's system clipboard through OSC 52 without coupling deletes, changes, puts, or startup latency to the system clipboard. Retire the unused IdeaVim configuration at the same time so the editor contract covers only Vim and Neovim.

## Scope

- Add one terminal-only clipboard configuration shared by Vim and Neovim.
- Preserve Vim's internal register behavior and copy only completed yank operations to the system clipboard.
- Use Neovim's detected OSC 52 terminal capability and classic Vim's terminfo `Ms` capability.
- Stop configuring Ctrl+X, Ctrl+C, and Ctrl+V as clipboard shortcuts; the terminal emulator owns system-clipboard paste.
- Remove IdeaVim from tracked configuration, deployment, active documentation, and current tests.
- Add focused behavior and deployment regression coverage.

## Non-goals

- Do not set `clipboard`, `unnamed`, or `unnamedplus`.
- Do not send delete or change operations to the system clipboard.
- Do not make `p` read the system clipboard.
- Do not implement OSC 52 clipboard reads or query the terminal for clipboard contents.
- Do not fall back to platform-specific clipboard tools such as PowerShell, `wl-copy`, `xclip`, or `xsel`.
- Do not copy externally when the terminal's OSC 52 capability is unavailable.
- Do not delete an already-deployed `~/.ideavimrc` or `~/_ideavimrc` from a user's home directory.
- Do not rewrite historical design documents that accurately describe earlier IdeaVim scope decisions.
- Do not close or otherwise mutate GitHub issue #2 as part of the repository implementation.

## Clipboard Contract

The `clipboard` option remains empty. Vim's unnamed, numbered, small-delete, and named registers therefore retain their normal semantics.

After a successful operation, a `TextYankPost` handler examines `v:event.operator`. Only the exact yank operator `y` enters the external-copy path. This covers Normal-mode yanks such as `yw` and `yy`, Visual yanks, explicit named-register yanks, Ex yanks, and plugin-issued yanks that produce the standard event. The original yank finishes first and remains authoritative for all internal registers.

Delete and change events are ignored even though they also trigger `TextYankPost`. Put operations do not enter this event path. A failed or unavailable OSC 52 integration must never change the buffer or the result stored in an internal register.

The repo no longer maps Ctrl+X, Ctrl+C, or Ctrl+V to clipboard registers in any Vim mode. If the terminal intercepts Ctrl+V, it performs native system-clipboard paste, normally through bracketed paste. If Ctrl+V reaches Vim, Vim's native behavior applies. Ctrl+Q remains mapped to Ctrl+V so blockwise Visual mode remains accessible when the terminal owns Ctrl+V.

## Configuration Boundary

Add `vim/.vim/clipboard.vim` as the single owner of terminal clipboard behavior. `vim/.vimrc` sources it for both Vim and Neovim. It does not belong in `.vimrc_common` because that file should remain general editor configuration and no longer serves IdeaVim.

The clipboard file owns:

- cached OSC 52 availability state;
- Neovim's one-shot terminal capability initialization;
- classic Vim's one-shot terminfo capability probe;
- the yank-only `TextYankPost` autocmd;
- external-copy failure handling.

`mswin.vim` retains its non-clipboard Windows-style selection, navigation, save, undo, and GUI behavior. Its clipboard mappings and the associated paste-helper setup are removed. Its Ctrl+Q mapping remains with wording that describes blockwise Visual mode rather than clipboard replacement.

## Neovim Capability Initialization

Neovim's built-in OSC 52 support detects terminal capabilities after `UIEnter` and may finish asynchronously after a terminal response. Configuration loading must allow that detection to finish before caching support.

Loading `clipboard.vim` installs a lightweight, one-shot initializer that observes Neovim's terminal-response lifecycle. Once `g:termfeatures.osc52` is true, it caches availability and removes its initialization hooks. A deferred callback allows Neovim's built-in terminal detector to update `g:termfeatures` before the cached decision is made.

Every subsequent yank reads only the cached result. If a yank occurs before initialization completes, the yank remains internal-only. If the terminal never advertises OSC 52, external copying remains disabled. Configuration loading, capability detection, and automatic yanks never resolve or initialize Neovim's generic clipboard provider; installed platform clipboard tools do not affect this path.

When OSC 52 is available, the yank handler passes `v:event.regcontents` directly to Neovim's native `vim.ui.clipboard.osc52.copy('+')` helper. It appends an empty row for linewise `v:event.regtype` to preserve the final newline. The helper performs encoding and the terminal write without accessing clipboard registers or querying clipboard contents. Characterwise and blockwise rows retain their existing boundaries.

## Classic Vim Capability Initialization

Classic Vim proves terminal OSC 52 support through the extended terminfo `Ms` capability.

During configuration loading, classic Vim performs one short local `tput -x Ms` probe and caches the result. This probe reads only the local terminfo database. It has no network access, retries, sleeps, terminal-response wait, or loop. Availability checks for the local `tput` and `base64` commands and a writable controlling terminal are part of the same one-time decision. No OSC 52 payload is generated during startup.

If the capability is available, each yank constructs the copied text from `v:event.regcontents` and `v:event.regtype`, base64-encodes it, asks `tput` to instantiate the `Ms` capability for the clipboard selection, and writes the resulting sequence to the controlling terminal. Characterwise, linewise, and blockwise yanks preserve their text boundaries. User text is passed as data rather than interpolated into executable shell syntax.

If the required commands, controlling terminal, or `Ms` capability are missing, classic Vim quietly leaves yanks internal. This fail-closed behavior also covers native Windows Vim environments that do not expose Unix terminfo tooling.

## Error Handling

Unsupported environments are normal and produce no warning during startup or routine yanks.

Once a path has been proven available, an unexpected terminal writer or command failure reports one concise warning and disables external copying for the rest of the editor session. Repeated yanks must not repeat the same warning or repeatedly invoke a known-broken path. Error handling never rolls back or alters the completed internal yank.

The design imposes no exact wall-clock startup threshold because such tests are environment-sensitive. Instead, the startup path is structurally bounded: one local classic Vim terminfo probe, no network access, no response waiting, no retry loop, and no per-yank provider resolution.

## IdeaVim Retirement

Remove the tracked `vim/.ideavimrc`. Unix and Windows deployers stop copying it, and fresh deployment fixtures require it to remain absent. If a fixture starts with an existing user-side IdeaVim file, deployment preserves the file byte-for-byte because the repo no longer owns it.

Update active prose and comments so the Vim component describes shared Vim and Neovim configuration, not IdeaVim. Remove IdeaVim-specific assertions from current keymap tests and replace deployment copy expectations with absence or preservation assertions. Historical specs remain unchanged because they record the scope and decisions that applied when they were written.

## Test Strategy

Follow red-green TDD with focused editor fixtures, captured native terminal writes, and stubbed command boundaries.

### Clipboard option and mappings

- Prove `&clipboard` remains empty in both Vim and Neovim.
- Prove Ctrl+X, Ctrl+C, and Ctrl+V have no repo-defined clipboard mappings in Normal, Visual, Insert, and command-line modes where the old configuration applied them.
- Prove Ctrl+Q retains its blockwise-Visual fallback mapping.

### Yank-only behavior

- Exercise characterwise, linewise, Visual, explicit named-register, and representative plugin-style yanks.
- Prove each qualifying yank preserves its expected internal register and invokes the external-copy boundary once with the expected contents and register type.
- Exercise delete and change operations and prove they do not invoke external copying while their normal internal registers still work.
- Exercise internal puts and prove they do not invoke or read the external-copy path.

### Terminal capability caching

- Simulate Neovim terminal support becoming available after configuration loading.
- Prove the generic provider resolver and clipboard register boundary are never called during configuration loading, terminal detection, or automatic yanks.
- Prove detected OSC 52 terminal support enables copying, while absent support leaves yanks internal.
- Capture the native Neovim writer's output and prove characterwise, linewise, and blockwise yanks emit the expected OSC 52 bytes.
- Stub classic Vim's terminfo boundary and prove `tput -x Ms` is invoked exactly once during configuration loading.
- Capture classic Vim output and prove the expected OSC 52 bytes are emitted only when `Ms` is available.
- Prove unsupported and failed paths preserve internal yanks, and prove an enabled path that later fails warns and disables only once.

### Deployment and documentation

- Update Unix deployment fixtures to prove a fresh home receives Vim and Neovim configuration but no `.ideavimrc`.
- Update PowerShell fixtures to prove a fresh home receives no `_ideavimrc`.
- In both platform suites, pre-create an IdeaVim file and prove deployment leaves it unchanged.
- Update the README and `vim/DEPLOYMENT_TASKS.md` to describe yank-only OSC 52 copying, terminal-owned paste, IdeaVim retirement, and the absence of platform clipboard fallbacks.
- Run the focused Vim/Neovim tests, relevant Unix and PowerShell deployment suites, configuration-source checks, and `git diff --check`.

## Completion Criteria

- Vim and Neovim preserve normal internal behavior for yank, delete, change, and put operations.
- Only yank operations copy externally, and only through a proven OSC 52 path.
- Neovim caches OSC 52 terminal support and uses its native writer without generic clipboard discovery or register access.
- Classic Vim performs one bounded local terminfo probe during startup and no terminal-response wait.
- Ctrl+X, Ctrl+C, and Ctrl+V are not repo-managed clipboard shortcuts; Ctrl+Q still exposes blockwise Visual mode.
- Unsupported or failed external-copy paths never break internal editing behavior.
- IdeaVim is absent from tracked configuration and fresh deployments without deleting unmanaged user-side remnants.
- Focused and relevant regression suites pass, active documentation matches the implemented contract, and unrelated worktree content remains untouched.
