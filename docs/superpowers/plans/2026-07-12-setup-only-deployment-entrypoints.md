# Setup-Only Deployment Entrypoints Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make `setup.sh` and `setup.ps1` the only supported public deployment entrypoints while preserving core-first, once-only orchestration and the current Unix editor-alias behavior.

**Architecture:** Setup remains the sole process orchestrator and passes a private, non-security child argument to every isolated component deployer. Each deployer parses that argument locally before probes or mutation. Vim consumes and proves uv at its existing dependency boundary but never invokes a uv deployer.

**Tech Stack:** Bash, Windows PowerShell 5.1, fixture-based shell tests, Git, Markdown.

## Global Constraints

- Public deployment commands are only `./setup.sh [component...]` and `.\setup.ps1 [component...]`.
- Unix setup-child context is exactly `--dotfiles-setup-child`; Windows context is exactly `-DotfilesSetupChild`.
- Missing context exits `2` before tool probes, filesystem mutation, network access, package installation, or configuration writes and names the component-specific top-level replacement command.
- The context is an interface guard, not authentication; do not add run IDs, nonces, parent-process checks, shared completion state, or inherited authorization environment variables.
- Preserve target validation, `core` then `uv` ordering, first-occurrence deduplication, current-run core environment activation, isolated child processes, and exact child failure propagation.
- Component deployers never invoke one another. Remove both Vim-to-uv deployer edges.
- Preserve Vim's existing uv proof location: Unix remains `ensure_vim`, `ensure_nvim`, `deploy_editor_block`, then `ensure_uv`; Windows retains its current editor-before-uv boundary.
- Preserve the merged Unix alias contract: Vim's managed block unconditionally emits escaped `vim`, `vi`, and `v` aliases to `nvim`; `zsh/dotfiles.zsh` independently selects `nvim > vim > vi`.
- Keep `core/env.sh`, `core/env.ps1`, `vim/deploy_dot_vim_dir.bat`, and `vim/deploy_install_vim_nvim.ps1` outside the component guard.
- Keep Windows PowerShell 5.1 compatibility and `-EnvironmentTarget Process` in tests.
- Do not change component discovery, core membership, install destinations, configuration ownership, or historical dated design/plan documents.
- Do not run a live setup command against the real home directory.
- Start implementation from current merged code, not from spec commit `741a2d1`; re-read `HEAD` and `git status` before editing.
- Run verification commands from the active checkout root. Derive Windows paths with `wslpath -w "$PWD/..."`; never hard-code the original checkout when implementation may be in a worktree.

## File Responsibility Map

- `setup.sh`, `setup.ps1`: public target parsing, ordering, context issuance, child execution, and failure propagation.
- `agents/deploy.sh`, `core/deploy.sh`, `tmux/deploy.sh`, `uv/deploy.sh`, `vim/deploy.sh`, `zsh/deploy.sh`: local Unix context parsing before existing component behavior.
- `agents/deploy.ps1`, `core/deploy.ps1`, `uv/deploy.ps1`, `vim/deploy.ps1`: local PowerShell context parsing before existing component behavior.
- `vim/deploy.sh`, `vim/deploy.ps1`: uv resolution/proof without sibling deployment.
- `tests/deploy_entrypoint_test.sh`, `tests/deploy_entrypoint_test.ps1`: table-driven direct-rejection and pre-mutation contract.
- `tests/setup_test.sh`, `tests/setup_test.ps1`: context propagation, ordering, deduplication, and failure matrix.
- Existing core, uv, and Vim suites: authorized internal component behavior.
- `README.md`, `vim/DEPLOYMENT_TASKS.md`: current public interface and current deployment decisions.

---

### Task 1: Remove Vim-to-uv Deployer Edges

**Files:**
- Modify: `vim/deploy.sh:4-6,433-452`
- Modify: `vim/deploy.ps1:6-7,86-123`
- Test: `tests/vim_deploy_test.sh:470-501,830-848,1479-1497`
- Test: `tests/vim_deploy_test.ps1:555-595,692-702,772-841`

**Interfaces:**
- Consumes: a working `uv` from active `PATH` or `$HOME/.local/bin` / `$HOME\.local\bin`.
- Produces: `UV_PATH` on Unix or `$provenUvCommand` on Windows without invoking a component deployer.
- Preserves: Unix editor/alias block at `vim/deploy.sh:238-250` and the current uv dependency position after that block.

- [ ] **Step 1: Replace the Unix direct-install fixture with a missing-uv rejection fixture**

In `tests/vim_deploy_test.sh`, replace `test_linux_deploy_installs_uv_when_called_directly` with:

```bash
test_linux_deploy_rejects_missing_uv_without_deploying_it() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local output="$tmp/deploy.out"
    local status=0
    mkdir -p "$home" "$node_prefix/bin"
    make_stub_bin "$fakebin" "$home" "0.12.4" "no"
    : > "$log"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" \
        > "$output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "Vim deployment succeeded without uv"
    assert_contains "$output" "Run: $ROOT_DIR/setup.sh vim"
    assert_not_contains "$log" "curl -LsSf -o"
    assert_not_contains "$log" "path-nvim --headless +PlugInstall +qall"
    [ ! -e "$home/.local/bin/uv" ] || fail "Vim deployment installed uv"
    [ ! -e "$home/.vimrc" ] || fail "Vim configuration copied after uv proof failure"
    [ ! -e "$home/.vim/dotfiles-providers.vim" ] || fail "provider config written after uv proof failure"
}
```

Replace its invocation near the end of the suite with:

```bash
test_linux_deploy_rejects_missing_uv_without_deploying_it
```

