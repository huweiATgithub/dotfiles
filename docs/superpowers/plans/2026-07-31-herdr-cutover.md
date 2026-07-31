# Herdr Cutover Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the repository's tmux deployment with a verified Herdr configuration and Zsh `hr` workspace workflow backed by a Core-installed `jaq`.

**Architecture:** Core installs `jaq` through focused Unix and Windows libraries that share one pinned checksum manifest. Full Unix setup orders Zsh before Herdr, while `herdr/deploy.sh` atomically owns the active config and one Zsh block implementing label-based workspace creation. README becomes the migration record before the tmux deployment files are deleted.

**Tech Stack:** Bash, Zsh, PowerShell 5.1-compatible syntax, TOML, `jaq` 3.1.0, Herdr 0.7.5, fixture-driven shell tests.

## Global Constraints

- Preserve unrelated `.agents/` and `skills-lock.json` worktree content; never stage them.
- Treat current changes in `README.md`, `tmux/.tmux.conf`, `herdr/`, and `tests/herdr_deploy_test.sh` as in-scope cutover work, but inspect each diff before staging.
- Do not run setup or any deployer against the real home directory, and do not mutate the current Herdr session.
- Do not uninstall tmux, change live `~/.tmux.conf`, or alter machine-local `tm`, `tmc`, or `tmo` aliases.
- `hr` is Zsh-only and operates on the default Herdr session.
- Selective `./setup.sh herdr` runs `core`, `uv`, and `herdr`; it does not run the full Zsh component.
- Full Unix order is `core`, `uv`, `zsh`, then remaining discovered components in discovery order.
- Install `jaq` 3.1.0 only from pinned GitHub Release URLs and repository-pinned SHA-256 values; never query a latest-release endpoint.
- Reuse an executable Core-owned or PATH-provided `jaq` without replacing or version-pinning it.
- Unsupported platforms fail before download; failed downloads and checksums never replace the final target.
- Keep `herdr/config.toml` limited to the five approved active values.
- Deduplicate by `basename "$PWD" | tr . _`, normalizing existing workspace labels the same way; never deduplicate by cwd.
- A duplicate warns and returns nonzero without create, focus, or attach.
- Inside Herdr, `hr` never launches a nested UI.
- Outside Herdr, a stopped server is handled only by bare `herdr`; do not add detached-server startup or polling.

## File Structure

- Create `core/jaq-v3.1.0.sha256`: supported release assets and digests.
- Create `core/jaq.sh`: Unix platform, manifest, checksum, and atomic install operations.
- Create `core/jaq.ps1`: Windows platform, manifest, checksum, and atomic install operations.
- Modify `core/deploy.sh`, `core/deploy.ps1`, and their tests to install or reuse `jaq`.
- Modify `setup.sh` and `tests/setup_test.sh` for full-run-only Zsh ordering.
- Modify `herdr/config.toml`, `herdr/deploy.sh`, and `tests/herdr_deploy_test.sh` for active config, managed Zsh ownership, and `hr`.
- Modify `README.md` to own the migration record.
- Delete `tmux/deploy.sh` and `tmux/.tmux.conf` after the record exists.

---

### Task 1: Install pinned `jaq` from Windows Core

**Files:**
- Create: `core/jaq.ps1`
- Create: `core/jaq-v3.1.0.sha256`
- Modify: `core/deploy.ps1:7-24`
- Modify: `tests/core_deploy_test.ps1:8-22,42-98`

**Interfaces:**
- Produces the shared two-column checksum manifest plus `Get-DotfilesJaqAsset`, `Get-DotfilesJaqDigest`, and `Install-DotfilesJaq`.
- `Install-DotfilesJaq` accepts injectable `CommandResolver`, `Downloader`, `Hasher`, and `Mover` scriptblocks for network-free failure tests.

- [ ] **Step 1: Write failing Windows mapping tests**

Add `core/jaq.ps1` to the `-ParseOnly` file list, dot-source it in runtime mode, and assert:

```powershell
$manifest = Join-Path $rootDir "core\jaq-v3.1.0.sha256"
$asset = Get-DotfilesJaqAsset -Architecture "X64"
Assert-Equal "jaq-x86_64-pc-windows-msvc.exe" $asset "Windows x64 asset mismatch"
Assert-Equal `
    "8f4acdbd567f5f4615d95c64b0409f6d73d1597a8b1d847efae50aeacde5a43a" `
    (Get-DotfilesJaqDigest -ManifestPath $manifest -Asset $asset) `
    "Windows x64 digest mismatch"
```

Call `Get-DotfilesJaqAsset -Architecture Arm64` in a try/catch and assert it throws before any downloader can run.

- [ ] **Step 2: Run Windows tests and confirm RED**

```bash
cmd.exe /c powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File "$(wslpath -w "$PWD/tests/core_deploy_test.ps1")" -ParseOnly
cmd.exe /c powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File "$(wslpath -w "$PWD/tests/core_deploy_test.ps1")"
```

Expected: FAIL because `core/jaq.ps1` and its checksum manifest do not exist.

- [ ] **Step 3: Create the pinned manifest**

Create `core/jaq-v3.1.0.sha256` with these exact lines:

```text
093d741fdd262467f33a4c326acf989e05b03e36677ba190220ca6798326be86  jaq-x86_64-unknown-linux-gnu
e860b9d74cdc5a55327415ba7b7897843dbfb74aa2d1ebfe15f27102848104ea  jaq-x86_64-unknown-linux-musl
80fbbb82008d5f4dd3bb378740faf784445184429f2ba082e6b1fbf76360c251  jaq-aarch64-unknown-linux-gnu
7ef31a6f506e23be8ffee1116a4764b8761628432928aea4db2e9b8a22c28999  jaq-x86_64-apple-darwin
56dd7006a4d8d9d5a0b599fba844e94fc9c4013551a0c997cf93e0950dd3736d  jaq-aarch64-apple-darwin
8f4acdbd567f5f4615d95c64b0409f6d73d1597a8b1d847efae50aeacde5a43a  jaq-x86_64-pc-windows-msvc.exe
```

- [ ] **Step 4: Implement the Windows installer library**

Create PowerShell 5.1-compatible `core/jaq.ps1` with these signatures:

```powershell
function Get-DotfilesJaqAsset {
    param([Parameter(Mandatory = $true)][string]$Architecture)
    if ($Architecture -eq "X64") { return "jaq-x86_64-pc-windows-msvc.exe" }
    throw "unsupported jaq platform: Windows $Architecture"
}

