# Core Environment and Neovim Editor Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make canonical Linux and Windows deployments establish the user-local binary PATH through an always-run core component and force `EDITOR=nvim` whenever Neovim is available.

**Architecture:** Add sourceable Unix and PowerShell environment policies under `core/`. The top-level setup scripts deploy core first, activate the same policy in their own process, then run uv and selected targets. Vim owns active-shell or Windows user `EDITOR` persistence, while Zsh independently applies the same Neovim-first policy.

**Tech Stack:** Bash, POSIX-compatible shell fragments, Zsh, Windows PowerShell 5.1, GitHub-flavored Markdown, fixture-based shell tests.

## Global Constraints

- `setup.sh` and `setup.ps1` are the canonical deployment entrypoints.
- Core ordering is exactly `core`, then `uv`, then selected targets, with each target run once.
- Direct component-script rejection is excluded and tracked by GitHub issue #3.
- Linux core configures both `$HOME/.bashrc` and `${ZDOTDIR:-$HOME}/.zshenv`; Vim editor config targets only the login shell parsed from `$SHELL`.
- Windows production environment writes use `User`; tests pass `-EnvironmentTarget Process`.
- Neovim availability always overrides inherited `EDITOR`, including `vim`, `emacs`, and `code`.
- Unmanaged rc content and unrelated Windows PATH entries must remain unchanged.
- Managed block updates must validate markers before mutation, back up existing files on first insertion, write through same-directory temporary files, and be idempotent.
- Linux is deployed and observed in WSL; Windows is verified statically and with available PowerShell fixtures only.
- Preserve all pre-existing dirty deployment changes; stage only files named by the task being committed.

## File Structure

- Create `core/env.sh`: sourceable canonical Unix process-PATH policy.
- Create `core/deploy.sh`: persistent Bash/Zsh core deployment and managed-block owner.
- Create `core/env.ps1`: sourceable canonical Windows process-PATH policy.
- Create `core/deploy.ps1`: persistent Windows user-PATH deployment.
- Create `tests/core_deploy_test.sh`: Unix core policy and rc mutation tests.
- Create `tests/core_deploy_test.ps1`: Windows core policy and user-PATH fixture tests.
- Modify `setup.sh`, `setup.ps1`, `tests/setup_test.sh`, and `tests/setup_test.ps1`: core ordering and same-run activation.
- Modify `vim/deploy.sh` and `tests/vim_deploy_test.sh`: active-shell editor block and shared PATH policy.
- Modify `zsh/dotfiles.zsh` and `tests/zsh_editor_test.sh`: remove PATH ownership and force Neovim.
- Modify `vim/deploy.ps1` and `tests/vim_deploy_test.ps1`: validated environment target and Windows editor persistence.
- Modify `README.md` and `vim/DEPLOYMENT_TASKS.md`: deployed behavior and superseded ownership decisions.

---

### Task 1: Unix Core Environment Component

**Files:**
- Create: `core/env.sh`
- Create: `core/deploy.sh`
- Create: `tests/core_deploy_test.sh`

**Interfaces:**
- Produces: sourceable `core/env.sh` that exports a deduplicated `PATH`.
- Produces: executable `core/deploy.sh` that owns `# >>> dotfiles core >>>` blocks.
- Consumes: `HOME`, optional `PATH`, `XDG_CONFIG_HOME`, and `ZDOTDIR`.

- [ ] **Step 1: Write failing Unix core tests**

Create `tests/core_deploy_test.sh` with fixtures that source `core/env.sh` under empty and existing PATH values, then deploy into a temporary HOME. The required assertions are:

```bash
assert_equals "$home/.local/bin" "$(HOME="$home" PATH= bash -c '. "$1"; printf %s "$PATH"' bash "$ROOT_DIR/core/env.sh")"
assert_equals "$home/.local/bin:/usr/bin:/bin" "$(HOME="$home" PATH="$home/.local/bin:/usr/bin:/bin" bash -c '. "$1"; printf %s "$PATH"' bash "$ROOT_DIR/core/env.sh")"

HOME="$home" XDG_CONFIG_HOME="$home/.config" ZDOTDIR="$home" \
    "$ROOT_DIR/core/deploy.sh"

assert_file "$home/.config/dotfiles/core/env.sh"
assert_equals "1" "$(grep -cF '# >>> dotfiles core >>>' "$home/.bashrc")"
assert_equals "1" "$(grep -cF '# >>> dotfiles core >>>' "$home/.zshenv")"
assert_contains "$home/.bashrc" 'existing bash content'
assert_contains "$home/.zshenv" 'existing zsh content'
assert_equals "1" "$(find "$home" -maxdepth 1 -name '.bashrc.bak.*' | wc -l)"
assert_equals "1" "$(find "$home" -maxdepth 1 -name '.zshenv.bak.*' | wc -l)"
```