Do not alter the Bash/Zsh alias assertions added around the managed editor-block tests.

- [ ] **Step 2: Invert Unix static assertions for the Windows uv boundary**

In `test_windows_deploy_uses_uv_python_provider`, replace the sibling-deployer requirements with:

```bash
    assert_not_contains "$deploy" '$corePowerShellCommand'
    assert_not_contains "$deploy" '$uvDeploy'
    assert_contains "$deploy" '$pathUvCommand = Get-Command uv -CommandType Application -ErrorAction SilentlyContinue'
    assert_contains "$deploy" '$localUv = Join-Path $HOME ".local\bin\uv.exe"'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $uvCandidate -Arguments @("--version")'
    assert_contains "$deploy" '$provenUvCommand = $uvCandidate'
```

In `test_windows_native_operations_use_checked_boundary`, remove only:

```bash
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $corePowerShellCommand -Arguments @('
```

Keep all provider, Node, batch-helper, alias, and checked-command assertions.

- [ ] **Step 3: Update Windows runtime expectations before production changes**

In `tests/vim_deploy_test.ps1`:

1. In `fresh isolated HOME deploys all proven providers`, replace the `$coreCommand` assertion with:

```powershell
            Assert-NotContains -Text $log -Unexpected "powershell|$($fixture.Bin)\powershell.exe|" -Message "Vim invoked a sibling PowerShell deployer"
```

2. In `repeat deployment reuses environments and reconciles mutable state`, replace the `$coreLines` assertions with:

```powershell
            $coreLines = @(Get-ToolLogLines -Fixture $fixture -Tool "powershell" -Executable (Join-Path $fixture.Bin "powershell.exe"))
            Assert-Equal -Expected 0 -Actual $coreLines.Count -Message "repeat Vim deployment invoked a sibling deployer"
```

3. Replace `core uv child failure stops before config mutation` with:

```powershell
    Run-Test "missing uv stops without invoking a sibling deployer" {
        $fixture = New-VimDeployFixture -Name "uv-missing"
        try {
            New-Item -ItemType Directory -Path (Split-Path $fixture.Provider -Parent) -Force | Out-Null
            [System.IO.File]::WriteAllText($fixture.Provider, "existing provider`r`n")
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $result = Invoke-IsolatedVimDeploy
            $log = Get-FixtureLog -Fixture $fixture

            Assert-True -Condition ($result.Status -ne 0) -Message "Vim deployment succeeded without uv"
            $expectedSetup = "Run: & `"$(Join-Path $script:RepoRoot 'setup.ps1')`" vim"
            Assert-Contains -Text $result.Output -Expected $expectedSetup -Message "missing-uv failure omitted the exact setup replacement"
            Assert-NotContains -Text $log -Unexpected "powershell|$($fixture.Bin)\powershell.exe|" -Message "Vim invoked a sibling uv deployer"
            Assert-NotContains -Text $log -Unexpected "nvim|$($fixture.Bin)\nvim.exe|--headless" -Message "plugin installation ran after uv proof failure"
            Assert-Equal -Expected "existing provider`r`n" -Actual ([System.IO.File]::ReadAllText($fixture.Provider)) -Message "provider changed after uv proof failure"
            Assert-PathMissing -Path (Join-Path $fixture.Home "_vimrc") -Message "config mutation continued after uv proof failure"
            Assert-PathMissing -Path (Join-Path $fixture.LocalAppData "nvim\init.vim") -Message "Neovim config mutation continued after uv proof failure"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }
```

This test intentionally permits earlier Neovim proof and editor persistence because uv remains at its existing dependency boundary.

- [ ] **Step 4: Run focused tests and confirm RED**

Run:

```bash
bash tests/vim_deploy_test.sh
```

Expected: nonzero; the Unix missing-uv case observes uv installation or the static Windows assertions still find `$uvDeploy`.

Run Windows PowerShell 5.1:

```bash
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/vim_deploy_test.ps1")"
```

Expected: nonzero; runtime logs still contain the sibling uv PowerShell child.

- [ ] **Step 5: Remove the Unix sibling deployment**

Immediately after `SCRIPT_DIR` in `vim/deploy.sh`, add a stable repository root for error guidance:

```bash
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)
```

Replace everything from the first managed-local-bin candidate check (`if UV_PATH=$(resolve_valid_uv "$LOCAL_BIN/uv")`) through the end of `ensure_uv` with:

```bash
    if UV_PATH=$(resolve_valid_uv "$LOCAL_BIN/uv"); then
        return
    fi

    printf 'uv is required for the Neovim Python provider. Run: %s/setup.sh vim\n' "$REPO_ROOT" >&2
    exit 1