function Get-DotfilesJaqDigest {
    param(
        [Parameter(Mandatory = $true)][string]$ManifestPath,
        [Parameter(Mandatory = $true)][string]$Asset
    )
    $matches = @()
    foreach ($line in [System.IO.File]::ReadAllLines($ManifestPath)) {
        $parts = @($line -split "\s+" | Where-Object { $_ -ne "" })
        if ($parts.Count -eq 2 -and $parts[1] -eq $Asset) { $matches += $parts[0] }
    }
    if ($matches.Count -ne 1 -or $matches[0] -notmatch "^[0-9a-f]{64}$") {
        throw "expected exactly one valid digest for $Asset in $ManifestPath"
    }
    return $matches[0]
}
```

Implement `Install-DotfilesJaq` with parameters `LocalBin`, `ManifestPath`, optional `Architecture`, and the three scriptblocks. Defaults must use:

```powershell
[System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
Get-Command jaq -CommandType Application -ErrorAction SilentlyContinue
Invoke-WebRequest -UseBasicParsing -Uri $Uri -OutFile $OutFile
(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
```

Implement the operation with this body:

```powershell
$DotfilesJaqVersion = "3.1.0"

function Install-DotfilesJaq {
    param(
        [Parameter(Mandatory = $true)][string]$LocalBin,
        [Parameter(Mandatory = $true)][string]$ManifestPath,
        [string]$Architecture = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString(),
        [scriptblock]$CommandResolver = {
            param($Name)
            Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue
        },
        [scriptblock]$Downloader = {
            param($Uri, $OutFile)
            Invoke-WebRequest -UseBasicParsing -Uri $Uri -OutFile $OutFile
        },
        [scriptblock]$Hasher = {
            param($Path)
            (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
        },
        [scriptblock]$Mover = {
            param($Stage, $Target)
            if (Test-Path -LiteralPath $Target -PathType Leaf) {
                [System.IO.File]::Replace($Stage, $Target, $null)
            } else {
                [System.IO.File]::Move($Stage, $Target)
            }
        }
    )

    $target = Join-Path $LocalBin "jaq.exe"
    if (Test-Path -LiteralPath $target -PathType Leaf) {
        Write-Host "jaq already installed at $target"
        return
    }
    if (& $CommandResolver "jaq") {
        Write-Host "jaq already available on PATH"
        return
    }

    $asset = Get-DotfilesJaqAsset -Architecture $Architecture
    $expected = Get-DotfilesJaqDigest -ManifestPath $ManifestPath -Asset $asset
    $uri = "https://github.com/01mf02/jaq/releases/download/v$DotfilesJaqVersion/$asset"
    New-Item -ItemType Directory -Path $LocalBin -Force | Out-Null
    $stage = Join-Path $LocalBin (".jaq." + [System.Guid]::NewGuid().ToString("N") + ".exe")
    try {
        & $Downloader $uri $stage
        if (-not (Test-Path -LiteralPath $stage -PathType Leaf)) {
            throw "jaq download did not create $stage"
        }
        $actual = [string](& $Hasher $stage)
        if (-not [string]::Equals($actual, $expected, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw "checksum mismatch for $asset"
        }
        & $Mover $stage $target
        Write-Host "Installed jaq $DotfilesJaqVersion to $target"
    }
    finally {
        Remove-Item -LiteralPath $stage -Force -ErrorAction SilentlyContinue
    }
}
```

- [ ] **Step 5: Wire Windows Core before persistence**

After the direct-invocation guard in `core/deploy.ps1`, dot-source `jaq.ps1`. After creating local bin and sourcing `env.ps1`, call:

```powershell
Install-DotfilesJaq `
    -LocalBin $dotfilesLocalBin `
    -ManifestPath (Join-Path $PSScriptRoot "jaq-v3.1.0.sha256")
```

Keep this before the user-scoped PATH write.

- [ ] **Step 6: Add injected Windows installer tests**

Create a downloader that writes `fixture-binary`, a hasher returning the pinned digest, and a resolver returning `$null`. Assert exact URL, final filename/content, one download, and no stage. Then remove the target and use a hasher returning 64 zeroes; assert throw, absent target, and no stage.

Use these injected dependencies for the success call:

```powershell
$downloadLog = New-Object System.Collections.Generic.List[string]
$resolver = { param($Name) return $null }
$downloader = {
    param($Uri, $OutFile)
    $downloadLog.Add($Uri)
    [System.IO.File]::WriteAllText($OutFile, "fixture-binary")
}
$hasher = { param($Path) return $expectedDigest }
Install-DotfilesJaq -LocalBin $localBin -ManifestPath $manifest -Architecture X64 `
    -CommandResolver $resolver -Downloader $downloader -Hasher $hasher
Assert-Equal "fixture-binary" ([System.IO.File]::ReadAllText((Join-Path $localBin "jaq.exe"))) "installed bytes differ"
Assert-Equal 1 $downloadLog.Count "download count mismatch"
Assert-True ($downloadLog[0] -like "*/v3.1.0/jaq-x86_64-pc-windows-msvc.exe") "URL was not pinned"
```

Add separate cases where an existing target or non-null resolver is paired with a throwing downloader; both must succeed without invoking it. Before legacy deployer tests, seed fixture `$HOME\.local\bin\jaq.exe` so those tests remain offline.

Invoke `Install-DotfilesJaq` with `Architecture=Arm64`, a resolver returning `$null`, and a downloader that increments a counter then throws. Assert the platform error and a zero download count.

Add a final-move failure case whose downloader writes the stage and then creates the target with `race-existing` bytes, while `Mover` throws. Assert those target bytes survive, the exception propagates, and the `finally` block removes the stage.

- [ ] **Step 7: Run Core regressions**

```bash
cmd.exe /c powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File "$(wslpath -w "$PWD/tests/core_deploy_test.ps1")" -ParseOnly
cmd.exe /c powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File "$(wslpath -w "$PWD/tests/core_deploy_test.ps1")"
bash tests/core_deploy_test.sh
```

Expected: all exit 0.

- [ ] **Step 8: Commit Windows Core support**

```bash
git add core/deploy.ps1 core/jaq.ps1 core/jaq-v3.1.0.sha256 tests/core_deploy_test.ps1
git commit -m "feat: install jaq from Windows core"
```

---

### Task 2: Install pinned `jaq` from Unix Core

**Files:**
- Reuse: `core/jaq-v3.1.0.sha256`
- Create: `core/jaq.sh`
- Modify: `core/deploy.sh:4-17,190-193`
- Modify: `tests/core_deploy_test.sh:4-12,20-154`

**Interfaces:**
- Produces `jaq_asset_name(os, arch, libc)`, `jaq_manifest_digest(manifest, asset)`, and `install_dotfiles_jaq(local_bin, manifest)`.
- Consumes the two-column checksum manifest produced by Task 1.

- [ ] **Step 1: Write failing mapping and manifest tests**

Add an executable `jaq` stub to the existing suite PATH so legacy rc tests stay offline. Then source `core/jaq.sh` and table-test these exact rows:

```text
Linux|x86_64|gnu|jaq-x86_64-unknown-linux-gnu|093d741fdd262467f33a4c326acf989e05b03e36677ba190220ca6798326be86
Linux|x86_64|musl|jaq-x86_64-unknown-linux-musl|e860b9d74cdc5a55327415ba7b7897843dbfb74aa2d1ebfe15f27102848104ea
Linux|aarch64|gnu|jaq-aarch64-unknown-linux-gnu|80fbbb82008d5f4dd3bb378740faf784445184429f2ba082e6b1fbf76360c251
Darwin|x86_64|none|jaq-x86_64-apple-darwin|7ef31a6f506e23be8ffee1116a4764b8761628432928aea4db2e9b8a22c28999
Darwin|arm64|none|jaq-aarch64-apple-darwin|56dd7006a4d8d9d5a0b599fba844e94fc9c4013551a0c997cf93e0950dd3736d
Windows|x86_64|none|jaq-x86_64-pc-windows-msvc.exe|8f4acdbd567f5f4615d95c64b0409f6d73d1597a8b1d847efae50aeacde5a43a
```

Use this assertion loop, plus rejection cases for Linux AArch64 musl and Darwin i686:

```bash
manifest="$ROOT_DIR/core/jaq-v3.1.0.sha256"
while IFS='|' read -r os arch libc expected digest; do
    assert_equals "$expected" "$(jaq_asset_name "$os" "$arch" "$libc")"
    assert_equals "$digest" "$(jaq_manifest_digest "$manifest" "$expected")"
done <<'EOF'
Linux|x86_64|gnu|jaq-x86_64-unknown-linux-gnu|093d741fdd262467f33a4c326acf989e05b03e36677ba190220ca6798326be86
Linux|x86_64|musl|jaq-x86_64-unknown-linux-musl|e860b9d74cdc5a55327415ba7b7897843dbfb74aa2d1ebfe15f27102848104ea
Linux|aarch64|gnu|jaq-aarch64-unknown-linux-gnu|80fbbb82008d5f4dd3bb378740faf784445184429f2ba082e6b1fbf76360c251
Darwin|x86_64|none|jaq-x86_64-apple-darwin|7ef31a6f506e23be8ffee1116a4764b8761628432928aea4db2e9b8a22c28999
Darwin|arm64|none|jaq-aarch64-apple-darwin|56dd7006a4d8d9d5a0b599fba844e94fc9c4013551a0c997cf93e0950dd3736d
Windows|x86_64|none|jaq-x86_64-pc-windows-msvc.exe|8f4acdbd567f5f4615d95c64b0409f6d73d1597a8b1d847efae50aeacde5a43a
EOF
```

- [ ] **Step 2: Run the test and confirm RED**

Run `bash tests/core_deploy_test.sh`.

Expected: FAIL because `core/jaq.sh` does not exist.

- [ ] **Step 3: Verify the shared pinned manifest**

Confirm `core/jaq-v3.1.0.sha256` has exactly the six digest/asset pairs from Step 1 and that no asset name occurs twice. Do not create a Unix-specific second manifest.

- [ ] **Step 4: Implement the Unix installer library**

Create a source-only `core/jaq.sh`. Its platform parser is exact and fail-closed:

```bash
DOTFILES_JAQ_VERSION=3.1.0

jaq_asset_name() {
    local os=$1 arch=$2 libc=$3
    case "$os:$arch:$libc" in
        Linux:x86_64:gnu | Linux:amd64:gnu) printf '%s\n' jaq-x86_64-unknown-linux-gnu ;;
        Linux:x86_64:musl | Linux:amd64:musl) printf '%s\n' jaq-x86_64-unknown-linux-musl ;;
        Linux:aarch64:gnu | Linux:arm64:gnu) printf '%s\n' jaq-aarch64-unknown-linux-gnu ;;
        Darwin:x86_64:none | Darwin:amd64:none) printf '%s\n' jaq-x86_64-apple-darwin ;;
        Darwin:aarch64:none | Darwin:arm64:none) printf '%s\n' jaq-aarch64-apple-darwin ;;
        Windows:x86_64:none) printf '%s\n' jaq-x86_64-pc-windows-msvc.exe ;;
        *)
            printf 'Error: unsupported jaq platform: %s %s %s\n' "$os" "$arch" "$libc" >&2
            return 1
            ;;
    esac
}
```

Complete the library with:

```bash
detect_linux_libc() {
    local output
    output=$(ldd --version 2>&1 || true)
    case "$output" in
        *musl*) printf '%s\n' musl ;;
        *GNU* | *GLIBC* | *glibc*) printf '%s\n' gnu ;;
        *) printf 'Error: unsupported or unrecognized Linux libc\n' >&2; return 1 ;;
    esac
}

resolve_jaq_asset() {
    local os arch libc=none
    os=$(uname -s)
    arch=$(uname -m)
    if [ "$os" = Linux ]; then libc=$(detect_linux_libc); fi
    jaq_asset_name "$os" "$arch" "$libc"
}

jaq_manifest_digest() {
    local manifest=$1 asset=$2 digest
    if ! digest=$(awk -v asset="$asset" '
        $2 == asset { count++; digest = $1 }
        END {
            if (count == 1 && length(digest) == 64 && digest !~ /[^0-9a-f]/) print digest
            else exit 1
        }
    ' "$manifest"); then
        printf 'Error: expected exactly one valid digest for %s in %s\n' "$asset" "$manifest" >&2
        return 1
    fi
    printf '%s\n' "$digest"
}

sha256_file() {
    local file=$1
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$file" | awk '{ print $1 }'
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$file" | awk '{ print $1 }'
    else
        printf 'Error: sha256sum or shasum is required to install jaq\n' >&2
        return 1
    fi
}

install_dotfiles_jaq() {
    local local_bin=$1 manifest=$2 target="$1/jaq"
    local asset expected actual url stage jaq_path
    if [ -x "$target" ]; then printf 'jaq already installed at %s\n' "$target"; return; fi
    jaq_path=$(type -P jaq 2>/dev/null || true)
    if [ -n "$jaq_path" ] && [ -x "$jaq_path" ]; then
        printf 'jaq already available at %s\n' "$jaq_path"
        return
    fi
    asset=$(resolve_jaq_asset)
    expected=$(jaq_manifest_digest "$manifest" "$asset")
    url="https://github.com/01mf02/jaq/releases/download/v$DOTFILES_JAQ_VERSION/$asset"
    mkdir -p "$local_bin"
    stage=$(mktemp "$local_bin/.jaq.XXXXXX")
    if ! curl -fL --retry 3 -o "$stage" "$url"; then rm -f -- "$stage"; return 1; fi
    if ! actual=$(sha256_file "$stage"); then rm -f -- "$stage"; return 1; fi
    if [ "$actual" != "$expected" ]; then
        printf 'Error: checksum mismatch for %s\n' "$asset" >&2
        rm -f -- "$stage"
        return 1
    fi
    if ! chmod 0755 "$stage" || ! mv -f -- "$stage" "$target"; then
        rm -f -- "$stage"
        return 1
    fi
    printf 'Installed jaq %s to %s\n' "$DOTFILES_JAQ_VERSION" "$target"
}
```

This resolves the platform before curl and never streams directly to the final path.

- [ ] **Step 5: Wire Core before rc mutation**

After `core/deploy.sh` rejects direct invocation, source `core/jaq.sh` and set the manifest path. Replace its tail with:

```bash
LOCAL_BIN="$HOME/.local/bin"
mkdir -p "$LOCAL_BIN"
install_dotfiles_jaq "$LOCAL_BIN" "$SCRIPT_DIR/jaq-v3.1.0.sha256"
deploy_file "$SOURCE_ENV" "$TARGET_ENV"
deploy_block "$BASHRC"
deploy_block "$ZSHENV"
```

- [ ] **Step 6: Add installer transition tests**

Use case-specific fake `uname`, `ldd`, `curl`, and checksum commands. Assert all of these, including exit status and bytes:

- matching digest installs executable fixture bytes and logs the exact v3.1.0 URL;
- second call and PATH-provided `jaq` never call the downloader;
- unsupported platform fails while a curl tripwire remains untouched;
- missing or duplicate manifest entry fails before curl;
- curl failure, missing hash tool, checksum mismatch, chmod failure, and mv failure preserve a seeded non-executable target and leave no `.jaq.*` staging file.

The checksum mismatch assertion is:

```bash
cmp -s "$saved_target" "$local_bin/jaq" || fail "checksum mismatch replaced target bytes"
assert_equals 0 "$(find "$local_bin" -name '.jaq.*' | wc -l)"
```

- [ ] **Step 7: Run Unix Core verification**

```bash
bash -n core/deploy.sh core/jaq.sh tests/core_deploy_test.sh
bash tests/core_deploy_test.sh
```

Expected: exit 0 and `core deploy tests passed`.

- [ ] **Step 8: Commit Unix Core support**

```bash
git add core/deploy.sh core/jaq.sh tests/core_deploy_test.sh
git commit -m "feat: install jaq from Unix core"
```

---

### Task 3: Order Zsh first in full Unix setup

**Files:**
- Modify: `setup.sh:3-62`
- Modify: `tests/setup_test.sh:20-70,191-224`

**Interfaces:**
- Produces `FULL_DEPLOY_TARGETS=(zsh)`, consumed only when no explicit targets are passed.
- Preserves `CORE_TARGETS=(core uv)`, explicit-target order, deduplication, and immediate Core environment activation.

- [ ] **Step 1: Write failing full/selective ordering tests**

Make the fixture create deployers for `core uv zsh vim agents herdr`. Change the full-run expectation to:

```bash
assert_equals $'core\nuv\nzsh\nagents\nherdr\nvim' "$(cat "$tmp/deploy.log")"
```

Add:

```bash
test_setup_does_not_add_zsh_to_selected_deploy() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    make_setup_fixture "$tmp"
    DEPLOY_LOG="$tmp/deploy.log" "$tmp/setup.sh" herdr >/dev/null
    assert_equals $'core\nuv\nherdr' "$(cat "$tmp/deploy.log")"
}
```

Add a full-run fixture where Zsh exits 34 and assert status 34 plus log `core`, `uv`, `zsh` only.

- [ ] **Step 2: Run the setup test and confirm RED**

Run `bash tests/setup_test.sh`.

Expected: FAIL because discovered `agents` and `herdr` currently precede `zsh`.

- [ ] **Step 3: Implement full-run-only ordering**

Add after `CORE_TARGETS`:

```bash
FULL_DEPLOY_TARGETS=(zsh)
```

Replace the no-argument branch with:

```bash
else
    for name in "${FULL_DEPLOY_TARGETS[@]}"; do
        validate_target "$name"
    done
    selected=("${FULL_DEPLOY_TARGETS[@]}" "${available[@]}")
fi
```

Leave `append_target_once` unchanged so the discovered second occurrence of Zsh is removed without reordering later components.

- [ ] **Step 4: Run setup regressions**

```bash
bash -n setup.sh tests/setup_test.sh
bash tests/setup_test.sh
bash tests/deploy_entrypoint_test.sh
```

Expected: all exit 0.

- [ ] **Step 5: Commit ordering**

```bash
git add setup.sh tests/setup_test.sh
git commit -m "feat: deploy zsh first in full setup"
```

---

### Task 4: Deploy active Herdr config and the Zsh `hr` workflow

**Files:**
- Modify: `herdr/config.toml`
- Modify: `herdr/deploy.sh`
- Modify: `tests/herdr_deploy_test.sh`

**Interfaces:**
- Consumes executable `jaq` from Core and Herdr 0.7.5 labels at `.result.workspaces[].label`.
- Produces one `${ZDOTDIR:-$HOME}/.zshrc` block bounded by `# >>> dotfiles herdr >>>` and `# <<< dotfiles herdr <<<`.
- Produces `_dotfiles_herdr_create_workspace(cwd, label)`, `_dotfiles_herdr_server_state()`, and `hr()` inside that block.

- [ ] **Step 1: Expand the fake command harness**

Replace the config-only fake Herdr with a dispatcher that logs every argument as a tab-separated call and handles:

```text
config check      -> HERDR_CONFIG_CHECK_STATUS
status server     -> HERDR_SERVER_STATUS_OUTPUT / HERDR_SERVER_STATUS_CODE
workspace list    -> HERDR_WORKSPACE_JSON / HERDR_WORKSPACE_LIST_STATUS
workspace create  -> HERDR_WORKSPACE_CREATE_STATUS
no arguments      -> HERDR_ATTACH_STATUS
```

Add a fake `jaq` that records stdin and its complete argument vector, locates the value after `--arg label`, emits `${JAQ_RESULT:-false}`, and exits `${JAQ_STATUS:-0}`. Unexpected argument structure exits 93. All logs live under the temporary fixture.

Use this dispatcher shape so empty-argument attach calls are distinguishable:

```bash
cat > "$bin_dir/herdr" <<'EOF'
#!/usr/bin/env bash
printf 'call' >> "$HERDR_CALL_LOG"
printf '\t%s' "$@" >> "$HERDR_CALL_LOG"
printf '\n' >> "$HERDR_CALL_LOG"
case "${1-}:${2-}" in
    config:check)
        [ "${HERDR_CONFIG_PATH:-}" = "$HERDR_EXPECTED_CONFIG" ] || exit 92
        exit "${HERDR_CONFIG_CHECK_STATUS:-0}"
        ;;
    status:server)
        printf '%s\n' "$HERDR_SERVER_STATUS_OUTPUT"
        exit "${HERDR_SERVER_STATUS_CODE:-0}"
        ;;
    workspace:list)
        printf '%s\n' "$HERDR_WORKSPACE_JSON"
        exit "${HERDR_WORKSPACE_LIST_STATUS:-0}"
        ;;
    workspace:create) exit "${HERDR_WORKSPACE_CREATE_STATUS:-0}" ;;
    :) exit "${HERDR_ATTACH_STATUS:-0}" ;;
    *) exit 91 ;;
esac
EOF
```

This preserves the existing config-path validation assertion while adding runtime branches.

Use this parser stub beside it:

```bash
cat > "$bin_dir/jaq" <<'EOF'
#!/usr/bin/env bash
cat > "$JAQ_INPUT_LOG"
printf '%s\n' "$@" > "$JAQ_ARGUMENT_LOG"
found=0
while [ "$#" -gt 0 ]; do
    if [ "$1" = --arg ] && [ "${2-}" = label ] && [ "$#" -ge 3 ]; then
        printf '%s\n' "$3" > "$JAQ_LABEL_LOG"
        found=1
        shift 3
        continue
    fi
    shift
done
[ "$found" -eq 1 ] || exit 93
printf '%s\n' "${JAQ_RESULT:-false}"
exit "${JAQ_STATUS:-0}"
EOF
```

- [ ] **Step 2: Write failing config and managed-block tests**

Construct the exact expected config and compare it byte-for-byte:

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

Add temporary-home cases proving:

- missing `.zshrc` creates one marker pair and no backup;
- marker-free content is preserved, gets a trailing block, and creates one `.zshrc.bak.*`;
- one valid block is replaced in place without another backup;
- lone, duplicate, and reversed markers return nonzero before config or `.zshrc` changes;
- outside bytes, including an unterminated final line, are preserved;
- identical redeployment is byte-stable;
- `zsh -n` accepts the result;
- fixture definitions of `tm`, `tmc`, and `tmo` remain outside the block and byte-identical.

Every preflight-failure case must seed and save both managed targets, compare both afterward, and assert zero backups.

- [ ] **Step 3: Write failing `hr` state-machine tests**

Deploy to a temporary home, source the generated file with `zsh -dfc`, and assert this matrix:

| Caller/state | Required calls | Forbidden calls |
| --- | --- | --- |
| `HERDR_ENV=1`, empty labels | list; create with exact cwd, normalized label, `--focus` | status; bare attach |
| `HERDR_ENV=1`, duplicate | list; warning/nonzero | create; attach |
| outside, running compatible | status; list; create; bare attach | none |
| outside, not running | status; bare attach | list; create |
| status command failure | status only; same nonzero status | list; create; attach |
| incompatible, contradictory, duplicate, or unknown status fields | status only; nonzero | list; create; attach |
| list failure | status and list only | parser; create; attach |
| parser failure or non-boolean output | status, list, parser only | create; attach |
| create failure | status, list, parser, create | attach |

Invoke each case through this fixture-only boundary:

```bash
run_hr() {
    local fixture=$1 cwd=$2
    shift 2
    (
        cd "$cwd"
        env "$@" HOME="$fixture/home" ZDOTDIR="$fixture/home" \
            PATH="$fixture/bin:/usr/bin:/bin" \
            zsh -dfc 'source "$ZDOTDIR/.zshrc"; hr'
    )
}
```

Create `$fixture/foo.bar`, use that absolute temporary path as cwd, and require label `foo_bar`. Feed an existing label `foo.bar`, have the fake return true, and assert the production filter argument is exactly:

```text
any(.result.workspaces[]; (.label | gsub("\\."; "_")) == $label)
```

Source `.zshrc` before changing directories in a separate case so both `--cwd` and label prove invocation-time `$PWD` behavior.

- [ ] **Step 4: Run Herdr tests and confirm RED**

Run `bash tests/herdr_deploy_test.sh`.

Expected: FAIL because config still contains migration comments and deployment does not own `.zshrc` or `hr`.

- [ ] **Step 5: Reduce config to active values**

Replace `herdr/config.toml` with the byte-exact TOML from Step 2. Do not retain explanatory comments.

- [ ] **Step 6: Emit the complete Zsh behavior**

Add `herdr_block()` to `herdr/deploy.sh` using a single-quoted here-document. Its functional content is:

```zsh
unalias hr 2>/dev/null

_dotfiles_herdr_create_workspace() {
    local cwd=$1 label=$2 workspace_json duplicate
    if ! workspace_json=$(command herdr workspace list); then
        print -u2 -- 'Error: failed to list Herdr workspaces'
        return 1
    fi
    if ! duplicate=$(print -r -- "$workspace_json" | command jaq -r --arg label "$label" \
        'any(.result.workspaces[]; (.label | gsub("\\."; "_")) == $label)'); then
        print -u2 -- 'Error: failed to parse Herdr workspace labels'
        return 1
    fi
    case "$duplicate" in
        true)
            print -u2 -- "Warning: Herdr workspace label '$label' already exists"
            return 1
            ;;
        false) ;;
        *)
            print -u2 -- 'Error: jaq returned an unexpected duplicate result'
            return 1
            ;;
    esac
    command herdr workspace create --cwd "$cwd" --label "$label" --focus >/dev/null
}

_dotfiles_herdr_server_state() {
    command awk '
        $0 == "status: running" { running++; next }
        $0 == "status: not running" { stopped++; next }
        $0 == "compatible: yes" { compatible++; next }
        /^status: / { other_status++; next }
        /^compatible: / { other_compatible++; next }
        END {
            if (running == 1 && stopped == 0 && other_status == 0 && compatible == 1 && other_compatible == 0) { print "running"; exit 0 }
            if (running == 0 && stopped == 1 && other_status == 0 && compatible == 0 && other_compatible == 0) { print "stopped"; exit 0 }
            exit 1
        }
    '
}

hr() {
    local cwd=$PWD label status_output server_state
    local status
    label=$(command basename "$cwd" | command tr . _) || return

    if [[ ${HERDR_ENV:-} == 1 ]]; then
        _dotfiles_herdr_create_workspace "$cwd" "$label"
        return
    fi

    status_output=$(command herdr status server)
    status=$?
    if (( status != 0 )); then
        print -u2 -- 'Error: failed to inspect the Herdr server'
        return "$status"
    fi
    if ! server_state=$(print -r -- "$status_output" | _dotfiles_herdr_server_state); then
        print -u2 -- 'Error: unrecognized or incompatible Herdr server status'
        return 1
    fi
    if [[ $server_state == stopped ]]; then
        command herdr
        return
    fi
    _dotfiles_herdr_create_workspace "$cwd" "$label" || return
    command herdr
}
```

Place this content between the exact marker lines.

- [ ] **Step 7: Implement managed-file preflight and atomic updates**

Add these Bash interfaces:

```text
validate_managed_block(target) -> missing | marker-free | managed:<begin>:<end>
emit_file_range(target, first, last) -> selected bytes with original newline state
prepare_zshrc(target, parsed_state, temp_path) -> complete candidate file
deploy_prepared_file(temp_path, target) -> no-op if identical, otherwise atomic move
```

Use this parser so the proof is carried forward as a named state:

```bash
validate_managed_block() {
    local target=$1 state
    if [ ! -e "$target" ]; then printf '%s\n' missing; return; fi
    if [ ! -f "$target" ]; then
        printf 'Error: managed block target is not a regular file: %s\n' "$target" >&2
        return 1
    fi
    if ! state=$(awk -v begin="$ANCHOR_BEGIN" -v end="$ANCHOR_END" '
        $0 == begin { begin_count++; if (begin_count == 1) begin_line = NR }
        $0 == end { end_count++; if (end_count == 1) end_line = NR }
        END {
            if (begin_count == 0 && end_count == 0) print "marker-free"
            else if (begin_count == 1 && end_count == 1 && begin_line < end_line) printf "managed:%d:%d\n", begin_line, end_line
            else exit 1
        }
    ' "$target"); then
        printf 'Error: malformed dotfiles herdr block in %s\n' "$target" >&2
        return 1
    fi
    printf '%s\n' "$state"
}
```

Implement `emit_file_range` with the same `IFS= read -r` plus unterminated-final-line loop used by `core/deploy.sh`; print a line only when its counter is at least `first` and `last` is zero or the counter is at most `last`. `prepare_zshrc` must split `managed:<begin>:<end>` once and call ranges `1..begin-1` and `end+1..EOF` around `herdr_block`.

The main flow is exact:

1. Resolve executable Herdr.
2. Run `HERDR_CONFIG_PATH="$SOURCE_CONFIG" "$HERDR_PATH" config check`.
3. Parse `.zshrc` markers once and retain the returned state.
4. Create target directories and same-filesystem config/Zsh temp files.
5. Copy source config to its temp and build the Zsh candidate from the parsed state.
6. For marker-free input only, create one `mktemp "$ZSHRC.bak.XXXXXX"` backup with `cp -p`.
7. Deploy config temp, then Zsh temp, each through `deploy_prepared_file`.
8. On preparation failure, remove only new temp/backup artifacts and leave both targets unchanged.

For marker-free input, emit original bytes, one separator newline, then the block. For managed input, emit the prefix, new block, then suffix. Reject non-regular targets, lone markers, duplicates, and reversed order before creating directories or backups.

- [ ] **Step 8: Run Herdr checks**

```bash
bash -n herdr/deploy.sh tests/herdr_deploy_test.sh
bash tests/herdr_deploy_test.sh
HERDR_CONFIG_PATH="$PWD/herdr/config.toml" herdr config check
```

Expected: all exit 0 and tests end with `Herdr deploy tests passed`.

- [ ] **Step 9: Commit Herdr workflow**

```bash
git add herdr/config.toml herdr/deploy.sh tests/herdr_deploy_test.sh
git commit -m "feat: add Herdr workspace shell workflow"
```

---

### Task 5: Record the migration and remove tmux deployment

**Files:**
- Modify: `README.md:3-29,95-143`
- Modify: `tests/herdr_deploy_test.sh`
- Modify: `tests/setup_test.sh`
- Delete: `tmux/deploy.sh`
- Delete: `tmux/.tmux.conf`

**Interfaces:**
- Consumes Tasks 1-4 behavior and produces the durable migration record.
- Removes the `tmux/deploy.sh` discovery surface without touching live tmux state.

- [ ] **Step 1: Write failing cutover assertions**

In the Herdr suite, assert README contains `prefix+,`, `Ctrl-Alt-Left/Right`, `Ctrl-v`, `right-click copy`, `MouseDown1Pane`, `MouseDown3Pane`, and the complete discussion #651 URL. Add:

```bash
test_tmux_deployment_is_removed() {
    [ ! -e "$ROOT_DIR/tmux/deploy.sh" ] || fail "tmux deployer still exists"
    [ ! -e "$ROOT_DIR/tmux/.tmux.conf" ] || fail "tracked tmux config still exists"
    ! grep -Fq '## Tmux' "$ROOT_DIR/README.md" || fail "obsolete Tmux section remains"
}
```

In `tests/setup_test.sh`, copy the setup fixture without a tmux deployer, invoke `setup.sh tmux`, assert the exact unknown-config error, and prove the deploy log is empty.

- [ ] **Step 2: Run focused tests and confirm RED**

```bash
bash tests/herdr_deploy_test.sh
bash tests/setup_test.sh
```

Expected: FAIL because README lacks the full record and the tmux deployer still exists.

- [ ] **Step 3: Update deployment and Core documentation**

Remove tmux from the opening component examples. Document these exact ordering rules:

- every invocation runs Core then uv;
- a full Unix invocation runs Zsh next, then remaining discovered components;
- a selective invocation preserves selected order after Core and uv, so `./setup.sh herdr` does not deploy the full Zsh component.

In `## Core`, document that Core installs checksum-verified `jaq` 3.1.0 into the user-local bin when no executable `jaq` is available, using the pinned shared manifest on Unix and Windows.

- [ ] **Step 4: Replace Herdr/Tmux documentation with one migration record**

Keep `## Herdr` and remove `## Tmux`. Cover active config, deployment, the `hr` state branches, and built-in `v`, `V`, `y`, Enter, mouse capture, and later-left-click clearing.

Include this complete mapping table:

| Removed tmux setting | Herdr disposition |
| --- | --- |
| `mode-keys vi` | Built-in vi copy mode. |
| `mouse on` | Built-in mouse capture. |
| `history-limit 30000` | `[advanced] scrollback_limit_bytes = 20000000`. |
| Alt-Left/Right previous/next window | `[keys] previous_tab` and `next_tab`. |
| Ctrl-Alt-Left/Right window swap | Migration checklist: tab reordering unsupported. |
| `v`, `V`, `y`, and Enter copy-mode bindings | Built-in copy-mode keys. |
| `Ctrl-v` rectangle toggle | Migration checklist: rectangular selection unsupported. |
| `MouseDragEnd1Pane` stop selection | Approximated by `copy_on_select = false`, leaving drag selection visible. |
| `MouseDown1Pane` clear selection | Built-in later-left-click clearing behavior. |
| `MouseDown3Pane` copy selection | Migration checklist: direct right-click copy unsupported; plain right-click opens Herdr's pane menu. |

Add exactly three unchecked migration items:

```markdown
- [ ] Complete the copy-selection workflow: retain useful drag selection, add an explicit/right-click copy action, and recover `Ctrl-v` rectangular selection when Herdr exposes suitable behavior.
- [ ] Add familiar tmux bindings where matching Herdr actions exist: `prefix+,` for tab rename and Ctrl-Alt-Left/Right for tab reordering.
- [ ] Support independent workspace views for multiple clients attached to one server instead of one mirrored UI; track [Herdr discussion #651](https://github.com/herdrdev/herdr/discussions/651).
```

- [ ] **Step 5: Delete only repository tmux deployment files**

Delete `tmux/deploy.sh` and `tmux/.tmux.conf` with a patch. Do not invoke tmux, apt, setup, or any live-home command.

- [ ] **Step 6: Run documentation/discovery tests**

```bash
bash tests/herdr_deploy_test.sh
bash tests/setup_test.sh
bash tests/deploy_entrypoint_test.sh
```

Expected: all exit 0 and the entrypoint suite discovers no tmux deployer.

- [ ] **Step 7: Inspect and commit removal**

```bash
git diff -- README.md tmux tests/herdr_deploy_test.sh tests/setup_test.sh
git status --short
git add README.md tests/herdr_deploy_test.sh tests/setup_test.sh tmux/deploy.sh tmux/.tmux.conf
git commit -m "docs: complete tmux to Herdr cutover"
```

Verify `.agents/` and `skills-lock.json` are absent from the staged names before committing.

---

### Task 6: Verify the complete cutover without live deployment

**Files:**
- Verify only; change a task-owned file only if a check exposes a requirement defect.

**Interfaces:**
- Consumes all Task 1-5 artifacts.
- Produces fresh evidence for shell syntax, Unix/Windows fixtures, config validity, deletion scope, and formatting.

- [ ] **Step 1: Run syntax and focused suites**

```bash
bash -n core/deploy.sh core/jaq.sh setup.sh herdr/deploy.sh tests/core_deploy_test.sh tests/setup_test.sh tests/herdr_deploy_test.sh
bash tests/core_deploy_test.sh
bash tests/setup_test.sh
bash tests/herdr_deploy_test.sh
bash tests/deploy_entrypoint_test.sh
```

Expected: every command exits 0.

- [ ] **Step 2: Run all Unix fixture suites**

```bash
for test_script in tests/*_test.sh; do
    bash "$test_script"
done
```

Expected: every discovered test exits 0. Do not substitute `./setup.sh`; these fixtures are the safe verification surface.

- [ ] **Step 3: Run Windows parse and runtime fixtures**

```bash
cmd.exe /c powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File "$(wslpath -w "$PWD/tests/core_deploy_test.ps1")" -ParseOnly
cmd.exe /c powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File "$(wslpath -w "$PWD/tests/core_deploy_test.ps1")"
```

Expected: both exit 0 and leave state only under their temporary fixture roots.

- [ ] **Step 4: Validate config and repository consistency**

```bash
HERDR_CONFIG_PATH="$PWD/herdr/config.toml" herdr config check
git diff --check
test ! -e tmux/deploy.sh
test ! -e tmux/.tmux.conf
```

Then run this discovery assertion separately:

```bash
! find . -mindepth 2 -maxdepth 2 -path '*/deploy.sh' -printf '%h\n' | grep -Fx './tmux'
```

Expected: every command exits 0. The Herdr command is read-only and uses the tracked config override.

- [ ] **Step 5: Audit commit and worktree scope**

```bash
git log --oneline --decorate -8
git status --short
git diff --stat HEAD~5..HEAD
git diff --name-status HEAD~5..HEAD
```

Confirm the implementation commits contain only plan-owned files, `.agents/` and `skills-lock.json` were never staged, no live-home path appears, and the five active config values match README.

- [ ] **Step 6: Handle verification-discovered defects**

If all checks pass, create no verification-only commit. If a check exposes a defect, change only the responsible task's files, rerun its focused RED/GREEN test and the relevant full suite, inspect the staged diff, and commit with a message naming the corrected behavior.