Run deployment twice and assert byte-identical rc files and no second backup. Add malformed, duplicate, and reversed marker cases that expect nonzero status and compare the target with a saved copy.

- [ ] **Step 2: Run the Unix core test and confirm RED**

Run: `bash tests/core_deploy_test.sh`

Expected: failure because `core/env.sh` and `core/deploy.sh` do not exist.

- [ ] **Step 3: Implement the sourceable Unix policy**

Create `core/env.sh` exactly around this source-safe algorithm:

```sh
#!/usr/bin/env sh

_dotfiles_local_bin=$HOME/.local/bin
case ":${PATH:-}:" in
    *":$_dotfiles_local_bin:"*)
        ;;
    *)
        PATH="$_dotfiles_local_bin${PATH:+:$PATH}"
        ;;
esac
export PATH
unset _dotfiles_local_bin
```

- [ ] **Step 4: Implement atomic Unix core deployment**

Create `core/deploy.sh` with `set -euo pipefail`, these constants, and focused functions:

```bash
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
SOURCE_ENV="$SCRIPT_DIR/env.sh"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
TARGET_ENV="$CONFIG_HOME/dotfiles/core/env.sh"
BASHRC="$HOME/.bashrc"
ZSHENV="${ZDOTDIR:-$HOME}/.zshenv"
ANCHOR_BEGIN='# >>> dotfiles core >>>'
ANCHOR_END='# <<< dotfiles core <<<'
```

`core_block` must print a POSIX-compatible source block for `$TARGET_ENV`. `validate_managed_block TARGET` must require either zero markers or one correctly ordered pair. `deploy_block TARGET` must validate first, back up only a pre-existing marker-free file, remove an existing valid block, and prepend the regenerated block through a same-directory `mktemp` file. `deploy_file SOURCE TARGET` must compare before atomically copying. Finish with:

```bash
mkdir -p "$HOME/.local/bin"
deploy_file "$SOURCE_ENV" "$TARGET_ENV"
deploy_block "$BASHRC"
deploy_block "$ZSHENV"
```

- [ ] **Step 5: Run Unix core tests and shell syntax checks**

Run:

```bash
bash -n core/deploy.sh tests/core_deploy_test.sh
sh -n core/env.sh
bash tests/core_deploy_test.sh
```

Expected: all commands exit 0 and the suite prints `core deploy tests passed`.

- [ ] **Step 6: Commit the Unix core component**

```bash
git add core/env.sh core/deploy.sh tests/core_deploy_test.sh
git commit -m "feat: add Unix core environment deployment"
```

### Task 2: Linux Setup Orchestration and Current-Run Activation

**Files:**
- Modify: `setup.sh`
- Modify: `tests/setup_test.sh`

**Interfaces:**
- Consumes: `core/deploy.sh` and sourceable `core/env.sh` from Task 1.
- Produces: inherited local-bin PATH for uv and every selected deployer.

- [ ] **Step 1: Update setup fixtures for the new ordering**

Change `make_setup_fixture` to create `core`, `uv`, `vim`, and `agents`, copy `core/env.sh`, and log each target. Change exact ordering assertions to:

```bash
assert_equals $'core\nuv\nvim' "$(cat "$tmp/deploy.log")"
assert_equals $'core\nuv\nvim' "$(cat "$tmp/deploy.log")" # when core and uv are repeated explicitly
```

Add a selected deployer that writes its inherited PATH and assert its first entry equals `$HOME/.local/bin`. Add a core deployer that exits 31 and assert uv and the selected deployer never log.

- [ ] **Step 2: Run setup tests and confirm RED**

Run: `bash tests/setup_test.sh`

Expected: ordering assertions fail because only uv is currently core and setup does not source the environment policy.

- [ ] **Step 3: Implement core-first setup behavior**

Change the core declaration and post-core activation:

```bash
CORE_TARGETS=(core uv)
```

```bash
for name in "${targets[@]}"; do
    echo "Deploying $name"
    "$SCRIPT_DIR/$name/deploy.sh"
    if [ "$name" = core ]; then
        # shellcheck source=core/env.sh
        . "$SCRIPT_DIR/core/env.sh"
    fi
done
```

- [ ] **Step 4: Verify Linux orchestration**

Run:

