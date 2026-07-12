# Unix Editor Command Aliases Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make Unix Vim and Zsh deployment expose `vim`, `vi`, and `v` according to the approved `nvim > vim > vi` command priority.

**Architecture:** Extend Vim's existing `$SHELL`-selected managed RC block with unconditional Neovim aliases after Neovim proof. Independently add executable-only ordered selection to `zsh/dotfiles.zsh`, which `zsh/deploy.sh` already deploys. Preserve the current `EDITOR`, managed-block, and Windows behavior.

**Tech Stack:** Bash, Zsh, shell fixture tests, Markdown.

## Global Constraints

- Unix only: do not modify `vim/deploy.ps1`, PowerShell tests, or Windows documentation behavior.
- Vim deployment targets only Bash and Zsh through the existing `$SHELL` parser.
- Vim's managed block aliases `vim`, `vi`, and `v` unconditionally to the escaped `\nvim` command after `ensure_nvim` succeeds.
- Zsh selects actual external executables in exact priority order `nvim`, `vim`, `vi`; pre-existing aliases do not prove availability.
- Zsh aliases only lower-priority editor names and maps `v` to an escaped selected command, so a pre-existing alias on the selected name cannot redirect dispatch.
- Keep a concise adjacent comment in both the Zsh policy and Vim-emitted block explaining why the command word is escaped.
- Preserve the existing `EDITOR` selection logic exactly.
- Preserve all content and safety behavior outside the existing Vim-managed markers.
- Follow red-green TDD: observe each focused test fail for the missing alias behavior before changing production configuration.
- Keep changes surgical; do not refactor adjacent deployment or test code.

---

## File Responsibility Map

- `zsh/dotfiles.zsh`: runtime Zsh executable selection and ordered aliases.
- `tests/zsh_editor_test.sh`: isolated Zsh priority and real-dispatch coverage.
- `vim/deploy.sh`: emitted unconditional aliases in the existing Bash/Zsh RC block.
- `tests/vim_deploy_test.sh`: Bash/Zsh managed-block persistence, dispatch, and regression coverage.
- `README.md`: user-facing distinction between Vim's unconditional aliases and Zsh's ordered fallback.
- `vim/DEPLOYMENT_TASKS.md`: current deployment scope and managed-block ownership decision.

### Task 1: Ordered Zsh Editor Aliases

**Files:**
- Modify: `tests/zsh_editor_test.sh`
- Modify: `zsh/dotfiles.zsh:5-10`

**Interfaces:**
- Consumes: Zsh's read-only `commands` associative parameter for external executable availability.
- Produces: aliases whose exact values follow the approved four-row priority table.

- [ ] **Step 1: Add controlled alias and dispatch test helpers**

Add these helpers after `write_executable` in `tests/zsh_editor_test.sh`:

```bash
write_logging_editor() {
    local target=$1
    mkdir -p "$(dirname "$target")"
    cat > "$target" <<'EOF'
#!/bin/sh
printf '%s %s\n' "${0##*/}" "$*" >> "$DOTFILES_EDITOR_LOG"
EOF
    chmod +x "$target"
}

editor_aliases_after_sourcing_zsh_config() {
    local home=$1
    local path=$2
    local prelude=${3:-}

    HOME="$home" PATH="$path" /usr/bin/zsh -f -c '
        eval "$2"
        source "$1" >/dev/null 2>&1
        print -r -- "vim=${aliases[vim]-}"
        print -r -- "vi=${aliases[vi]-}"
        print -r -- "v=${aliases[v]-}"
    ' zsh "$ZSH_CONFIG" "$prelude"
}

run_editor_alias_commands() {
    local home=$1
    local path=$2
    local log=$3
    local commands=$4
    local prelude=${5:-}

    DOTFILES_EDITOR_LOG="$log" HOME="$home" PATH="$path" /usr/bin/zsh -f -c '
        eval "$2"
        source "$1" >/dev/null 2>&1
        eval "$3"
    ' zsh "$ZSH_CONFIG" "$prelude" "$commands"
}
```

- [ ] **Step 2: Add one focused test per priority outcome**

Add these tests before the invocation list:

