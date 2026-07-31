# Herdr tmux-style Bindings Design

## Purpose

Replace Herdr's tab-rename and detach defaults with the two familiar tmux bindings selected by the user. The change is limited to these actions; all other Herdr bindings and behavior remain unchanged.

## Binding Contract

`herdr/config.toml` adds two scalar action bindings under `[keys]`:

```toml
rename_tab = "prefix+comma"
detach = "prefix+d"
```

Herdr spells the comma key as `comma`, so `prefix+comma` is the configuration form of `prefix+,`.

Each value replaces the corresponding Herdr default rather than extending it:

- `prefix+,` is the only tab-rename binding; the default `prefix+shift+t` no longer renames tabs.
- `prefix+d` is the only detach binding; the default `prefix+q` no longer detaches.

The existing previous/next-tab aliases, UI selection behavior, and scrollback limit remain byte-for-byte unchanged.

## Repository Consistency

The deployment fixture's exact expected configuration gains the same two scalar bindings. Its assertion description is updated so it no longer calls the expanded configuration a five-value config.

The README's Herdr configuration summary records both replacements. The migration checklist stops presenting `prefix+,` as pending while retaining the unsupported tab-reordering item as future work.

No deployer logic, shell integration, or live home-directory configuration changes are part of this implementation.

## Verification

Run these focused checks:

1. `HERDR_CONFIG_PATH="$PWD/herdr/config.toml" herdr config check` to validate the installed Herdr 0.7.5 syntax.
2. `bash tests/herdr_deploy_test.sh` to prove that deployment preserves the exact tracked configuration and existing Zsh behavior.
3. `git diff --check` to catch whitespace errors.

## Non-goals

- Do not add any other tmux-style bindings.
- Do not retain `prefix+shift+t` or `prefix+q` as aliases.
- Do not implement tab reordering or change the existing Alt-Left/Alt-Right bindings.
- Do not reload the running Herdr server or deploy into `~/.config/herdr` as part of implementation verification.