```

Delete `uv_deploy`, its executable check, and its invocation. Do not move `ensure_uv` in the final invocation list.

- [ ] **Step 6: Remove the Windows sibling deployment**

Immediately after `$ErrorActionPreference` in `vim/deploy.ps1`, add:

```powershell
$repoRoot = Split-Path $PSScriptRoot -Parent
$setupScript = Join-Path $repoRoot "setup.ps1"
```

Delete the complete block beginning with:

```powershell
# Run the core uv deployer before resolving uv for provider work
```

and ending with the `Invoke-CheckedNativeCommand` call for `$uvDeploy`.

Replace the missing-uv throw with:

```powershell
if (-not $provenUvCommand) {
    throw "No working uv command is available for the Neovim Python provider. Run: & `"$setupScript`" vim"
}
```

Do not move uv resolution ahead of Neovim proof or editor persistence.

- [ ] **Step 7: Verify Task 1 GREEN**

Run:

```bash
bash -n vim/deploy.sh tests/vim_deploy_test.sh
bash tests/vim_deploy_test.sh
```

Expected: exit `0`; final line `vim deploy tests passed`. Non-TTY job-control warnings are allowed.

Run Windows PowerShell 5.1 Vim tests:

```bash
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/vim_deploy_test.ps1")"
```

Expected: exit `0`; final line `Windows Vim deployment tests passed`.

- [ ] **Step 8: Commit the dependency-boundary change**

```bash
git add vim/deploy.sh vim/deploy.ps1 tests/vim_deploy_test.sh tests/vim_deploy_test.ps1
git commit -m "fix: keep uv deployment in setup"
```

### Task 2: Enforce the Unix Setup-Child Contract

**Files:**
- Create: `tests/deploy_entrypoint_test.sh`
- Modify: `setup.sh:64-70`
- Modify: `agents/deploy.sh:1-5`
- Modify: `core/deploy.sh:1-6`
- Modify: `tmux/deploy.sh:1-8`
- Modify: `uv/deploy.sh:1-7`
- Modify: `vim/deploy.sh:1-8`
- Modify: `zsh/deploy.sh:1-6`
- Modify: `tests/setup_test.sh`
- Modify: `tests/core_deploy_test.sh`
- Modify: `tests/uv_deploy_test.sh`
- Modify: `tests/vim_deploy_test.sh:470-501`

**Interfaces:**
- Consumes: exactly one Unix private argument, `--dotfiles-setup-child`.
- Produces: consumed/refined setup-child invocation; component logic sees no remaining positional arguments.
- Rejects: missing, wrong, or additional arguments with exit `2` and `<repo-root>/setup.sh <component>` guidance.

- [ ] **Step 1: Create the failing table-driven Unix entrypoint test**

Create `tests/deploy_entrypoint_test.sh` with:

```bash
#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

assert_rejected() {
    local deployer=$1
    local component=$2
    local case_name=$3
    shift 3

    local case_dir="$TMP_DIR/$component-$case_name"
    local home="$case_dir/home"
    local stdout="$case_dir/stdout"
    local stderr="$case_dir/stderr"
    local mutation_log="$case_dir/mutations"
    local status=0
    mkdir -p "$home"
    : > "$mutation_log"

    DOTFILES_MUTATION_LOG="$mutation_log" \
    HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_DATA_HOME="$home/.local/share" \
    ZDOTDIR="$home" PATH="$TMP_DIR/bin:/usr/bin:/bin" \
        "$deployer" "$@" > "$stdout" 2> "$stderr" || status=$?

    [ "$status" -eq 2 ] || fail "$component $case_name exited $status instead of 2"
    [ ! -s "$stdout" ] || fail "$component $case_name wrote to stdout: $(cat "$stdout")"
    grep -Fqx "Error: direct invocation of $component/deploy.sh is unsupported. Run: $ROOT_DIR/setup.sh $component" "$stderr" ||
        fail "$component $case_name omitted the exact replacement command"
    [ ! -s "$mutation_log" ] || fail "$component $case_name reached mutation boundary: $(cat "$mutation_log")"
    [ -z "$(find "$home" -mindepth 1 -print -quit)" ] || fail "$component $case_name changed its temporary HOME"
}

mkdir -p "$TMP_DIR/bin"
cat > "$TMP_DIR/bin/tripwire" <<'EOF'
#!/usr/bin/env bash
printf '%s %s\n' "${0##*/}" "$*" >> "$DOTFILES_MUTATION_LOG"
exit 98
EOF
chmod +x "$TMP_DIR/bin/tripwire"
for command_name in sudo apt apt-get curl git cp mv mkdir mktemp install tar chsh \
    chmod date ln node npm nvim rm tmux uname uv vim zsh; do
    ln -s tripwire "$TMP_DIR/bin/$command_name"
done

for deployer in "$ROOT_DIR"/*/deploy.sh; do
    component=${deployer%/deploy.sh}
    component=${component##*/}
    assert_rejected "$deployer" "$component" missing
    assert_rejected "$deployer" "$component" wrong --not-the-setup-context
    assert_rejected "$deployer" "$component" additional --dotfiles-setup-child extra
done

printf 'Unix deployment entrypoint tests passed\n'
```

- [ ] **Step 2: Make Unix setup fixtures require and record the child context**

In the generic deployer's existing unquoted `<<EOF` body in `make_setup_fixture`, put this before logging. The dollar signs must stay escaped so fixture creation does not expand the child script's arguments:

```bash
if [ "\$#" -ne 1 ] || [ "\$1" != "--dotfiles-setup-child" ]; then
    exit 97
fi
shift
```

In each existing single-quoted `<<'EOF'` override for `uv`, `agents`, and failing `core`, use the same check with ordinary `$#` and `$1` before logging or PATH inspection:

```bash
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    exit 97
fi
shift
```

The new failing `uv` and `vim` bodies below already include their checks and do not need `shift` because they exit immediately after logging.

Strengthen the existing full-deployment and unknown-target tests. In `test_setup_runs_core_first_for_full_deploy`, replace the first-target/count assertions with:

```bash
    assert_equals $'core\nuv\nagents\nvim' "$(cat "$tmp/deploy.log")"
```

The exact sequence proves every discovered fixture component runs once, with core and uv first. At the end of `test_setup_rejects_unknown_targets`, add:

```bash
    [ ! -s "$tmp/deploy.log" ] || fail "deployment started for an unknown target"
```

Add these tests before the invocation list:

```bash
test_setup_runs_repeated_selected_targets_once() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    make_setup_fixture "$tmp"
    DEPLOY_LOG="$tmp/deploy.log" "$tmp/setup.sh" vim agents vim >/dev/null

    assert_equals $'core\nuv\nvim\nagents' "$(cat "$tmp/deploy.log")"
}

test_setup_stops_when_uv_deploy_fails() {
    local tmp status
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    make_setup_fixture "$tmp"
    cat > "$tmp/uv/deploy.sh" <<'EOF'
#!/usr/bin/env bash
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then exit 97; fi
printf '%s\n' uv >> "$DEPLOY_LOG"
exit 32
EOF
    chmod +x "$tmp/uv/deploy.sh"

    set +e
    DEPLOY_LOG="$tmp/deploy.log" "$tmp/setup.sh" vim >/dev/null 2>&1
    status=$?
    set -e

    assert_equals "32" "$status"
    assert_equals $'core\nuv' "$(cat "$tmp/deploy.log")"
}

test_setup_stops_when_selected_deploy_fails() {
    local tmp status
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    make_setup_fixture "$tmp"
    cat > "$tmp/vim/deploy.sh" <<'EOF'
#!/usr/bin/env bash
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then exit 97; fi
printf '%s\n' vim >> "$DEPLOY_LOG"
exit 33
EOF
    chmod +x "$tmp/vim/deploy.sh"

    set +e
    DEPLOY_LOG="$tmp/deploy.log" "$tmp/setup.sh" vim agents >/dev/null 2>&1
    status=$?
    set -e

    assert_equals "33" "$status"
    assert_equals $'core\nuv\nvim' "$(cat "$tmp/deploy.log")"
}
```

Invoke all three near the end of the suite.

- [ ] **Step 3: Deliberately authorize internal Unix component fixtures**

Add `--dotfiles-setup-child` to every direct component invocation in:

- `tests/core_deploy_test.sh`
- `tests/uv_deploy_test.sh`

For example:

```bash
"$ROOT_DIR/core/deploy.sh" --dotfiles-setup-child
```

```bash
"$ROOT_DIR/uv/deploy.sh" --dotfiles-setup-child
```

At the single real deploy call in `run_deploy_with_stubs`, use:

```bash
    "$ROOT_DIR/vim/deploy.sh" --dotfiles-setup-child
```

Do not change `tests/zsh_editor_test.sh`; it sources `zsh/dotfiles.zsh`, not `zsh/deploy.sh`.

- [ ] **Step 4: Run Unix contract tests and confirm RED**

Run:

```bash
bash tests/deploy_entrypoint_test.sh
bash tests/setup_test.sh
```

Expected before production changes:

- entrypoint test fails because a component returns something other than `2` or reaches a tripwire;
- setup test fails because setup does not pass `--dotfiles-setup-child` to synthetic deployers.

- [ ] **Step 5: Pass context from Unix setup**

Change the child call in `setup.sh` to:

```bash
    "$SCRIPT_DIR/$name/deploy.sh" --dotfiles-setup-child
```

Keep core environment activation after the successful child exactly where it is.

- [ ] **Step 6: Add the local Unix guard to every component**

In `agents/deploy.sh`, after `SCRIPT_DIR`, add:

```bash
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    printf 'Error: direct invocation of agents/deploy.sh is unsupported. Run: %s/setup.sh agents\n' "$REPO_ROOT" >&2
    exit 2
fi
shift
```

In `core/deploy.sh`, after `SCRIPT_DIR`, add:

```bash
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    printf 'Error: direct invocation of core/deploy.sh is unsupported. Run: %s/setup.sh core\n' "$REPO_ROOT" >&2
    exit 2
fi
shift
```

Move `tmux/deploy.sh` path calculation before its tmux probe and make the opening:

```bash
#!/bin/bash
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &> /dev/null && pwd -P)
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    printf 'Error: direct invocation of tmux/deploy.sh is unsupported. Run: %s/setup.sh tmux\n' "$REPO_ROOT" >&2
    exit 2
fi
shift

# Install tmux
```

Remove the old later `SCRIPT_DIR` assignment; leave install/copy behavior unchanged.

In `uv/deploy.sh`, before `LOCAL_BIN`, add:

```bash
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    printf 'Error: direct invocation of uv/deploy.sh is unsupported. Run: %s/setup.sh uv\n' "$REPO_ROOT" >&2
    exit 2
fi
shift
```

In `vim/deploy.sh`, keep or add this complete path-and-guard block immediately after `SCRIPT_DIR` and before sourcing `core/env.sh`:

```bash
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    printf 'Error: direct invocation of vim/deploy.sh is unsupported. Run: %s/setup.sh vim\n' "$REPO_ROOT" >&2
    exit 2
fi
shift
```

In `zsh/deploy.sh`, after `SCRIPT_DIR`, add:

```bash
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    printf 'Error: direct invocation of zsh/deploy.sh is unsupported. Run: %s/setup.sh zsh\n' "$REPO_ROOT" >&2
    exit 2
fi
shift
```

- [ ] **Step 7: Verify the complete Unix matrix**

Run:

```bash
bash -n setup.sh agents/deploy.sh core/deploy.sh tmux/deploy.sh uv/deploy.sh vim/deploy.sh zsh/deploy.sh \
    tests/deploy_entrypoint_test.sh tests/setup_test.sh tests/core_deploy_test.sh \
    tests/uv_deploy_test.sh tests/vim_deploy_test.sh tests/zsh_editor_test.sh

for test in tests/*_test.sh; do
    bash "$test"
done
```

Expected final lines include:

```text
Unix deployment entrypoint tests passed
core deploy tests passed
setup tests passed
uv deploy tests passed
vim deploy tests passed
zsh editor tests passed
```

- [ ] **Step 8: Commit the Unix contract**

```bash
git add setup.sh agents/deploy.sh core/deploy.sh tmux/deploy.sh uv/deploy.sh vim/deploy.sh zsh/deploy.sh
git add tests/deploy_entrypoint_test.sh tests/setup_test.sh tests/core_deploy_test.sh tests/uv_deploy_test.sh tests/vim_deploy_test.sh
git commit -m "feat: guard Unix component deployers"
```

### Task 3: Enforce the Windows Setup-Child Contract

**Files:**
- Create: `tests/deploy_entrypoint_test.ps1`
- Modify: `setup.ps1:45-55`
- Modify: `agents/deploy.ps1:1-3`
- Modify: `core/deploy.ps1:1-9`
- Modify: `uv/deploy.ps1:1-4`
- Modify: `vim/deploy.ps1:1-10`
- Modify: `tests/setup_test.ps1`
- Modify: `tests/core_deploy_test.ps1`
- Modify: `tests/uv_deploy_test.ps1:88-134`
- Modify: `tests/vim_deploy_test.ps1:555-590,671-690`

**Interfaces:**
- Consumes: optional typed switch `[switch]$DotfilesSetupChild`, which must be true.
- Produces: accepted local child context before existing component behavior.
- Preserves: `[ValidateSet("User", "Process")] [string]$EnvironmentTarget = "User"` on core and Vim.
- Rejects: missing or explicitly false context with exit `2` and `& "<repo-root>\setup.ps1" <component>` guidance.

- [ ] **Step 1: Create the failing PowerShell direct-entrypoint suite**

Create `tests/deploy_entrypoint_test.ps1` with:

```powershell
$ErrorActionPreference = "Stop"

$rootDir = Split-Path $PSScriptRoot -Parent
$powerShellCommand = Get-Command powershell -CommandType Application -ErrorAction Stop
$suiteRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("dotfiles-entrypoint-test-" + [guid]::NewGuid().ToString("N"))
$harness = Join-Path $suiteRoot "harness.ps1"
$utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false

function Fail([string]$message) {
    throw "FAIL: $message"
}

function Assert-Equal($expected, $actual, [string]$message) {
    if ($expected -ne $actual) {
        Fail "$message. Expected '$expected', got '$actual'"
    }
}

$harnessSource = @'
param(
    [Parameter(Mandatory = $true)][string]$Deployer,
    [Parameter(Mandatory = $true)][string]$Component,
    [Parameter(Mandatory = $true)][string]$TestHome,
    [Parameter(Mandatory = $true)][string]$MutationLog,
    [switch]$FalseContext
)

$ErrorActionPreference = "Stop"
Set-Variable -Name HOME -Value $TestHome -Scope Global -Force
$env:USERPROFILE = $TestHome
$env:LOCALAPPDATA = Join-Path $TestHome "AppData\Local"
$env:Path = "$env:SystemRoot\System32;$env:SystemRoot"

function global:Write-DotfilesMutation([string]$name) {
    [System.IO.File]::AppendAllText($MutationLog, $name + [System.Environment]::NewLine)
    throw "mutation tripwire: $name"
}
function global:New-Item { Write-DotfilesMutation "New-Item" }
function global:Copy-Item { Write-DotfilesMutation "Copy-Item" }
function global:Invoke-WebRequest { Write-DotfilesMutation "Invoke-WebRequest" }
function global:Get-Command { Write-DotfilesMutation "Get-Command" }
function global:New-TemporaryFile { Write-DotfilesMutation "New-TemporaryFile" }
function global:Set-Content { Write-DotfilesMutation "Set-Content" }
function global:Set-Item { Write-DotfilesMutation "Set-Item" }
function global:git { Write-DotfilesMutation "git" }
function global:scoop { Write-DotfilesMutation "scoop" }

switch ($Component) {
    "core" {
        if ($FalseContext) { . $Deployer -DotfilesSetupChild:$false -EnvironmentTarget Process }
        else { . $Deployer -EnvironmentTarget Process }
    }
    "vim" {
        if ($FalseContext) { . $Deployer -DotfilesSetupChild:$false -EnvironmentTarget Process }
        else { . $Deployer -EnvironmentTarget Process }
    }
    default {
        if ($FalseContext) { . $Deployer -DotfilesSetupChild:$false }
        else { . $Deployer }
    }
}
'@

New-Item -ItemType Directory -Path $suiteRoot -Force | Out-Null
[System.IO.File]::WriteAllText($harness, $harnessSource, $utf8NoBom)

try {
    $deployers = Get-ChildItem -Path "$rootDir\*\deploy.ps1"
    foreach ($deployer in $deployers) {
        $component = $deployer.Directory.Name
        foreach ($falseContext in @($false, $true)) {
            $caseName = if ($falseContext) { "false" } else { "missing" }
            $caseRoot = Join-Path $suiteRoot "$component-$caseName"
            $home = Join-Path $caseRoot "home"
            $mutationLog = Join-Path $caseRoot "mutations.log"
            $stdout = Join-Path $caseRoot "stdout.log"
            $stderr = Join-Path $caseRoot "stderr.log"
            New-Item -ItemType Directory -Path $home -Force | Out-Null
            [System.IO.File]::WriteAllText($mutationLog, "", $utf8NoBom)

            $arguments = @(
                "-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
                "-File", $harness,
                "-Deployer", $deployer.FullName,
                "-Component", $component,
                "-TestHome", $home,
                "-MutationLog", $mutationLog
            )
            if ($falseContext) { $arguments += "-FalseContext" }

            $previousPreference = $ErrorActionPreference
            try {
                $ErrorActionPreference = "Continue"
                & $powerShellCommand.Source @arguments > $stdout 2> $stderr
                $exitCode = $LASTEXITCODE
            } finally {
                $ErrorActionPreference = $previousPreference
            }
            $stdoutText = [System.IO.File]::ReadAllText($stdout)
            $stderrText = [System.IO.File]::ReadAllText($stderr).Trim()
            $expected = "Error: direct invocation of $component\deploy.ps1 is unsupported. Run: & `"$(Join-Path $rootDir 'setup.ps1')`" $component"

            Assert-Equal 2 $exitCode "$component $caseName context returned the wrong status"
            Assert-Equal "" $stdoutText "$component $caseName context wrote to stdout"
            Assert-Equal $expected $stderrText "$component $caseName context omitted exact setup guidance"
            Assert-Equal "" ([System.IO.File]::ReadAllText($mutationLog)) "$component $caseName context reached a mutation tripwire"
            $homeEntries = @(Get-ChildItem -LiteralPath $home -Force -ErrorAction SilentlyContinue)
            Assert-Equal 0 $homeEntries.Count "$component $caseName context changed its temporary HOME"
        }
    }
} finally {
    Remove-Item -Path $suiteRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "Windows deployment entrypoint tests passed"
```

- [ ] **Step 2: Make Windows setup fixtures require the switch and add missing matrix cases**

In `Add-Deployer`, prepend the context contract once so every current and future synthetic deployer receives it. Replace the direct `$source` write with:

```powershell
$contextPrologue = @'
param([switch]$DotfilesSetupChild)
if (-not $DotfilesSetupChild) { exit 97 }
'@
$guardedSource = $contextPrologue + [System.Environment]::NewLine + $source
[System.IO.File]::WriteAllText((Join-Path $directory "deploy.ps1"), $guardedSource, $utf8NoBom)
```

Do not repeat the prologue in individual source here-strings. This keeps the `param` block as the first statement in every generated `deploy.ps1`, including logging, PATH, handled-failure, and explicit-failure fixtures.

Add these tests:

```powershell
function Test-FullDeploymentRunsEveryTargetOnceWithCoreFirst {
    $fixture = New-SetupFixture
    Add-LoggingDeployer -Fixture $fixture -Name "vim"
    Add-LoggingDeployer -Fixture $fixture -Name "agents"

    $result = Invoke-SetupFixture -Fixture $fixture
    $lines = @([System.IO.File]::ReadAllLines($fixture.Log))

    Assert-Equal 0 $result.ExitCode "full setup fixture should succeed"
    Assert-Equal "core" $lines[0] "full setup did not start with core"
    Assert-Equal "uv" $lines[1] "full setup did not run uv second"
    foreach ($target in @("core", "uv", "vim", "agents")) {
        Assert-Equal 1 @($lines | Where-Object { $_ -eq $target }).Count "$target did not run exactly once"
    }
}

function Test-UnknownTargetFailsBeforeDeployment {
    $fixture = New-SetupFixture
    $result = Invoke-SetupFixture -Fixture $fixture -Targets @("missing")

    if ($result.ExitCode -eq 0) { Fail "unknown target succeeded" }
    Assert-Contains $result.Output "unknown config 'missing'" "unknown-target error was not explicit"
    if ([System.IO.File]::Exists($fixture.Log)) {
        Assert-Equal "" ([System.IO.File]::ReadAllText($fixture.Log)) "deployment started for an unknown target"
    }
}

function Test-UvFailureStopsSelectedTargets {
    $fixture = New-SetupFixture
    $source = @'
[System.IO.File]::AppendAllText($env:DEPLOY_LOG, "uv" + [System.Environment]::NewLine)
exit 32
'@
    Add-Deployer -Fixture $fixture -Name "uv" -Source $source
    Add-LoggingDeployer -Fixture $fixture -Name "vim"

    $result = Invoke-SetupFixture -Fixture $fixture -Targets @("vim")
    $log = Read-DeployLog $fixture

    if ($result.ExitCode -eq 0) { Fail "uv child exit 32 was reported as success" }
    Assert-Contains $result.Output "Deployment failed for uv with exit code 32" "setup omitted the uv child exit code"
    Assert-Equal (@("core", "uv") -join [System.Environment]::NewLine) $log "selected target ran after uv failure"
}
```

Invoke them in the suite's `try` block.

- [ ] **Step 3: Deliberately authorize existing PowerShell component fixtures**

In `tests/core_deploy_test.ps1`, change each runtime deploy call to:

```powershell
& $deployScript -DotfilesSetupChild -EnvironmentTarget Process
```

In the generated uv harness in `tests/uv_deploy_test.ps1`, change:

```powershell
. $DeployPath
```

to:

```powershell
. $DeployPath -DotfilesSetupChild
```

In `Invoke-IsolatedVimDeploy`, change the call to:

```powershell
& $script:DeployScript -DotfilesSetupChild -EnvironmentTarget Process 2>&1 | ForEach-Object {
```

In the unsupported environment-target test, call:

```powershell
& $script:DeployScript -DotfilesSetupChild -EnvironmentTarget Machine
```

- [ ] **Step 4: Run Windows contract tests and confirm RED**

Run PowerShell 5.1:

```bash
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/deploy_entrypoint_test.ps1")"
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/setup_test.ps1")"
```

Expected: both commands exit nonzero because component deployers do not guard context and setup does not pass the switch.

- [ ] **Step 5: Pass the switch from Windows setup**

Change the child invocation in `setup.ps1` to:

```powershell
    & $powerShellCommand.Source -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $deployer -DotfilesSetupChild
```

Do not change `$LASTEXITCODE` capture, failure throwing, or core environment activation.

- [ ] **Step 6: Add the local PowerShell guard to every component**

Make `agents/deploy.ps1` begin with:

```powershell
param([switch]$DotfilesSetupChild)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path $PSScriptRoot -Parent
$setupScript = Join-Path $repoRoot "setup.ps1"
if (-not $DotfilesSetupChild) {
    [Console]::Error.WriteLine("Error: direct invocation of agents\deploy.ps1 is unsupported. Run: & `"$setupScript`" agents")
    exit 2
}
```

Make `core/deploy.ps1` begin with:

```powershell
param(
    [switch]$DotfilesSetupChild,
    [ValidateSet("User", "Process")]
    [string]$EnvironmentTarget = "User"
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path $PSScriptRoot -Parent
$setupScript = Join-Path $repoRoot "setup.ps1"
if (-not $DotfilesSetupChild) {
    [Console]::Error.WriteLine("Error: direct invocation of core\deploy.ps1 is unsupported. Run: & `"$setupScript`" core")
    exit 2
}
```

Make `uv/deploy.ps1` begin with:

```powershell
param([switch]$DotfilesSetupChild)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path $PSScriptRoot -Parent
$setupScript = Join-Path $repoRoot "setup.ps1"
if (-not $DotfilesSetupChild) {
    [Console]::Error.WriteLine("Error: direct invocation of uv\deploy.ps1 is unsupported. Run: & `"$setupScript`" uv")
    exit 2
}
```

Extend the existing `vim/deploy.ps1` parameter block and make its complete opening:

```powershell
param(
    [switch]$DotfilesSetupChild,
    [ValidateSet("User", "Process")]
    [string]$EnvironmentTarget = "User"
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path $PSScriptRoot -Parent
$setupScript = Join-Path $repoRoot "setup.ps1"
if (-not $DotfilesSetupChild) {
    [Console]::Error.WriteLine("Error: direct invocation of vim\deploy.ps1 is unsupported. Run: & `"$setupScript`" vim")
    exit 2
}
```

Do not make the switch mandatory in parameter metadata; missing context must reach the custom error without prompting.

- [ ] **Step 7: Verify PowerShell syntax and the full Windows matrix**

Run these Windows PowerShell 5.1 commands:

```bash
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/deploy_entrypoint_test.ps1")"
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/core_deploy_test.ps1")"
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/setup_test.ps1")"
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/uv_deploy_test.ps1")"
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/vim_deploy_test.ps1")"
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/core_deploy_test.ps1")" -ParseOnly
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/vim_deploy_test.ps1")" -ParseOnly
```

Expected: all exit `0`, with entrypoint, core, setup, uv, and Vim success summaries. UNC-current-directory warnings from `cmd.exe` are allowed.

- [ ] **Step 8: Commit the Windows contract**

```bash
git add setup.ps1 agents/deploy.ps1 core/deploy.ps1 uv/deploy.ps1 vim/deploy.ps1
git add tests/deploy_entrypoint_test.ps1 tests/setup_test.ps1 tests/core_deploy_test.ps1 tests/uv_deploy_test.ps1 tests/vim_deploy_test.ps1
git commit -m "feat: guard Windows component deployers"
```

### Task 4: Align Current Documentation and Verify the Complete Contract

**Files:**
- Modify: `README.md:3-11,31-43,63-81`
- Modify: `vim/DEPLOYMENT_TASKS.md:19-27`
- Test: `tests/vim_deploy_test.sh:1568-1605`

**Interfaces:**
- Produces: one public deployment interface, with component deployers described as internal implementation files.
- Preserves: merged Unix alias descriptions in `README.md:67,115-127` and `vim/DEPLOYMENT_TASKS.md:20,26`.
- Preserves: dated core and alias specs/plans as historical records.

- [ ] **Step 1: Add failing current-document assertions**

In `tests/vim_deploy_test.sh`, add:

```bash
test_readme_documents_setup_only_entrypoints() {
    local readme="$ROOT_DIR/README.md"

    assert_contains "$readme" 'the only supported public deployment entrypoints'
    assert_contains "$readme" 'Component deploy scripts are internal implementation files'
    assert_not_contains "$readme" 'Making the top-level setup entrypoints the only supported public interface is deferred'
    assert_not_contains "$readme" 'or the sibling uv deployer'
    assert_contains "$readme" 'not a full deployment entrypoint'
    assert_contains "$readme" 'Top-level setup activates this policy immediately'
    assert_contains "$readme" 'after top-level setup has deployed the core uv component'
    assert_not_contains "$readme" '`vim/deploy.sh` expects network access'
}

test_current_deployment_decisions_complete_issue_3() {
    local tasks="$ROOT_DIR/vim/DEPLOYMENT_TASKS.md"

    assert_contains "$tasks" '`setup.sh` and `setup.ps1` are the only supported public deployment entrypoints.'
    assert_contains "$tasks" 'Direct component invocation is rejected before probes or mutation.'
    assert_not_contains "$tasks" 'defer direct component-call enforcement to issue #3'
    assert_not_contains "$tasks" 'Direct component invocation remains technically possible until issue #3 is implemented.'
    assert_contains "$tasks" 'current top-level setup process'
    assert_contains "$tasks" 'editor and command-alias block'
}
```

Invoke both near the end of the suite.

- [ ] **Step 2: Run the documentation assertions and confirm RED**

Run:

```bash
bash tests/vim_deploy_test.sh
```

Expected: nonzero because README and the current decision file still call setup merely canonical and defer issue #3.

- [ ] **Step 3: Update README without erasing alias behavior**

Change the repository description to say per-config deploy scripts are internal:

```markdown
A collection of personal dotfiles with internal per-config deploy scripts. Each subdirectory holds one config (uv, vim, tmux, agents, ...) and its own `deploy.sh` (Linux/macOS) and/or `deploy.ps1` (Windows).
```

Replace the opening deployment paragraphs with:

```markdown
The top-level `setup.sh` (Linux/macOS) and `setup.ps1` (Windows) are the only supported public deployment entrypoints. They discover every subdirectory containing a deploy script and run them. Pass config names as arguments for selective deployment.

Every run deploys its ordered core configs, `core` and then `uv`, before any selected configs. After `core` succeeds, setup activates the same core environment policy in the current deployment process so uv and every later deployer can resolve executables from the user-local binary directory. Core deploy scripts must exit quickly when their state is already current.

Component deploy scripts are internal implementation files. Direct invocation is rejected before tool probes, installation, network access, or configuration mutation, with an error naming the corresponding top-level setup command.
```

In the Core section, replace `Canonical setup activates this policy immediately` with `Top-level setup activates this policy immediately`.

In the Windows Vim paragraph, replace:

```markdown
It resolves uv from `PATH`, `$HOME\.local\bin`, or the sibling uv deployer,
```

with:

```markdown
It resolves and proves uv from `PATH` or `$HOME\.local\bin`, after top-level setup has deployed the core uv component,
```

Clarify the elevated helper sentence without presenting it as deployment:

```markdown
Program installation may require elevation; [deploy_install_vim_nvim.ps1](vim/deploy_install_vim_nvim.ps1) remains an internal prerequisite installer helper, not a full deployment entrypoint.
```

In Troubleshooting, replace the subject `` `vim/deploy.sh` expects network access `` with `The Vim deployment component expects network access`; keep the existing `./setup.sh vim` recovery command.

Preserve verbatim the merged Unix alias explanations in the Linux Vim and Zsh sections.

- [ ] **Step 4: Update the current Vim deployment decisions surgically**

Replace the issue-3 checklist item with:

```markdown
- [x] Make `setup.sh` and `setup.ps1` the only supported public deployment entrypoints and reject direct component calls before probes or mutation. Issue: https://github.com/huweiATgithub/dotfiles/issues/3
```

Replace only the setup/direct-call decision with:

```markdown
- `setup.sh` and `setup.ps1` are the only supported public deployment entrypoints. Direct component invocation is rejected before probes or mutation. The error names the corresponding setup command.
```

In the checked core/PATH item, replace only `current canonical setup process` with `current top-level setup process`.

Do not alter the adjacent checked item describing Unix aliases or the current decision naming the `editor and command-alias block`.

- [ ] **Step 5: Run the complete final verification matrix**

Run every Bash suite and syntax check:

```bash
bash -n setup.sh agents/deploy.sh core/deploy.sh tmux/deploy.sh uv/deploy.sh vim/deploy.sh zsh/deploy.sh \
    tests/deploy_entrypoint_test.sh tests/setup_test.sh tests/core_deploy_test.sh \
    tests/uv_deploy_test.sh tests/vim_deploy_test.sh tests/zsh_editor_test.sh

for test in tests/*_test.sh; do
    bash "$test"
done
```

Rerun the full Windows PowerShell 5.1 matrix against this checkout:

```bash
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/deploy_entrypoint_test.ps1")"
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/core_deploy_test.ps1")"
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/setup_test.ps1")"
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/uv_deploy_test.ps1")"
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/vim_deploy_test.ps1")"
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/core_deploy_test.ps1")" -ParseOnly
cmd.exe /c powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(wslpath -w "$PWD/tests/vim_deploy_test.ps1")" -ParseOnly
```

Run repository checks:

```bash
git diff --check
git status --short
```

Expected:

- all Bash and PowerShell suites exit `0`;
- no live setup command was run;
- `git diff --check` is silent;
- `git status --short` lists only Task 4 documentation/test changes before commit.

- [ ] **Step 6: Inspect the final implementation diff against scope**

Run:

```bash
git diff --stat HEAD~3
git diff HEAD~3 -- setup.sh setup.ps1 vim/deploy.sh vim/deploy.ps1 README.md vim/DEPLOYMENT_TASKS.md
rg -n "dotfiles-setup-child|DotfilesSetupChild" setup.sh setup.ps1 agents core tmux uv vim zsh tests
rg -n "uv/deploy" vim/deploy.sh vim/deploy.ps1
```

Expected:

- setup passes one platform-native private context;
- all ten component deployers guard it locally;
- the final `rg "uv/deploy"` over Vim deployers returns no matches;
- merged Unix alias lines remain present;
- no historical spec/plan file changed.

- [ ] **Step 7: Commit current documentation**

```bash
git add README.md vim/DEPLOYMENT_TASKS.md tests/vim_deploy_test.sh
git commit -m "docs: make setup the deployment interface"
```

- [ ] **Step 8: Confirm the branch is ready for integration**

Run:

```bash
git status --short --branch
git log --oneline --decorate -8
```

Expected: clean working tree with the four task commits above current base. Do not push unless the user separately requests publication; current `main` may already be ahead of `origin/main` by unrelated commits.