```bash
bash -n setup.sh tests/setup_test.sh
bash tests/setup_test.sh
bash tests/core_deploy_test.sh
```

Expected: all pass; setup suite proves `core -> uv -> selected` and same-run PATH inheritance.

- [ ] **Step 5: Commit Linux orchestration**

```bash
git add setup.sh tests/setup_test.sh
git commit -m "feat: activate core environment during Linux setup"
```

### Task 3: Windows Core Environment and Setup Orchestration

**Files:**
- Create: `core/env.ps1`
- Create: `core/deploy.ps1`
- Create: `tests/core_deploy_test.ps1`
- Modify: `setup.ps1`
- Modify: `tests/setup_test.ps1`

**Interfaces:**
- Produces: `Add-DotfilesLocalBinToPath -PathValue <string> -LocalBin <absolute path>` returning the refined PATH string.
- Produces: `core/deploy.ps1 -EnvironmentTarget User|Process`, default `User`.
- Consumes: dot-sourceable `core/env.ps1` from setup after successful core deployment.

- [ ] **Step 1: Write failing PowerShell core tests**

Create `tests/core_deploy_test.ps1` with `param([switch]$ParseOnly)`. Parse-only mode must parse itself, `core/env.ps1`, and `core/deploy.ps1`. Runtime fixtures must use a temporary HOME and invoke:

```powershell
& $deployScript -EnvironmentTarget Process
```

Assert the directory exists, process PATH starts with the fixture local-bin, mixed-case or trailing-separator equivalents are not duplicated, unrelated entries retain order, and a second run is unchanged.

- [ ] **Step 2: Update Windows setup tests for core-first ordering**

Add core deployers and a fixture `core/env.ps1`. Change the expected log to:

```powershell
$expected = @("core", "uv", "vim", "agents") -join [System.Environment]::NewLine
```

Add one selected deployer that records `$env:Path`; require fixture `$HOME\.local\bin` first. Add core failure coverage proving uv and selected targets do not run.

- [ ] **Step 3: Run available PowerShell tests and confirm RED**

Run when available:

```powershell
powershell -NoProfile -File tests/core_deploy_test.ps1
powershell -NoProfile -File tests/setup_test.ps1
```

From WSL, also run parse/static checks through the repository's existing PowerShell test entrypoint. Expected before implementation: missing core scripts or ordering failures.

- [ ] **Step 4: Implement the Windows PATH policy and deployer**

`core/env.ps1` must define and immediately use:

```powershell
function Add-DotfilesLocalBinToPath {
    param(
        [AllowEmptyString()][string]$PathValue,
        [Parameter(Mandatory = $true)][string]$LocalBin
    )

    $key = $LocalBin.Trim().TrimEnd([char[]]"\/")
    $entries = if ([string]::IsNullOrEmpty($PathValue)) { @() } else { @($PathValue -split ";") }
    foreach ($entry in $entries) {
        if ([string]::Equals($entry.Trim().TrimEnd([char[]]"\/"), $key, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $PathValue
        }
    }
    if ($entries.Count -eq 0) { return $LocalBin }
    return $LocalBin + ";" + $PathValue
}

$dotfilesLocalBin = Join-Path $HOME ".local\bin"
$env:Path = Add-DotfilesLocalBinToPath -PathValue $env:Path -LocalBin $dotfilesLocalBin
```

`core/deploy.ps1` must declare:

```powershell
param(
    [ValidateSet("User", "Process")]
    [string]$EnvironmentTarget = "User"
)
```

It creates local-bin, dot-sources `env.ps1`, and for `User` refines the current user PATH with `Add-DotfilesLocalBinToPath` before calling `[Environment]::SetEnvironmentVariable("Path", $refined, "User")`.

- [ ] **Step 5: Implement Windows setup activation**

Change `$coreTargets` to `@("core", "uv")`. After a successful core child, activate:

```powershell
if ($name -eq "core") {
    . "$PSScriptRoot\core\env.ps1"
}
```

- [ ] **Step 6: Verify and commit Windows core behavior**

Run PowerShell runtime tests when callable; otherwise run parse-only/static tests and report the WSL limitation. Then:

```bash
git add core/env.ps1 core/deploy.ps1 tests/core_deploy_test.ps1 setup.ps1 tests/setup_test.ps1
git commit -m "feat: add Windows core environment deployment"
```

### Task 4: Linux Neovim Editor Enforcement

**Files:**
- Modify: `vim/deploy.sh`
- Modify: `zsh/dotfiles.zsh`
- Modify: `tests/vim_deploy_test.sh`
- Modify: `tests/zsh_editor_test.sh`