```bash
test_editor_aliases_prefer_nvim() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    write_logging_editor "$tmp/bin/nvim"
    write_logging_editor "$tmp/bin/vim"
    write_logging_editor "$tmp/bin/vi"

    local aliases
    aliases=$(editor_aliases_after_sourcing_zsh_config "$tmp/home" "$tmp/bin")
    assert_equals $'vim=\\nvim\nvi=\\nvim\nv=\\nvim' "$aliases"

    run_editor_alias_commands "$tmp/home" "$tmp/bin" "$tmp/editor.log" \
        'vim --from-vim; vi --from-vi; v --from-v'
    assert_equals $'nvim --from-vim\nnvim --from-vi\nnvim --from-v' "$(cat "$tmp/editor.log")"
}

test_editor_aliases_fall_back_to_vim() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    write_logging_editor "$tmp/bin/vim"
    write_logging_editor "$tmp/bin/vi"

    local aliases
    aliases=$(editor_aliases_after_sourcing_zsh_config "$tmp/home" "$tmp/bin")
    assert_equals $'vim=\nvi=\\vim\nv=\\vim' "$aliases"

    run_editor_alias_commands "$tmp/home" "$tmp/bin" "$tmp/editor.log" \
        'vim --from-vim; vi --from-vi; v --from-v'
    assert_equals $'vim --from-vim\nvim --from-vi\nvim --from-v' "$(cat "$tmp/editor.log")"
}

test_editor_aliases_fall_back_to_vi() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    write_logging_editor "$tmp/bin/vi"

    local aliases
    aliases=$(editor_aliases_after_sourcing_zsh_config "$tmp/home" "$tmp/bin")
    assert_equals $'vim=\nvi=\nv=\\vi' "$aliases"

    run_editor_alias_commands "$tmp/home" "$tmp/bin" "$tmp/editor.log" \
        'vi --from-vi; v --from-v'
    assert_equals $'vi --from-vi\nvi --from-v' "$(cat "$tmp/editor.log")"
}

test_editor_aliases_remain_absent_without_supported_editor() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    mkdir -p "$tmp/home" "$tmp/bin"

    local aliases
    aliases=$(editor_aliases_after_sourcing_zsh_config "$tmp/home" "$tmp/bin")
    assert_equals $'vim=\nvi=\nv=' "$aliases"
}

test_editor_alias_selection_ignores_preexisting_aliases() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    write_logging_editor "$tmp/bin/vi"

    local aliases
    aliases=$(editor_aliases_after_sourcing_zsh_config \
        "$tmp/home" "$tmp/bin" 'alias vim=decoy')
    assert_equals $'vim=decoy\nvi=\nv=\\vi' "$aliases"

    run_editor_alias_commands "$tmp/home" "$tmp/bin" "$tmp/editor.log" \
        'v --from-v' 'alias vim=decoy'
    assert_equals 'vi --from-v' "$(cat "$tmp/editor.log")"
}
```

Append all five test calls before the final success message.

- [ ] **Step 3: Run the Zsh suite and confirm RED**

Run:

```bash
bash tests/zsh_editor_test.sh
```

Expected: nonzero exit from `test_editor_aliases_prefer_nvim`, with expected aliases `vim=nvim`, `vi=nvim`, and `v=nvim` but empty actual values.

- [ ] **Step 4: Implement minimal executable-only ordered selection**

Immediately after the existing `EDITOR` block in `zsh/dotfiles.zsh`, add:

```zsh
if (( $+commands[nvim] )); then
    # Escape the selected command so an existing alias cannot redirect these mappings.
    alias vim='\nvim'
    alias vi='\nvim'
    alias v='\nvim'
elif (( $+commands[vim] )); then
    alias vi='\vim'
    alias v='\vim'
elif (( $+commands[vi] )); then
    alias v='\vi'
fi
```

Do not change the preceding `EDITOR` block.

- [ ] **Step 5: Verify GREEN and syntax**

Run:

```bash
bash tests/zsh_editor_test.sh
zsh -n zsh/dotfiles.zsh
```

Expected: the suite prints `zsh editor tests passed`; syntax exits 0 without output.

- [ ] **Step 6: Commit the Zsh task**

```bash
git add tests/zsh_editor_test.sh zsh/dotfiles.zsh
git diff --cached --check
git commit -m "feat: add ordered Zsh editor aliases"
```

- [ ] **Step 7: Apply the selected-command-alias review resolution**

Starting from commit `e498a88`, add this focused behavior test and invoke it before the final success message:

```bash
test_editor_aliases_bypass_preexisting_selected_aliases() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local aliases
    local case_dir
    local commands
    local expected_aliases
    local expected_log
    local selected
    for selected in nvim vim vi; do
        case_dir="$tmp/$selected"
        write_logging_editor "$case_dir/bin/$selected"
        write_logging_editor "$case_dir/bin/decoy"

        case "$selected" in
            nvim)
                expected_aliases=$'vim=\\nvim\nvi=\\nvim\nv=\\nvim'
                commands='vim --from-vim; vi --from-vi; v --from-v'
                expected_log=$'nvim --from-vim\nnvim --from-vi\nnvim --from-v'
                ;;
            vim)
                expected_aliases=$'vim=decoy\nvi=\\vim\nv=\\vim'
                commands='vi --from-vi; v --from-v'
                expected_log=$'vim --from-vi\nvim --from-v'
                ;;
            vi)
                expected_aliases=$'vim=\nvi=decoy\nv=\\vi'
                commands='v --from-v'
                expected_log='vi --from-v'
                ;;
        esac

        aliases=$(editor_aliases_after_sourcing_zsh_config \
            "$case_dir/home" "$case_dir/bin" "alias $selected=decoy")
        assert_equals "$expected_aliases" "$aliases"

        run_editor_alias_commands \
            "$case_dir/home" "$case_dir/bin" "$case_dir/editor.log" \
            "$commands" "alias $selected=decoy"
        assert_equals "$expected_log" "$(cat "$case_dir/editor.log")"
    done
}
```

Run `bash tests/zsh_editor_test.sh` before changing `zsh/dotfiles.zsh` and record the expected RED mismatch between `vim=nvim` and `vim=\nvim`. Then implement the escaped alias values and adjacent comment shown in Step 4, run the complete Zsh suite and syntax check, and create a new Task 1 fix commit. Append exact RED/GREEN evidence to the Task 1 report.

### Task 2: Vim-Managed Neovim Aliases

**Files:**
- Modify: `tests/vim_deploy_test.sh:504-562`
- Modify: `vim/deploy.sh:238-247`

**Interfaces:**
- Consumes: the existing successful `ensure_nvim` proof and parsed `EDITOR_RC` target.
- Produces: three unconditional alias statements inside the existing `dotfiles nvim editor` markers.

- [ ] **Step 1: Extend the Bash managed-block test**

In `test_linux_deploy_manages_bash_editor_block_idempotently`, immediately after the existing marker assertions add:

```bash
    assert_contains "$bashrc" '# Escape nvim so an existing alias cannot redirect these mappings.'
    assert_contains "$bashrc" "alias vim='\\nvim'"
    assert_contains "$bashrc" "alias vi='\\nvim'"
    assert_contains "$bashrc" "alias v='\\nvim'"
```

Before the first deployment in this test, make the existing Bash content include `alias nvim='false'`. This proves the emitted escaped targets bypass a selected-name alias while preserving that unmanaged line.

After the existing `EDITOR=nvim` assertion, add real command dispatch checks:

```bash
    DOTFILES_TEST_LOG="$log" HOME="$home" \
        PATH="$home/.local/bin:$fakebin:/usr/bin:/bin" \
        bash --noprofile --rcfile "$bashrc" -ic \
        'vim --from-vim; vi --from-vi; v --from-v' >/dev/null 2>&1
    assert_contains "$log" 'managed-nvim --from-vim'
    assert_contains "$log" 'managed-nvim --from-vi'
    assert_contains "$log" 'managed-nvim --from-v'
```

- [ ] **Step 2: Extend the Zsh managed-block test**

In `test_linux_deploy_manages_zsh_editor_block_idempotently`, add the same three RC content assertions after the marker assertions. After the existing `EDITOR=nvim` assertion, add:

```bash
    DOTFILES_TEST_LOG="$log" HOME="$home" \
        PATH="$home/.local/bin:$fakebin:/usr/bin:/bin" \
        zsh -f -c 'source "$1"; eval "$2"' zsh "$zshrc" \
        'vim --from-vim; vi --from-vi; v --from-v'
    assert_contains "$log" 'managed-nvim --from-vim'
    assert_contains "$log" 'managed-nvim --from-vi'
    assert_contains "$log" 'managed-nvim --from-v'
```

Before the first deployment in this test, make the existing Zsh content include `alias nvim='false'` for the same dispatch proof.

The `eval` is required because Zsh parses the `-c` body before sourcing aliases.

- [ ] **Step 3: Run the Vim suite and confirm RED**

Run:

```bash
bash tests/vim_deploy_test.sh
```

Expected: nonzero exit in the Bash managed-block test because the generated RC file lacks `alias vim='\nvim'`.

- [ ] **Step 4: Emit aliases from the existing managed block**

In `editor_block` in `vim/deploy.sh`, add these arguments between the existing `fi` line and the end anchor:

```bash
        '# Escape nvim so an existing alias cannot redirect these mappings.' \
        "alias vim='\\nvim'" \
        "alias vi='\\nvim'" \
        "alias v='\\nvim'" \
```

The complete emitted body remains compatible with both Bash and Zsh. Do not add another marker pair or availability check.

- [ ] **Step 5: Verify GREEN and regression safety**

Run:

```bash
bash tests/vim_deploy_test.sh
bash -n vim/deploy.sh tests/vim_deploy_test.sh
```

Expected: the suite prints `vim deploy tests passed`; syntax exits 0. Existing idempotence, malformed-marker, backup, atomic-failure, symlink, and unsupported-shell tests remain green.

- [ ] **Step 6: Commit the Vim task**

```bash
git add tests/vim_deploy_test.sh vim/deploy.sh
git diff --cached --check
git commit -m "feat: persist Neovim command aliases"
```

### Task 3: Deployment Documentation

**Files:**
- Modify: `README.md:63-69,109-128`
- Modify: `vim/DEPLOYMENT_TASKS.md:19-27`

**Interfaces:**
- Consumes: the completed Vim and Zsh behavior from Tasks 1 and 2.
- Produces: user-facing descriptions that distinguish unconditional Vim aliases from ordered Zsh fallback.

- [ ] **Step 1: Update the Linux Vim deployment description**

In the paragraph beginning `After proving Neovim`, retain the existing editor text and add this sentence before the new-shell instruction:

```text
The same block unconditionally aliases `vim`, `vi`, and `v` to the escaped `nvim` command because deployment has already proven Neovim; the escape prevents an existing `nvim` alias from redirecting these mappings.
```

- [ ] **Step 2: Update the Zsh configuration and deployment descriptions**

Change the `dotfiles.zsh` configuration bullet so it names both the Neovim-first `EDITOR` policy and ordered `nvim > vim > vi` command aliases.

After the existing `EDITOR` sentence in the Zsh deployment section, add:

```text
It separately selects the first available external command in `nvim`, `vim`, `vi` order, aliases lower-priority editor names to that selection, and maps `v` to it.
```

- [ ] **Step 3: Update the Vim deployment decision record**

In `vim/DEPLOYMENT_TASKS.md`:

- Extend the checked Unix editor-policy item to mention the persisted command aliases and Zsh's independent ordered fallback.
- Change the current-decision wording from Vim's marked `editor block` to its marked `editor and command-alias block`.
- Leave Windows editor persistence, clipboard, and Lua-migration decisions unchanged.

- [ ] **Step 4: Verify documentation wording and regressions**

Run:

```bash
rg -n "unconditionally aliases|first available external command|command-alias block" README.md vim/DEPLOYMENT_TASKS.md
bash tests/vim_deploy_test.sh
git diff --check
```

Expected: each new concept appears in its intended document; the Vim suite passes; diff check exits 0.

- [ ] **Step 5: Commit the documentation task**

```bash
git add README.md vim/DEPLOYMENT_TASKS.md
git diff --cached --check
git commit -m "docs: document Unix editor aliases"
```

### Task 4: Integrated Verification

**Files:**
- Verify only; no planned modifications.

**Interfaces:**
- Consumes: all committed task outputs.
- Produces: fresh evidence that the integrated Unix behavior and unrelated deployment suites remain valid.

- [ ] **Step 1: Run every Linux test suite**

```bash
for test_script in tests/*_test.sh; do
    bash "$test_script"
done
```

Expected success messages:

```text
core deploy tests passed
setup tests passed
uv deploy tests passed
vim deploy tests passed
zsh editor tests passed
```

- [ ] **Step 2: Run syntax and whitespace verification**

```bash
bash -n setup.sh core/deploy.sh uv/deploy.sh vim/deploy.sh zsh/deploy.sh \
    tests/core_deploy_test.sh tests/setup_test.sh tests/uv_deploy_test.sh \
    tests/vim_deploy_test.sh tests/zsh_editor_test.sh
sh -n core/env.sh
zsh -n zsh/dotfiles.zsh
git diff --check origin/main..HEAD
```

Expected: all commands exit 0 without syntax or whitespace errors.

- [ ] **Step 3: Audit scope and history**

```bash
git status --short --branch
git log --oneline --decorate -6
git diff --stat origin/main..HEAD
git diff --name-only origin/main..HEAD
```

Expected: no uncommitted implementation changes; only the approved spec, plan, Zsh behavior/tests, Vim behavior/tests, and two documentation files differ from `origin/main`.