**Interfaces:**
- Consumes: `core/env.sh` from Task 1.
- Produces: active-shell `# >>> dotfiles nvim editor >>>` block.
- Produces: Zsh rule that always forces Neovim when available.

- [ ] **Step 1: Change Zsh tests to the authoritative policy**

Replace the existing preservation test with table-driven inherited values:

```bash
for inherited in vim emacs code; do
    editor=$(editor_after_sourcing_zsh_config_with_editor "$inherited" "$tmp/home" "$tmp/home/.local/bin:$tmp/bin:/usr/bin:/bin")
    assert_equals "nvim" "$editor"
done
```

Add a no-Neovim case proving inherited `emacs` remains `emacs`. Assert sourcing the Zsh file does not itself insert `$HOME/.local/bin` when the input PATH omits it.

- [ ] **Step 2: Add Vim deployment editor-block fixtures**

Extend `run_deploy_with_stubs` with a final `configured_shell` argument defaulting to `/bin/zsh`, and pass `SHELL=$configured_shell` into the deploy environment. Add tests for:

```bash
run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "" "" no /bin/bash
assert_contains "$home/.bashrc" '# >>> dotfiles nvim editor >>>'

EDITOR=emacs HOME="$home" PATH="$home/.local/bin:/usr/bin:/bin" bash --noprofile --rcfile "$home/.bashrc" -ic 'printf %s "$EDITOR"'
# expected: nvim
```

Mirror for `/bin/zsh`, redeploy to prove one marker pair/no extra backup, and add malformed-marker and unsupported `/bin/fish` cases that fail without replacing the rc file.

- [ ] **Step 3: Run editor tests and confirm RED**

Run:

```bash
bash tests/zsh_editor_test.sh
bash tests/vim_deploy_test.sh
```

Expected: Zsh preservation expectation and missing Vim editor block fail.

- [ ] **Step 4: Implement the Linux policy**

At the top of `vim/deploy.sh`, replace its private prepend with:

```bash
# shellcheck source=../core/env.sh
. "$SCRIPT_DIR/../core/env.sh"
```

Parse `${SHELL:-}` into `EDITOR_RC`, erroring for any basename other than `bash` or `zsh`. Implement validated, atomic, idempotent `deploy_editor_block` using anchors `# >>> dotfiles nvim editor >>>` and `# <<< dotfiles nvim editor <<<`. The emitted block must be:

```sh
if command -v nvim >/dev/null 2>&1; then
    export EDITOR=nvim
elif [ -z "${EDITOR:-}" ]; then
    export EDITOR=vim
fi
```

Call it after `ensure_nvim`. In `zsh/dotfiles.zsh`, remove only the local-bin insertion/export and use the same decision policy with Zsh syntax.

- [ ] **Step 5: Verify and commit Linux editor behavior**

Run:

```bash
bash -n vim/deploy.sh tests/vim_deploy_test.sh tests/zsh_editor_test.sh
bash tests/zsh_editor_test.sh
bash tests/vim_deploy_test.sh
```

Expected: all pass and both inherited default and custom editor values become Neovim when available.

```bash
git add vim/deploy.sh zsh/dotfiles.zsh tests/vim_deploy_test.sh tests/zsh_editor_test.sh
git commit -m "feat: force Neovim editor on Linux"
```

### Task 5: Windows Neovim Editor Persistence

**Files:**
- Modify: `vim/deploy.ps1`
- Modify: `tests/vim_deploy_test.ps1`

**Interfaces:**
- Consumes: `-EnvironmentTarget User|Process`, defaulting to `User`.
- Produces: process and selected-target `EDITOR=nvim` after Neovim proof.

- [ ] **Step 1: Add failing Windows editor tests**

Expand the test script parameter block and invocation:

```powershell
param([switch]$ParseOnly)
```

Change `Invoke-IsolatedVimDeploy` to invoke:

```powershell
& $script:DeployScript -EnvironmentTarget Process
```

Before a successful fixture run set `$env:EDITOR = "emacs"`; assert `$env:EDITOR -eq "nvim"`. Add a failed-Neovim-resolution fixture asserting the original editor remains unchanged.

- [ ] **Step 2: Run Windows tests and confirm RED**

Run runtime tests if Windows PowerShell is available, otherwise parse-only/static checks. Expected: deploy script rejects the parameter or leaves `EDITOR=emacs`.

- [ ] **Step 3: Implement validated Windows editor persistence**

Add this parameter before `$ErrorActionPreference`:

```powershell
param(
    [ValidateSet("User", "Process")]
    [string]$EnvironmentTarget = "User"
)
```

Immediately after Neovim is resolved and proven:

```powershell
$env:EDITOR = "nvim"
[Environment]::SetEnvironmentVariable("EDITOR", "nvim", $EnvironmentTarget)
```

Do not write the editor value before the existing missing-command checks succeed.

- [ ] **Step 4: Verify and commit Windows editor behavior**

Run available fixture/parse tests, then:

```bash
git add vim/deploy.ps1 tests/vim_deploy_test.ps1
git commit -m "feat: persist Neovim editor on Windows"
```

### Task 6: Documentation, Regression Verification, and WSL Deployment

**Files:**
- Modify: `README.md`
- Modify: `vim/DEPLOYMENT_TASKS.md`
- Include already-scoped deployment baseline files after verification: `vim/.vimrc`, `vim/deploy_dot_vim_dir.bat`, `vim/requirements-neovim.txt`, `uv/deploy.sh`, `uv/deploy.ps1`, `tests/uv_deploy_test.sh`, and `tests/uv_deploy_test.ps1`.

**Interfaces:**
- Consumes: all implementation tasks.
- Produces: accurate user documentation, a clean verified implementation commit, and live WSL evidence.

- [ ] **Step 1: Update documentation**

README must state:

- core order is `core`, then `uv`;
- core owns user-local-bin PATH on Linux and Windows;
- canonical setup activates PATH for the current deployment process;
- Vim writes the active Bash/Zsh editor block and Windows user `EDITOR`;
- Zsh consumes core PATH and independently forces Neovim;
- new/reloaded shells are required;
- direct-call enforcement is deferred to issue #3.

Replace the contradictory shell-entrypoint decision in `vim/DEPLOYMENT_TASKS.md` with the narrowly managed core/editor-block ownership and mark the new cross-platform behavior implemented.

- [ ] **Step 2: Run the complete automated verification matrix**

Run every Linux suite discovered under `tests/*_test.sh`, plus:

```bash
bash -n setup.sh core/deploy.sh uv/deploy.sh vim/deploy.sh zsh/deploy.sh
sh -n core/env.sh
git diff --check
```

Run PowerShell runtime suites if callable. If WSL interop remains unavailable, run every supported parse/static path and record the exact blocker without claiming runtime success.

- [ ] **Step 3: Review the complete dirty set before deployment**

Run:

```bash
git status --short
git diff --stat HEAD
git diff --check
```

Confirm every changed path traces to the original Vim deployment work, the approved core/editor spec, its tests, or documentation. Do not stage unrelated user changes.

- [ ] **Step 4: Deploy through the canonical WSL entrypoint**

Run:

```bash
./setup.sh vim zsh
```

This is expected to mutate `$HOME/.local/bin`, `$HOME/.config/dotfiles/core`, `$HOME/.bashrc`, `$HOME/.zshenv`, `$HOME/.zshrc`, Vim/Neovim configuration, and provider/plugin state. Do not deploy Windows from WSL.

- [ ] **Step 5: Observe fresh Bash and Zsh processes**

Run child-shell probes with inherited `EDITOR=vim` and `EDITOR=emacs`. Require for both Bash and Zsh:

```text
EDITOR=nvim
command -v nvim=/home/huwei/.local/bin/nvim
```

Run `nvim --headless +checkhealth +qall` or the repository's existing provider health probe and report any provider warnings that remain actionable.

- [ ] **Step 6: Redeploy and prove idempotence**

Run `./setup.sh vim zsh` a second time. Require zero extra managed markers or backups, unchanged rc contents after the first successful deployment, and successful shell/editor probes.

- [ ] **Step 7: Commit documentation and remaining verified baseline files**

Stage only verified task files after inspecting the exact diff:

```bash
git add README.md vim/DEPLOYMENT_TASKS.md
git add vim/.vimrc vim/deploy_dot_vim_dir.bat vim/requirements-neovim.txt uv/deploy.sh uv/deploy.ps1
git add tests/uv_deploy_test.sh tests/uv_deploy_test.ps1
git commit -m "docs: document core and Neovim deployment"
```

After these exact paths are committed, treat any remaining dirty path as unexpected: inspect it and stop rather than staging it implicitly.

- [ ] **Step 8: Final verification**

Run the complete automated matrix again from committed state, `git status --short`, and `git log --oneline -7`. Completion requires passing Linux tests, honest Windows verification scope, successful repeated WSL deployment, fresh-shell `EDITOR=nvim`, and no unaccounted dirty files.
