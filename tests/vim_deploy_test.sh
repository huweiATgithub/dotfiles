#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

assert_file() {
    [ -f "$1" ] || fail "expected file: $1"
}

assert_dir() {
    [ -d "$1" ] || fail "expected directory: $1"
}

assert_outdated_nvim_stub() {
    local nvim_path=$1
    local version

    assert_file "$nvim_path"
    version=$("$nvim_path" --version)
    [ "$version" = "NVIM v0.10.0" ] || fail "expected outdated fixture nvim, got: $version"
}

assert_contains() {
    local file=$1
    local pattern=$2
    grep -Fq -- "$pattern" "$file" || fail "expected '$pattern' in $file"
}

assert_not_contains() {
    local file=$1
    local pattern=$2
    if grep -Fq -- "$pattern" "$file"; then
        fail "did not expect '$pattern' in $file"
    fi
}

assert_not_matches() {
    local file=$1
    local pattern=$2
    if grep -Eq -- "$pattern" "$file"; then
        fail "did not expect pattern '$pattern' in $file"
    fi
}

assert_matches() {
    local file=$1
    local pattern=$2
    grep -Eq -- "$pattern" "$file" || fail "expected pattern '$pattern' in $file"
}

assert_text_contains() {
    local text=$1
    local pattern=$2
    grep -Fq -- "$pattern" <<< "$text" || fail "expected '$pattern' in extracted text"
}

assert_text_not_contains() {
    local text=$1
    local pattern=$2
    if grep -Fq -- "$pattern" <<< "$text"; then
        fail "did not expect '$pattern' in extracted text"
    fi
}

readme_section() {
    local start_heading=$1
    local end_heading=$2

    awk -v start="$start_heading" -v end="$end_heading" '
        $0 == start { inside = 1 }
        inside && $0 == end { exit }
        inside { print }
    ' "$ROOT_DIR/README.md"
}

assert_before() {
    local file=$1
    local first=$2
    local second=$3
    local first_line
    local second_line

    first_line=$(grep -nF -- "$first" "$file" | head -n 1 | cut -d: -f1)
    second_line=$(grep -nF -- "$second" "$file" | head -n 1 | cut -d: -f1)
    [ -n "$first_line" ] || fail "expected '$first' in $file"
    [ -n "$second_line" ] || fail "expected '$second' in $file"
    if [ "$first_line" -ge "$second_line" ]; then
        fail "expected '$first' before '$second' in $file"
    fi
}

make_stub_bin() {
    local dir=$1
    local home=$2
    local nvim_version=${3:-}
    local include_uv=${4:-yes}

    mkdir -p "$dir" "$home/.local/bin"

    cat > "$dir/vim" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    chmod +x "$dir/vim"

    cat > "$dir/curl" <<'EOF'
#!/usr/bin/env bash
args="$*"
out=
etag_save=
etag_compare=
write_out=
while [ "$#" -gt 0 ]; do
    case "$1" in
        -o|-Lo|-fLo|-fLso|--output)
            shift
            out=$1
            ;;
        --etag-save)
            shift
            etag_save=$1
            ;;
        --etag-compare)
            shift
            etag_compare=$1
            ;;
        --write-out)
            shift
            write_out=$1
            ;;
    esac
    shift || true
done
[ -n "$out" ] || out=${@: -1}
mkdir -p "$(dirname "$out")"
if [[ "$args" == *"astral.sh/uv/install.sh"* ]]; then
    cat > "$out" <<'INSTALL'
#!/usr/bin/env sh
mkdir -p "$UV_INSTALL_DIR"
cat > "$UV_INSTALL_DIR/uv" <<'UV'
#!/usr/bin/env bash
printf 'installed-uv %s\n' "$*" >> "$DOTFILES_TEST_LOG"
if [ "${1:-}" = "venv" ]; then
    mkdir -p "$2/bin"
    cat > "$2/bin/python" <<'PY'
#!/usr/bin/env bash
exit 0
PY
    chmod +x "$2/bin/python"
fi
UV
chmod +x "$UV_INSTALL_DIR/uv"
INSTALL
else
    if [[ "$args" == *"raw.githubusercontent.com/junegunn/vim-plug"* ]]; then
        if [ -n "$etag_compare" ] && [ "${DOTFILES_TEST_VIM_PLUG_UNCHANGED:-no}" = yes ]; then
            status=304
        else
            status=200
            printf '%s\n' "${DOTFILES_TEST_VIM_PLUG_CONTENT:-fixture plugin}" > "$out"
            if [ -n "$etag_save" ]; then
                printf '%s\n' "${DOTFILES_TEST_VIM_PLUG_ETAG:-\"fixture-etag\"}" > "$etag_save"
            fi
        fi
        [ -z "$write_out" ] || printf '%s' "$status"
    else
        printf 'archive\n' > "$out"
    fi
fi
printf 'curl %s\n' "$args" >> "$DOTFILES_TEST_LOG"
EOF
    chmod +x "$dir/curl"

    cat > "$dir/tar" <<'EOF'
#!/usr/bin/env bash
target=
while [ "$#" -gt 0 ]; do
    case "$1" in
        -C)
            shift
            target=$1
            ;;
    esac
    shift || true
done
[ -n "$target" ] || exit 1
if [ "${DOTFILES_TEST_MALFORMED_NVIM_ARCHIVE:-no}" = "yes" ]; then
    mkdir -p "$target/nvim-linux-x86_64"
    printf 'tar malformed %s\n' "$*" >> "$DOTFILES_TEST_LOG"
    exit 0
fi
mkdir -p "$target/nvim-linux-x86_64/bin"
cat > "$target/nvim-linux-x86_64/bin/nvim" <<'NVIM'
#!/usr/bin/env bash
if [ "${1:-}" = "--version" ]; then
    printf 'NVIM v0.12.4\n'
    exit 0
fi
printf 'managed-nvim %s\n' "$*" >> "$DOTFILES_TEST_LOG"
NVIM
chmod +x "$target/nvim-linux-x86_64/bin/nvim"
printf 'tar %s\n' "$*" >> "$DOTFILES_TEST_LOG"
EOF
    chmod +x "$dir/tar"

    if [ "$include_uv" = "yes" ]; then
        cat > "$dir/uv" <<'EOF'
#!/usr/bin/env bash
printf 'path-uv %s\n' "$*" >> "$DOTFILES_TEST_LOG"
if [ "${1:-}" = "--version" ]; then
    if [ "${DOTFILES_TEST_BROKEN_PATH_UV:-no}" = "yes" ]; then
        exit 9
    fi
    if [ "${DOTFILES_TEST_UV_CREATE_DECOY:-no}" = "yes" ]; then
        : > "$HOME/.uv-proof-complete"
    fi
fi
if [ "${1:-}" = "venv" ]; then
    mkdir -p "$2/bin"
    cat > "$2/bin/python" <<'PY'
#!/usr/bin/env bash
exit 0
PY
    chmod +x "$2/bin/python"
fi
EOF
        chmod +x "$dir/uv"
    fi

    cat > "$dir/node" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
    --version)
        printf 'node --version\n' >> "$DOTFILES_TEST_LOG"
        printf 'v24.14.0\n'
        ;;
    */neovim-node-host)
        shift
        [ "${1:-}" = "--version" ] || exit 2
        printf 'raw-node-host --version\n' >> "$DOTFILES_TEST_LOG"
        printf '5.3.0\n'
        ;;
    *)
        exit 2
        ;;
esac
EOF
    chmod +x "$dir/node"

    mkdir -p "$home/.nvm/versions/node/v24.14.0/bin"
    ln -s "$dir/node" "$home/.nvm/versions/node/v24.14.0/bin/node"

    cat > "$dir/npm" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
    --version)
        printf 'npm --version\n' >> "$DOTFILES_TEST_LOG"
        printf '10.9.0\n'
        ;;
    prefix)
        printf '%s\n' "$DOTFILES_TEST_NODE_PREFIX"
        ;;
    install)
        if [ "${DOTFILES_TEST_SKIP_NODE_HOST:-no}" != "yes" ]; then
            mkdir -p "$DOTFILES_TEST_NODE_PREFIX/bin"
            cat > "$DOTFILES_TEST_NODE_PREFIX/bin/neovim-node-host" <<'HOST'
#!/usr/bin/env node
// Fixture Node host. The Node stub handles --version before evaluating this file.
HOST
            chmod +x "$DOTFILES_TEST_NODE_PREFIX/bin/neovim-node-host"
        fi
        printf 'npm %s\n' "$*" >> "$DOTFILES_TEST_LOG"
        ;;
    *)
        printf 'npm %s\n' "$*" >> "$DOTFILES_TEST_LOG"
        ;;
esac
EOF
    chmod +x "$dir/npm"

    if [ -n "$nvim_version" ]; then
        cat > "$dir/nvim" <<EOF
#!/usr/bin/env bash
if [ "\${1:-}" = "--version" ]; then
    printf 'NVIM v$nvim_version\n'
    exit 0
fi
printf 'path-nvim %s\n' "\$*" >> "\$DOTFILES_TEST_LOG"
EOF
        chmod +x "$dir/nvim"
    fi
}

write_javascript_npm() {
    local npm_path=$1

    cat > "$npm_path" <<'EOF'
#!/usr/bin/env node
const fs = require('fs');
const path = require('path');

const args = process.argv.slice(2);
const prefix = process.env.DOTFILES_TEST_NODE_PREFIX;
if (args[0] === '--version') {
    fs.appendFileSync(process.env.DOTFILES_TEST_LOG, 'npm --version\n');
    process.stdout.write('10.9.0\n');
} else if (args[0] === 'prefix' && args[1] === '-g') {
    process.stdout.write(`${prefix}\n`);
} else if (args[0] === 'install' && args[1] === '-g' && args[2] === 'neovim') {
    const bin = path.join(prefix, 'bin');
    fs.mkdirSync(bin, { recursive: true });
    fs.writeFileSync(
        path.join(bin, 'neovim-node-host'),
        '#!/usr/bin/env node\n// Fixture Node host.\n',
        { mode: 0o755 }
    );
    fs.appendFileSync(process.env.DOTFILES_TEST_LOG, `npm ${args.join(' ')}\n`);
} else {
    process.exit(2);
}
EOF
    chmod +x "$npm_path"
}

write_node_stub() {
    local node_path=$1

    cat > "$node_path" <<'EOF'
#!/usr/bin/env bash
[ "$#" -gt 0 ] || exit 2
if [ "$1" = "--version" ]; then
    printf 'node --version\n' >> "$DOTFILES_TEST_LOG"
    printf 'v24.14.0\n'
    exit 0
fi

script_path=$1
shift
if [ "$(sed -n '1p' "$script_path")" != '#!/usr/bin/env node' ]; then
    exit 2
fi

if [ "${script_path##*/}" = "neovim-node-host" ]; then
    [ "${1:-}" = "--version" ] || exit 2
    printf 'raw-node-host --version\n' >> "$DOTFILES_TEST_LOG"
    printf '5.3.0\n'
    exit 0
fi

case "${1:-}" in
    --version)
        printf 'npm --version\n' >> "$DOTFILES_TEST_LOG"
        printf '10.9.0\n'
        ;;
    prefix)
        [ "${2:-}" = "-g" ] || exit 2
        printf '%s\n' "$DOTFILES_TEST_NODE_PREFIX"
        ;;
    install)
        [ "${2:-}" = "-g" ] && [ "${3:-}" = "neovim" ] || exit 2
        mkdir -p "$DOTFILES_TEST_NODE_PREFIX/bin"
        cat > "$DOTFILES_TEST_NODE_PREFIX/bin/neovim-node-host" <<'HOST'
#!/usr/bin/env node
// Fixture Node host.
HOST
        chmod +x "$DOTFILES_TEST_NODE_PREFIX/bin/neovim-node-host"
        printf 'npm %s\n' "$*" >> "$DOTFILES_TEST_LOG"
        ;;
    *)
        exit 2
        ;;
esac
EOF
    chmod +x "$node_path"
}

install_failing_mv_stub() {
    local dir=$1

    rm -f "$dir/mv"
    cat > "$dir/mv" <<'EOF'
#!/usr/bin/env bash
destination=${@: -1}
if [ -n "${DOTFILES_TEST_FAIL_MV_DEST:-}" ] &&
    [ "$destination" = "$DOTFILES_TEST_FAIL_MV_DEST" ] &&
    [ ! -e "$DOTFILES_TEST_MV_FAILURE_MARKER" ]; then
    if [ "${DOTFILES_TEST_FAIL_LAUNCHER_DEST:-}" = "$destination" ]; then
        "$DOTFILES_TEST_REAL_RM" -f "$destination"
    fi
    : > "$DOTFILES_TEST_MV_FAILURE_MARKER"
    printf 'mv injected failure: %s\n' "$*" >> "$DOTFILES_TEST_LOG"
    exit 73
fi
exec "$DOTFILES_TEST_REAL_MV" "$@"
EOF
    chmod +x "$dir/mv"
}

install_failing_launcher_ln_stub() {
    local dir=$1

    rm -f "$dir/ln"
    cat > "$dir/ln" <<'EOF'
#!/usr/bin/env bash
destination=${@: -1}
if [ -n "${DOTFILES_TEST_FAIL_LAUNCHER_DEST:-}" ] &&
    [ "$destination" = "$DOTFILES_TEST_FAIL_LAUNCHER_DEST" ] &&
    [ ! -e "$DOTFILES_TEST_MV_FAILURE_MARKER" ]; then
    "$DOTFILES_TEST_REAL_RM" -f "$destination"
    : > "$DOTFILES_TEST_MV_FAILURE_MARKER"
    printf 'launcher update injected failure: %s\n' "$*" >> "$DOTFILES_TEST_LOG"
    exit 74
fi
exec "$DOTFILES_TEST_REAL_LN" "$@"
EOF
    chmod +x "$dir/ln"
}

install_failing_cleanup_rm_stub() {
    local dir=$1

    rm -f "$dir/rm"
    cat > "$dir/rm" <<'EOF'
#!/usr/bin/env bash
destination=${@: -1}
if [ -n "${DOTFILES_TEST_FAIL_CLEANUP_RM_DEST:-}" ] &&
    [ "$destination" = "$DOTFILES_TEST_FAIL_CLEANUP_RM_DEST" ] &&
    [ ! -e "$DOTFILES_TEST_RM_FAILURE_MARKER" ]; then
    "$DOTFILES_TEST_REAL_RM" "$@"
    : > "$DOTFILES_TEST_RM_FAILURE_MARKER"
    printf 'cleanup removal injected failure: %s\n' "$*" >> "$DOTFILES_TEST_LOG"
    exit 75
fi
exec "$DOTFILES_TEST_REAL_RM" "$@"
EOF
    chmod +x "$dir/rm"
}

install_existing_managed_nvim() {
    local install_dir=$1
    local version=${2:-0.11.3}

    mkdir -p "$install_dir/bin"
    cat > "$install_dir/bin/nvim" <<EOF
#!/usr/bin/env bash
printf 'NVIM v$version\n'
EOF
    chmod +x "$install_dir/bin/nvim"
    printf 'existing managed install\n' > "$install_dir/existing-marker"
}

assert_existing_managed_nvim_survives() {
    local install_dir=$1

    assert_contains "$install_dir/existing-marker" "existing managed install"
    [ -x "$install_dir/bin/nvim" ] || fail "existing managed nvim is not executable: $install_dir/bin/nvim"
}

assert_no_nvim_transaction_artifacts() {
    local managed_root=$1
    local artifacts

    artifacts=$(find "$managed_root" -mindepth 1 -maxdepth 1 \
        \( -name '.nvim-install.*' -o -name '.nvim-backup.*' \) -print)
    [ -z "$artifacts" ] || fail "Neovim transaction artifacts remain: $artifacts"
}

assert_launcher_matches() {
    local launcher=$1
    local expected_target=$2

    [ -L "$launcher" ] || fail "expected launcher symlink: $launcher"
    [ "$(readlink "$launcher")" = "$expected_target" ] || fail "launcher target changed: $(readlink "$launcher")"
}

assert_no_launcher_transaction_artifacts() {
    local local_bin=$1
    local artifacts

    artifacts=$(find "$local_bin" -mindepth 1 -maxdepth 1 -name '.nvim-launcher.*' -print)
    [ -z "$artifacts" ] || fail "launcher transaction artifacts remain: $artifacts"
}

add_system_tools() {
    local dir=$1
    local tool

    for tool in awk bash cat chmod cmp cp dirname find head ln mkdir mktemp mv rm sed sort tail uname; do
        ln -s "$(command -v "$tool")" "$dir/$tool"
    done
}

run_deploy_with_stubs() {
    local home=$1
    local fakebin=$2
    local log=$3
    local node_prefix=$4
    local deploy_path=${5:-"$fakebin:$home/.local/bin:/usr/bin:/bin"}
    local nvm_bin=${6:-}
    local skip_node_host=${7:-no}
    local configured_shell=${8:-/bin/zsh}

    DOTFILES_TEST_LOG=$log \
    DOTFILES_TEST_NODE_PREFIX=$node_prefix \
    DOTFILES_TEST_SKIP_NODE_HOST=$skip_node_host \
    DOTFILES_TEST_BROKEN_PATH_UV=${DOTFILES_TEST_BROKEN_PATH_UV:-no} \
    DOTFILES_TEST_FAIL_CLEANUP_RM_DEST=${DOTFILES_TEST_FAIL_CLEANUP_RM_DEST:-} \
    DOTFILES_TEST_FAIL_LAUNCHER_DEST=${DOTFILES_TEST_FAIL_LAUNCHER_DEST:-} \
    DOTFILES_TEST_FAIL_MV_DEST=${DOTFILES_TEST_FAIL_MV_DEST:-} \
    DOTFILES_TEST_MALFORMED_NVIM_ARCHIVE=${DOTFILES_TEST_MALFORMED_NVIM_ARCHIVE:-no} \
    DOTFILES_TEST_MV_FAILURE_MARKER=${DOTFILES_TEST_MV_FAILURE_MARKER:-} \
    DOTFILES_TEST_UV_CREATE_DECOY=${DOTFILES_TEST_UV_CREATE_DECOY:-no} \
    DOTFILES_TEST_PROVEN_UV=${DOTFILES_TEST_PROVEN_UV:-} \
    DOTFILES_TEST_REAL_LN=${DOTFILES_TEST_REAL_LN:-} \
    DOTFILES_TEST_REAL_MV=${DOTFILES_TEST_REAL_MV:-} \
    DOTFILES_TEST_REAL_RM=${DOTFILES_TEST_REAL_RM:-} \
    DOTFILES_TEST_RM_FAILURE_MARKER=${DOTFILES_TEST_RM_FAILURE_MARKER:-} \
    NVM_BIN=$nvm_bin \
    SHELL=$configured_shell \
    HOME=$home \
    XDG_DATA_HOME=$home/.local/share \
    XDG_CONFIG_HOME=$home/.config \
    PATH=$deploy_path \
    "$ROOT_DIR/vim/deploy.sh" --dotfiles-setup-child
}

test_linux_deploy_manages_bash_editor_block_idempotently() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local bashrc="$home/.bashrc"
    mkdir -p "$home" "$node_prefix/bin"
    printf '%s\n' '# existing bash content' "alias nvim='false'" > "$bashrc"
    make_stub_bin "$fakebin" "$home" "0.10.0"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "" "" no /bin/bash

    assert_contains "$bashrc" '# >>> dotfiles nvim editor >>>'
    assert_contains "$bashrc" '# <<< dotfiles nvim editor <<<'
    assert_contains "$bashrc" '# Escape nvim so an existing alias cannot redirect these mappings.'
    assert_contains "$bashrc" "alias vim='\\nvim'"
    assert_contains "$bashrc" "alias vi='\\nvim'"
    assert_contains "$bashrc" "alias v='\\nvim'"
    local editor
    editor=$(EDITOR=emacs HOME="$home" PATH="$home/.local/bin:/usr/bin:/bin" \
        bash --noprofile --rcfile "$bashrc" -ic 'printf %s "$EDITOR"')
    [ "$editor" = nvim ] || fail "Bash editor block did not force nvim: $editor"
    DOTFILES_TEST_LOG="$log" HOME="$home" \
        PATH="$home/.local/bin:$fakebin:/usr/bin:/bin" \
        bash --noprofile --rcfile "$bashrc" -ic \
        'vim --from-vim; vi --from-vi; v --from-v' >/dev/null 2>&1
    assert_contains "$log" 'managed-nvim --from-vim'
    assert_contains "$log" 'managed-nvim --from-vi'
    assert_contains "$log" 'managed-nvim --from-v'

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "" "" no /bin/bash

    [ "$(grep -cF '# >>> dotfiles nvim editor >>>' "$bashrc")" -eq 1 ] || fail "Bash editor block has duplicate begin markers"
    [ "$(grep -cF '# <<< dotfiles nvim editor <<<' "$bashrc")" -eq 1 ] || fail "Bash editor block has duplicate end markers"
    [ "$(find "$home" -maxdepth 1 -name '.bashrc.bak.*' | wc -l)" -eq 1 ] || fail "Bash editor block created an extra backup"
}

test_linux_deploy_manages_zsh_editor_block_idempotently() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local zshrc="$home/.zshrc"
    mkdir -p "$home" "$node_prefix/bin"
    printf '%s\n' '# existing zsh content' "alias nvim='false'" > "$zshrc"
    make_stub_bin "$fakebin" "$home" "0.10.0"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "" "" no /bin/zsh

    assert_contains "$zshrc" '# >>> dotfiles nvim editor >>>'
    assert_contains "$zshrc" '# <<< dotfiles nvim editor <<<'
    assert_contains "$zshrc" '# Escape nvim so an existing alias cannot redirect these mappings.'
    assert_contains "$zshrc" "alias vim='\\nvim'"
    assert_contains "$zshrc" "alias vi='\\nvim'"
    assert_contains "$zshrc" "alias v='\\nvim'"
    local editor
    editor=$(EDITOR=emacs HOME="$home" PATH="$home/.local/bin:/usr/bin:/bin" \
        zsh -f -c 'source "$1"; printf %s "$EDITOR"' zsh "$zshrc")
    [ "$editor" = nvim ] || fail "Zsh editor block did not force nvim: $editor"
    DOTFILES_TEST_LOG="$log" HOME="$home" \
        PATH="$home/.local/bin:$fakebin:/usr/bin:/bin" \
        zsh -f -c 'source "$1"; eval "$2"' zsh "$zshrc" \
        'vim --from-vim; vi --from-vi; v --from-v'
    assert_contains "$log" 'managed-nvim --from-vim'
    assert_contains "$log" 'managed-nvim --from-vi'
    assert_contains "$log" 'managed-nvim --from-v'

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "" "" no /bin/zsh

    [ "$(grep -cF '# >>> dotfiles nvim editor >>>' "$zshrc")" -eq 1 ] || fail "Zsh editor block has duplicate begin markers"
    [ "$(grep -cF '# <<< dotfiles nvim editor <<<' "$zshrc")" -eq 1 ] || fail "Zsh editor block has duplicate end markers"
    [ "$(find "$home" -maxdepth 1 -name '.zshrc.bak.*' | wc -l)" -eq 1 ] || fail "Zsh editor block created an extra backup"
}

test_linux_deploy_rejects_malformed_editor_markers_without_replacing_rc() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local bashrc="$home/.bashrc"
    local saved="$tmp/bashrc.saved"
    local output="$tmp/deploy.out"
    local status=0
    mkdir -p "$home" "$node_prefix/bin"
    printf '%s\n' '# existing bash content' '# >>> dotfiles nvim editor >>>' '# missing end marker' > "$bashrc"
    cp "$bashrc" "$saved"
    make_stub_bin "$fakebin" "$home" "0.12.4"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "" "" no /bin/bash > "$output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "malformed editor markers were accepted"
    cmp -s "$saved" "$bashrc" || fail "malformed-marker deployment replaced .bashrc"
    [ "$(find "$home" -maxdepth 1 -name '.bashrc.bak.*' | wc -l)" -eq 0 ] || fail "malformed-marker deployment created a backup"
}

test_linux_deploy_rejects_unsupported_shell_without_replacing_rc() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local bashrc="$home/.bashrc"
    local zshrc="$home/.zshrc"
    local saved_bashrc="$tmp/bashrc.saved"
    local saved_zshrc="$tmp/zshrc.saved"
    local output="$tmp/deploy.out"
    local status=0
    mkdir -p "$home" "$node_prefix/bin"
    printf '# existing bash content\n' > "$bashrc"
    printf '# existing zsh content\n' > "$zshrc"
    cp "$bashrc" "$saved_bashrc"
    cp "$zshrc" "$saved_zshrc"
    make_stub_bin "$fakebin" "$home" "0.12.4"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "" "" no /bin/fish > "$output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "unsupported shell was accepted"
    cmp -s "$saved_bashrc" "$bashrc" || fail "unsupported-shell deployment replaced .bashrc"
    cmp -s "$saved_zshrc" "$zshrc" || fail "unsupported-shell deployment replaced .zshrc"
}

test_linux_redeploy_moves_editor_block_after_late_override() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local bashrc="$home/.bashrc"
    mkdir -p "$home" "$node_prefix/bin"
    cat > "$bashrc" <<'EOF'
# >>> dotfiles nvim editor >>>
export EDITOR=vim
# <<< dotfiles nvim editor <<<
export EDITOR=emacs
EOF
    make_stub_bin "$fakebin" "$home" "0.10.0"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "" "" no /bin/bash

    assert_before "$bashrc" 'export EDITOR=emacs' '# >>> dotfiles nvim editor >>>'
    local editor
    editor=$(EDITOR=code HOME="$home" PATH="$home/.local/bin:/usr/bin:/bin" \
        bash --noprofile --rcfile "$bashrc" -ic 'printf %s "$EDITOR"')
    [ "$editor" = nvim ] || fail "late Bash editor override won after redeploy: $editor"
}

test_linux_editor_block_failed_commit_cleans_backup_before_retry() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local bashrc="$home/.bashrc"
    local saved="$tmp/bashrc.saved"
    local failure_marker="$tmp/mv-failed"
    local output="$tmp/deploy.out"
    local status=0
    mkdir -p "$home" "$node_prefix/bin"
    printf '# existing bash content\n' > "$bashrc"
    cp "$bashrc" "$saved"
    make_stub_bin "$fakebin" "$home" "0.12.4"
    install_failing_mv_stub "$fakebin"

    DOTFILES_TEST_FAIL_MV_DEST="$bashrc" \
    DOTFILES_TEST_MV_FAILURE_MARKER="$failure_marker" \
    DOTFILES_TEST_REAL_MV=$(command -v mv) \
        run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "" "" no /bin/bash > "$output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "editor-block commit failure was reported as success"
    [ -f "$failure_marker" ] || fail "editor-block commit failure injection did not run"
    cmp -s "$saved" "$bashrc" || fail "failed editor-block commit replaced .bashrc"
    [ "$(find "$home" -maxdepth 1 -name '.bashrc.bak.*' | wc -l)" -eq 0 ] || fail "failed editor-block commit retained a backup"

    DOTFILES_TEST_FAIL_MV_DEST="$bashrc" \
    DOTFILES_TEST_MV_FAILURE_MARKER="$failure_marker" \
    DOTFILES_TEST_REAL_MV=$(command -v mv) \
        run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "" "" no /bin/bash

    assert_contains "$bashrc" '# >>> dotfiles nvim editor >>>'
    [ "$(find "$home" -maxdepth 1 -name '.bashrc.bak.*' | wc -l)" -eq 1 ] || fail "editor-block retry did not leave exactly one backup"
}

test_linux_deploy_rejects_symlinked_editor_rc() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local bashrc="$home/.bashrc"
    local referent="$home/bashrc.actual"
    local output="$tmp/deploy.out"
    local status=0
    mkdir -p "$home" "$node_prefix/bin"
    printf '# linked bash content\n' > "$referent"
    ln -s "$referent" "$bashrc"
    make_stub_bin "$fakebin" "$home" "0.12.4"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "" "" no /bin/bash > "$output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "symlinked editor rc was accepted"
    [ -L "$bashrc" ] || fail "symlinked editor rc was replaced"
    [ "$(cat "$referent")" = '# linked bash content' ] || fail "symlinked editor rc referent changed"
    [ "$(find "$home" -maxdepth 1 -name '.bashrc.bak.*' | wc -l)" -eq 0 ] || fail "symlinked editor rc created a backup"
}

test_linux_deploy_bootstraps_nvim_and_providers() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    mkdir -p "$home" "$node_prefix/bin"
    make_stub_bin "$fakebin" "$home" "0.10.0"
    assert_outdated_nvim_stub "$fakebin/nvim"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "$fakebin:/usr/bin:/bin"

    assert_file "$home/.vimrc"
    [ ! -e "$home/.ideavimrc" ] || fail "fresh deployment installed retired IdeaVim config"
    assert_file "$home/.config/nvim/init.vim"
    assert_dir "$home/.vim/Usnippets"
    assert_file "$home/.vim/dotfiles-providers.vim"
    assert_contains "$home/.vim/dotfiles-providers.vim" "let g:python3_host_prog = '$home/.local/share/dotfiles/nvim-python/bin/python'"
    assert_contains "$home/.vim/dotfiles-providers.vim" "let \$PATH = '$fakebin:' . \$PATH"
    assert_contains "$home/.vim/dotfiles-providers.vim" "let g:coc_node_path = '$fakebin/node'"
    assert_contains "$home/.vim/dotfiles-providers.vim" "let g:node_host_prog = '$node_prefix/bin/neovim-node-host'"
    assert_contains "$log" "uv venv $home/.local/share/dotfiles/nvim-python"
    assert_contains "$log" "uv pip install --python $home/.local/share/dotfiles/nvim-python/bin/python -r $ROOT_DIR/vim/requirements-neovim.txt"
    assert_contains "$log" "npm install -g neovim"
    assert_contains "$log" "nvim --headless +PlugInstall +qall"
}

test_linux_deploy_preserves_retired_ideavim_config() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local ideavim="$home/.ideavimrc"
    local saved="$tmp/ideavim.saved"
    mkdir -p "$home" "$node_prefix/bin"
    printf 'user-owned IdeaVim remnant\n' > "$ideavim"
    cp "$ideavim" "$saved"
    make_stub_bin "$fakebin" "$home" "0.12.4"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix"

    cmp -s "$saved" "$ideavim" || fail "deployment changed the retired user-side IdeaVim config"
}

test_linux_deploy_uses_managed_nvim_after_node_path_prepend() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local managed_nvim="$home/.local/share/dotfiles/nvim-linux-x86_64/bin/nvim"
    mkdir -p "$home" "$node_prefix/bin"
    make_stub_bin "$fakebin" "$home" "0.10.0"
    assert_outdated_nvim_stub "$fakebin/nvim"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "$fakebin:/usr/bin:/bin"

    [ -x "$managed_nvim" ] || fail "managed Neovim was not installed: $managed_nvim"
    assert_contains "$home/.vim/dotfiles-providers.vim" "let g:coc_node_path = '$fakebin/node'"
    assert_not_contains "$log" "path-nvim --headless +PlugInstall +qall"
    assert_contains "$log" "managed-nvim --headless +PlugInstall +qall"
}

test_linux_deploy_keeps_current_nvim() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    mkdir -p "$home" "$node_prefix/bin"
    make_stub_bin "$fakebin" "$home" "0.12.4"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix"

    if grep -Fq 'nvim-linux-x86_64.tar.gz' "$log"; then
        fail "deploy downloaded Neovim despite a current nvim on PATH"
    fi
}

test_linux_vim_plug_download_is_etag_conditional() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local plugin="$home/.vim/autoload/plug.vim"
    local etag="$plugin.etag"
    mkdir -p "$home" "$node_prefix/bin"
    make_stub_bin "$fakebin" "$home" "0.12.4"

    DOTFILES_TEST_VIM_PLUG_CONTENT=first \
        DOTFILES_TEST_VIM_PLUG_ETAG='"etag-1"' \
        run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix"

    assert_contains "$plugin" first
    assert_contains "$etag" '"etag-1"'
    assert_contains "$log" "--etag-save"

    DOTFILES_TEST_VIM_PLUG_UNCHANGED=yes \
        DOTFILES_TEST_VIM_PLUG_CONTENT=unexpected \
        DOTFILES_TEST_VIM_PLUG_ETAG='"etag-2"' \
        run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix"

    assert_contains "$plugin" first
    assert_contains "$etag" '"etag-1"'
    assert_contains "$log" "--etag-compare $etag"

    DOTFILES_TEST_VIM_PLUG_CONTENT=second \
        DOTFILES_TEST_VIM_PLUG_ETAG='"etag-2"' \
        run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix"

    assert_contains "$plugin" second
    assert_contains "$etag" '"etag-2"'
}

test_linux_deploy_keeps_existing_python_provider_env() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local python_env="$home/.local/share/dotfiles/nvim-python"
    mkdir -p "$home" "$node_prefix/bin" "$python_env/bin"
    make_stub_bin "$fakebin" "$home" "0.12.4"
    cat > "$python_env/bin/python" <<'PY'
#!/usr/bin/env bash
exit 0
PY
    chmod +x "$python_env/bin/python"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix"

    if grep -Fq "uv venv $python_env" "$log"; then
        fail "deploy recreated an existing Neovim Python provider environment"
    fi
    assert_contains "$log" "uv pip install --python $python_env/bin/python -r $ROOT_DIR/vim/requirements-neovim.txt"
}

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

test_linux_deploy_refines_uv_once_and_skips_broken_path_candidate() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local python_env="$home/.local/share/dotfiles/nvim-python"
    mkdir -p "$home" "$node_prefix/bin"
    make_stub_bin "$fakebin" "$home" "0.12.4"
    cat > "$home/.local/bin/uv" <<'UV'
#!/usr/bin/env bash
printf 'local-uv %s\n' "$*" >> "$DOTFILES_TEST_LOG"
if [ "${1:-}" = "venv" ]; then
    mkdir -p "$2/bin"
    cat > "$2/bin/python" <<'PY'
#!/usr/bin/env bash
exit 0
PY
    chmod +x "$2/bin/python"
fi
UV
    chmod +x "$home/.local/bin/uv"

    DOTFILES_TEST_BROKEN_PATH_UV=yes \
        run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix"

    assert_contains "$log" "path-uv --version"
    assert_contains "$log" "local-uv --version"
    assert_contains "$log" "local-uv venv $python_env"
    assert_contains "$log" "local-uv pip install --python $python_env/bin/python -r $ROOT_DIR/vim/requirements-neovim.txt"

    local invalid_path_uv_calls
    invalid_path_uv_calls=$(grep -F "path-uv " "$log" | grep -Fv "path-uv --version" || true)
    if [ -n "$invalid_path_uv_calls" ]; then
        fail "broken PATH uv was used after its failed proof: $invalid_path_uv_calls"
    fi
}

test_linux_deploy_uses_proven_uv_after_bare_path_changes() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local python_env="$home/.local/share/dotfiles/nvim-python"
    mkdir -p "$home" "$node_prefix/bin"
    make_stub_bin "$fakebin" "$home" "0.12.4"

    uv() {
        if [ ! -f "$HOME/.uv-proof-complete" ]; then
            "$DOTFILES_TEST_PROVEN_UV" "$@"
            return
        fi

        printf 'decoy-uv %s\n' "$*" >> "$DOTFILES_TEST_LOG"
        if [ "${1:-}" = "venv" ]; then
            mkdir -p "$2/bin"
            cat > "$2/bin/python" <<'PY'
#!/usr/bin/env bash
exit 0
PY
            chmod +x "$2/bin/python"
        fi
    }
    export -f uv

    DOTFILES_TEST_PROVEN_UV="$fakebin/uv" DOTFILES_TEST_UV_CREATE_DECOY=yes \
        run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix"

    unset -f uv

    assert_contains "$log" "path-uv --version"
    assert_contains "$log" "path-uv venv $python_env"
    assert_contains "$log" "path-uv pip install --python $python_env/bin/python -r $ROOT_DIR/vim/requirements-neovim.txt"
    assert_not_contains "$log" "decoy-uv venv"
    assert_not_contains "$log" "decoy-uv pip"
}

test_linux_deploy_ignores_hostile_outer_xdg_paths() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local hostile_data="$tmp/hostile-data"
    local hostile_config="$tmp/hostile-config"
    mkdir -p "$home" "$node_prefix/bin" "$hostile_data" "$hostile_config"
    printf 'keep\n' > "$hostile_data/marker"
    printf 'keep\n' > "$hostile_config/marker"
    make_stub_bin "$fakebin" "$home" "0.12.4"

    XDG_DATA_HOME="$hostile_data" XDG_CONFIG_HOME="$hostile_config" \
        run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix"

    local hostile_contents
    hostile_contents=$(find "$hostile_data" "$hostile_config" -mindepth 1 -printf '%p\n' | sort)
    local expected_contents
    expected_contents=$(printf '%s\n%s\n' "$hostile_config/marker" "$hostile_data/marker" | sort)
    if [ "$hostile_contents" != "$expected_contents" ]; then
        fail "Vim fixture touched hostile outer XDG paths: $hostile_contents"
    fi
}

test_linux_deploy_skips_broken_node_pair_for_valid_nvm_runtime() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local brokenbin="$tmp/broken-bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local nvm_bin="$home/.nvm/versions/node/v24.14.0/bin"
    mkdir -p "$home" "$node_prefix/bin" "$brokenbin"
    make_stub_bin "$fakebin" "$home" "0.12.4"
    add_system_tools "$fakebin"
    rm -f "$fakebin/node" "$fakebin/npm" "$nvm_bin/node"
    write_node_stub "$nvm_bin/node"
    write_javascript_npm "$nvm_bin/npm"

    cat > "$brokenbin/node" <<'EOF'
#!/usr/bin/env bash
printf 'v25.0.0\n'
EOF
    cat > "$brokenbin/npm" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = "--version" ]; then
    printf 'broken-npm --version\n' >> "$DOTFILES_TEST_LOG"
fi
exit 9
EOF
    chmod +x "$brokenbin/node" "$brokenbin/npm"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "$brokenbin:$fakebin"

    assert_contains "$log" "broken-npm --version"
    assert_contains "$home/.vim/dotfiles-providers.vim" "let g:coc_node_path = '$nvm_bin/node'"
}

test_linux_deploy_skips_empty_path_entry_for_absolute_nvm_runtime() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local working_dir="$tmp/working"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local nvm_bin="$home/.nvm/versions/node/v24.14.0/bin"
    mkdir -p "$home" "$node_prefix/bin" "$working_dir"
    make_stub_bin "$fakebin" "$home" "0.12.4"
    add_system_tools "$fakebin"
    cp "$fakebin/node" "$working_dir/node"
    cp "$fakebin/npm" "$working_dir/npm"
    rm -f "$fakebin/node" "$fakebin/npm" "$nvm_bin/node"
    write_node_stub "$nvm_bin/node"
    write_javascript_npm "$nvm_bin/npm"

    (
        cd "$working_dir"
        run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" ":$fakebin"
    )

    assert_contains "$home/.vim/dotfiles-providers.vim" "let g:coc_node_path = '$nvm_bin/node'"
    assert_not_contains "$home/.vim/dotfiles-providers.vim" "let g:coc_node_path = './node'"
}

test_linux_node_provider_uses_javascript_host_with_proven_node_without_nvm_on_path() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home'quoted"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local nvm_bin="$home/.nvm/versions/node/v24.14.0/bin"
    local raw_host="$node_prefix/bin/neovim-node-host"
    local legacy_wrapper="$home/.local/share/dotfiles/nvim-node-host"
    mkdir -p "$home" "$node_prefix/bin" "$(dirname -- "$legacy_wrapper")"
    printf 'obsolete generated wrapper\n' > "$legacy_wrapper"
    make_stub_bin "$fakebin" "$home" "0.12.4"
    add_system_tools "$fakebin"
    rm -f "$fakebin/node" "$fakebin/npm" "$nvm_bin/node"
    write_node_stub "$nvm_bin/node"
    write_javascript_npm "$nvm_bin/npm"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "$fakebin"

    assert_contains "$raw_host" '#!/usr/bin/env node'
    [ ! -e "$legacy_wrapper" ] || fail "obsolete Node-host wrapper remains: $legacy_wrapper"

    local provider_config="$home/.vim/dotfiles-providers.vim"
    local vim_nvm_bin
    vim_nvm_bin=$(printf '%s' "$nvm_bin" | sed "s/'/''/g")
    assert_contains "$provider_config" "let \$PATH = '$vim_nvm_bin:' . \$PATH"
    assert_contains "$provider_config" "let g:node_host_prog = '$raw_host'"

    local configured_host
    configured_host=$(sed -n "s/^let g:node_host_prog = '\\(.*\\)'$/\\1/p" "$provider_config")
    local configured_path_line
    configured_path_line=$(grep -F 'let $PATH = ' "$provider_config")
    local path_prefix="let \$PATH = '"
    local path_suffix=":' . \$PATH"
    local configured_node_bin
    configured_node_bin=${configured_path_line#"$path_prefix"}
    configured_node_bin=${configured_node_bin%"$path_suffix"}
    configured_node_bin=${configured_node_bin//"''"/"'"}
    [ "$configured_node_bin" = "$nvm_bin" ] || fail "provider PATH did not decode to the proven Node directory"

    local probes_before
    probes_before=$(grep -Fc 'raw-node-host --version' "$log")
    local probe_output
    local provider_status=0
    probe_output=$(DOTFILES_TEST_LOG="$log" PATH="$configured_node_bin:$fakebin" node "$configured_host" --version) || provider_status=$?
    local probes_after
    probes_after=$(grep -Fc 'raw-node-host --version' "$log")

    [ "$provider_status" -eq 0 ] || fail "configured Node host is not JavaScript consumable by the proven Node"
    [ "$probe_output" = "5.3.0" ] || fail "provider returned unexpected probe output: $probe_output"
    [ "$probes_after" -eq $((probes_before + 1)) ] || fail "provider did not reach the raw host through the proven Node"
}

test_linux_node_host_rejects_relative_npm_prefix() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local working_dir="$tmp/working"
    local log="$tmp/deploy.log"
    local output="$tmp/deploy.out"
    local status=0
    mkdir -p "$home" "$working_dir"
    make_stub_bin "$fakebin" "$home" "0.12.4"

    (
        cd "$working_dir"
        run_deploy_with_stubs "$home" "$fakebin" "$log" "relative-prefix"
    ) > "$output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "relative npm prefix was accepted for the raw Node host"
    assert_contains "$output" "npm global prefix is not an absolute directory"
}

test_linux_node_host_rejects_empty_npm_prefix_before_install() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local output="$tmp/deploy.out"
    local status=0
    mkdir -p "$home"
    make_stub_bin "$fakebin" "$home" "0.12.4"
    cat > "$fakebin/npm" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
    --version)
        printf '10.9.0\n'
        ;;
    prefix)
        printf '\n'
        ;;
    install)
        printf 'empty-prefix install invoked\n' >> "$DOTFILES_TEST_LOG"
        exit 9
        ;;
esac
EOF
    chmod +x "$fakebin/npm"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "unused-prefix" > "$output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "empty npm prefix deployment succeeded"
    assert_contains "$output" "npm global prefix is not an absolute directory"
    assert_not_contains "$log" "empty-prefix install invoked"
}

test_linux_nvim_update_preserves_existing_install_for_malformed_archive() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local output="$tmp/deploy.out"
    local node_prefix="$tmp/node-prefix"
    local managed_root="$home/.local/share/dotfiles"
    local install_dir="$managed_root/nvim-linux-x86_64"
    local status=0
    mkdir -p "$home" "$node_prefix/bin"
    make_stub_bin "$fakebin" "$home" "0.10.0"
    assert_outdated_nvim_stub "$fakebin/nvim"
    install_existing_managed_nvim "$install_dir"

    DOTFILES_TEST_MALFORMED_NVIM_ARCHIVE=yes \
        run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" > "$output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "malformed Neovim archive deployment succeeded"
    assert_existing_managed_nvim_survives "$install_dir"
    assert_no_nvim_transaction_artifacts "$managed_root"
}

test_linux_nvim_update_rolls_back_failed_final_move() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local output="$tmp/deploy.out"
    local node_prefix="$tmp/node-prefix"
    local managed_root="$home/.local/share/dotfiles"
    local install_dir="$managed_root/nvim-linux-x86_64"
    local failure_marker="$tmp/mv-failed"
    local status=0
    mkdir -p "$home" "$node_prefix/bin"
    make_stub_bin "$fakebin" "$home" "0.10.0"
    assert_outdated_nvim_stub "$fakebin/nvim"
    install_existing_managed_nvim "$install_dir"
    install_failing_mv_stub "$fakebin"

    DOTFILES_TEST_FAIL_MV_DEST="$install_dir" \
    DOTFILES_TEST_MV_FAILURE_MARKER="$failure_marker" \
    DOTFILES_TEST_REAL_MV=$(command -v mv) \
        run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" > "$output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "Neovim final-move failure was reported as success"
    [ -f "$failure_marker" ] || fail "final-move failure injection did not run"
    assert_existing_managed_nvim_survives "$install_dir"
    assert_no_nvim_transaction_artifacts "$managed_root"
}

test_linux_nvim_update_restores_launcher_after_destructive_update_failure() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local output="$tmp/deploy.out"
    local node_prefix="$tmp/node-prefix"
    local managed_root="$home/.local/share/dotfiles"
    local install_dir="$managed_root/nvim-linux-x86_64"
    local launcher="$home/.local/bin/nvim"
    local launcher_target="$install_dir/bin/nvim"
    local failure_marker="$tmp/launcher-failed"
    local status=0
    mkdir -p "$home/.local/bin" "$node_prefix/bin"
    make_stub_bin "$fakebin" "$home" "0.10.0"
    install_existing_managed_nvim "$install_dir" "0.10.0"
    ln -s "$launcher_target" "$launcher"
    install_failing_mv_stub "$fakebin"
    install_failing_launcher_ln_stub "$fakebin"

    DOTFILES_TEST_FAIL_LAUNCHER_DEST="$launcher" \
    DOTFILES_TEST_FAIL_MV_DEST="$launcher" \
    DOTFILES_TEST_MV_FAILURE_MARKER="$failure_marker" \
    DOTFILES_TEST_REAL_LN=$(command -v ln) \
    DOTFILES_TEST_REAL_MV=$(command -v mv) \
    DOTFILES_TEST_REAL_RM=$(command -v rm) \
        run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" > "$output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "destructive launcher update failure was reported as success"
    [ -f "$failure_marker" ] || fail "launcher failure injection did not run"
    assert_existing_managed_nvim_survives "$install_dir"
    assert_launcher_matches "$launcher" "$launcher_target"
    assert_no_nvim_transaction_artifacts "$managed_root"
    assert_no_launcher_transaction_artifacts "$home/.local/bin"
}

test_linux_nvim_cleanup_restores_backup_after_removal_error() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local output="$tmp/deploy.out"
    local node_prefix="$tmp/node-prefix"
    local managed_root="$home/.local/share/dotfiles"
    local install_dir="$managed_root/nvim-linux-x86_64"
    local launcher="$home/.local/bin/nvim"
    local launcher_target="$install_dir/bin/nvim"
    local launcher_failure="$tmp/launcher-failed"
    local rm_failure="$tmp/rm-failed"
    local status=0
    mkdir -p "$home/.local/bin" "$node_prefix/bin"
    make_stub_bin "$fakebin" "$home" "0.10.0"
    install_existing_managed_nvim "$install_dir" "0.10.0"
    ln -s "$launcher_target" "$launcher"
    install_failing_mv_stub "$fakebin"
    install_failing_launcher_ln_stub "$fakebin"
    install_failing_cleanup_rm_stub "$fakebin"

    DOTFILES_TEST_FAIL_CLEANUP_RM_DEST="$install_dir" \
    DOTFILES_TEST_FAIL_LAUNCHER_DEST="$launcher" \
    DOTFILES_TEST_FAIL_MV_DEST="$launcher" \
    DOTFILES_TEST_MV_FAILURE_MARKER="$launcher_failure" \
    DOTFILES_TEST_REAL_LN=$(command -v ln) \
    DOTFILES_TEST_REAL_MV=$(command -v mv) \
    DOTFILES_TEST_REAL_RM=$(command -v rm) \
    DOTFILES_TEST_RM_FAILURE_MARKER="$rm_failure" \
        run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" > "$output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "cleanup removal error was reported as success"
    [ "$status" -eq 1 ] || fail "cleanup changed the original deployment status: $status"
    [ -f "$launcher_failure" ] || fail "launcher failure injection did not run"
    [ -f "$rm_failure" ] || fail "cleanup removal failure injection did not run"
    assert_existing_managed_nvim_survives "$install_dir"
    assert_launcher_matches "$launcher" "$launcher_target"
    assert_no_nvim_transaction_artifacts "$managed_root"
    assert_no_launcher_transaction_artifacts "$home/.local/bin"
}

test_linux_provider_commit_failure_preserves_existing_config() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local output="$tmp/deploy.out"
    local node_prefix="$tmp/node-prefix"
    local provider_config="$home/.vim/dotfiles-providers.vim"
    local legacy_wrapper="$home/.local/share/dotfiles/nvim-node-host"
    local failure_marker="$tmp/mv-failed"
    local status=0
    mkdir -p "$home/.vim" "$node_prefix/bin" "$(dirname -- "$legacy_wrapper")"
    make_stub_bin "$fakebin" "$home" "0.12.4"
    printf 'existing provider config\n' > "$provider_config"
    printf 'existing legacy wrapper\n' > "$legacy_wrapper"
    install_failing_mv_stub "$fakebin"

    DOTFILES_TEST_FAIL_MV_DEST="$provider_config" \
    DOTFILES_TEST_MV_FAILURE_MARKER="$failure_marker" \
    DOTFILES_TEST_REAL_MV=$(command -v mv) \
        run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" > "$output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "provider commit failure was reported as success"
    [ -f "$failure_marker" ] || fail "provider commit failure injection did not run"
    [ "$(cat "$provider_config")" = "existing provider config" ] || fail "existing provider config changed after failed commit"
    [ "$(cat "$legacy_wrapper")" = "existing legacy wrapper" ] || fail "legacy wrapper changed before provider commit"

    local provider_temps
    provider_temps=$(find "$home/.vim" -mindepth 1 -maxdepth 1 -name '.dotfiles-providers.*' -print)
    [ -z "$provider_temps" ] || fail "provider temporary files remain: $provider_temps"
}

test_linux_deploy_resolves_inactive_nvm_runtime() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local nvm_bin="$home/.nvm/versions/node/v24.14.0/bin"
    mkdir -p "$home" "$node_prefix/bin"
    make_stub_bin "$fakebin" "$home" "0.12.4"
    add_system_tools "$fakebin"
    rm -f "$nvm_bin/node"
    write_node_stub "$nvm_bin/node"
    write_javascript_npm "$nvm_bin/npm"
    mkdir -p "$home/.nvm/versions/node/v25.0.0/bin"
    cp "$fakebin/node" "$home/.nvm/versions/node/v25.0.0/bin/node"
    rm "$fakebin/node" "$fakebin/npm"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "$fakebin"

    assert_contains "$log" "npm install -g neovim"
    assert_contains "$home/.vim/dotfiles-providers.vim" "let g:coc_node_path = '$nvm_bin/node'"
    assert_contains "$home/.vim/dotfiles-providers.vim" "let \$PATH = '$nvm_bin:' . \$PATH"
    assert_contains "$home/.vim/dotfiles-providers.vim" "let g:node_host_prog = '$node_prefix/bin/neovim-node-host'"
}

test_inactive_nvm_fixture_is_hermetic() {
    local test_body
    test_body=$(sed -n \
        '/^test_linux_deploy_resolves_inactive_nvm_runtime() {$/,/^}$/p' \
        "$ROOT_DIR/tests/vim_deploy_test.sh")

    if grep -Fq 'command -v node' <<< "$test_body"; then
        fail "inactive-nvm fixture consults Node from the host PATH"
    fi
    if grep -Fq 'ln -s "$real_node"' <<< "$test_body"; then
        fail "inactive-nvm fixture symlinks Node from the host"
    fi
    if ! grep -Fq 'write_node_stub "$nvm_bin/node"' <<< "$test_body"; then
        fail "inactive-nvm fixture does not install its own Node stub"
    fi
}

test_linux_deploy_resolves_complete_nvm_bin_runtime() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local node_prefix="$tmp/node-prefix"
    local nvm_bin="$tmp/nvm-bin"
    mkdir -p "$home" "$node_prefix/bin" "$nvm_bin"
    make_stub_bin "$fakebin" "$home" "0.12.4"
    add_system_tools "$fakebin"
    cp "$fakebin/node" "$nvm_bin/node"
    cp "$fakebin/npm" "$nvm_bin/npm"
    rm "$fakebin/npm"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" "$fakebin" "$nvm_bin"

    assert_contains "$log" "npm install -g neovim"
    assert_contains "$home/.vim/dotfiles-providers.vim" "let g:coc_node_path = '$nvm_bin/node'"
    assert_contains "$home/.vim/dotfiles-providers.vim" "let \$PATH = '$nvm_bin:' . \$PATH"
    assert_contains "$home/.vim/dotfiles-providers.vim" "let g:node_host_prog = '$node_prefix/bin/neovim-node-host'"
}

test_linux_deploy_rejects_missing_node_host() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    local home="$tmp/home"
    local fakebin="$tmp/bin"
    local log="$tmp/deploy.log"
    local output="$tmp/deploy.out"
    local node_prefix="$tmp/node-prefix"
    local provider_config="$home/.vim/dotfiles-providers.vim"
    local invalid_host="$node_prefix/bin/neovim-node-host"
    local status=0
    mkdir -p "$home" "$node_prefix/bin"
    make_stub_bin "$fakebin" "$home" "0.12.4"

    run_deploy_with_stubs "$home" "$fakebin" "$log" "$node_prefix" \
        "$fakebin:$home/.local/bin:/usr/bin:/bin" "" "yes" > "$output" 2>&1 || status=$?

    if [ "$status" -eq 0 ]; then
        if [ -f "$provider_config" ] && grep -Fq -- "$invalid_host" "$provider_config"; then
            fail "deploy succeeded and wrote a non-executable Node host to the provider config"
        fi
        fail "deploy succeeded without an executable Node host"
    fi
    assert_contains "$output" "Neovim Node provider host is not executable: $invalid_host"
    if [ -f "$provider_config" ]; then
        assert_not_contains "$provider_config" "$invalid_host"
    fi
}

assert_linux_node_provider_contract() {
    local deploy="$ROOT_DIR/vim/deploy.sh"

    assert_contains "$deploy" 'canonical_bin=$(cd -- "$bin" 2>/dev/null && pwd -P) || return 1'
    assert_contains "$deploy" 'PATH="$canonical_bin:$PATH" "$node_path" --version'
    assert_contains "$deploy" 'PATH="$canonical_bin:$PATH" "$npm_path" --version'
    assert_contains "$deploy" 'NODE_PATH="$node_path"'
    assert_contains "$deploy" 'NPM_PATH="$npm_path"'
    assert_contains "$deploy" "let g:coc_node_path"
    assert_contains "$deploy" "let g:node_host_prog"
}

assert_linux_guard_contract() {
    local deploy="$ROOT_DIR/vim/deploy.sh"

    assert_contains "$deploy" "set -euo pipefail"
    assert_contains "$deploy" 'if [ ! -x "$NVIM_PYTHON_ENV/bin/python" ]; then'
    assert_contains "$deploy" 'if [ ! -x "$RAW_NODE_HOST" ]; then'
    assert_contains "$deploy" "Neovim Node provider host is not executable"
    assert_contains "$deploy" 'if ! "$NODE_PATH" "$RAW_NODE_HOST" --version'
}

assert_windows_node_provider_contract() {
    local deploy="$ROOT_DIR/vim/deploy.ps1"

    assert_contains "$deploy" '$nodeCandidate = Get-Command node -CommandType Application -ErrorAction SilentlyContinue'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $nodeCandidate -Arguments @("--version")'
    assert_contains "$deploy" '$provenNodeCommand = $nodeCandidate'
    assert_contains "$deploy" '$npmCandidate = Get-Command npm -CommandType Application -ErrorAction SilentlyContinue'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $npmCandidate -Arguments @("--version")'
    assert_contains "$deploy" '$provenNpmCommand = $npmCandidate'
    assert_contains "$deploy" '$npmRootOutput = Invoke-CheckedNativeCommand -Command $provenNpmCommand -Arguments @("root", "-g") -CaptureOutput'
    assert_contains "$deploy" '$absoluteNpmRoot = ConvertTo-AbsoluteWindowsPath -Path $npmRootCandidate -Description "npm global root"'
    assert_contains "$deploy" '$nodeHostJavaScript = Join-Path $absoluteNpmRoot "neovim\bin\cli.js"'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $provenNpmCommand -Arguments @("install", "-g", "neovim")'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $provenNodeCommand -Arguments @($nodeHostJavaScript, "--version")'
    assert_contains "$deploy" '$provenNodeHostPath = $nodeHostJavaScript'
    assert_contains "$deploy" 'let g:python3_host_prog = '\''$(ConvertTo-VimPath $provenPythonCommand.Source)'\'''
    assert_contains "$deploy" 'let g:coc_node_path = '\''$(ConvertTo-VimPath $provenNodeCommand.Source)'\'''
    assert_contains "$deploy" 'let `$PATH = '\''$(ConvertTo-VimPath $nodeCommandDirectory);'\'' . `$PATH'
    assert_contains "$deploy" 'let g:node_host_prog = '\''$(ConvertTo-VimPath $provenNodeHostPath)'\'''
}

assert_windows_checked_failure_contract() {
    local deploy="$ROOT_DIR/vim/deploy.ps1"

    assert_contains "$deploy" 'function Invoke-CheckedNativeCommand'
    assert_contains "$deploy" '$exitCode = $LASTEXITCODE'
    assert_contains "$deploy" 'if ($exitCode -ne 0) {'
    assert_contains "$deploy" 'throw "Native command failed with exit code ${exitCode}'
}

test_windows_deploy_uses_script_root_for_batch_helper() {
    assert_contains "$ROOT_DIR/vim/deploy.ps1" '$batchHelper = Get-Command "$PSScriptRoot\deploy_dot_vim_dir.bat"'
    assert_contains "$ROOT_DIR/vim/deploy.ps1" 'Invoke-CheckedNativeCommand -Command $batchHelper -Arguments @()'
}

test_windows_checked_boundary_accepts_empty_arguments() {
    local deploy="$ROOT_DIR/vim/deploy.ps1"

    assert_contains "$deploy" '[AllowEmptyCollection()]'
    assert_contains "$deploy" '[string[]]$Arguments'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $batchHelper -Arguments @()'
}

test_windows_checked_boundary_requires_application_commands() {
    local deploy="$ROOT_DIR/vim/deploy.ps1"

    assert_contains "$deploy" '[System.Management.Automation.ApplicationInfo]$Command'
    assert_not_contains "$deploy" '[System.Management.Automation.CommandInfo]$Command'
}

test_windows_deploy_uses_uv_python_provider() {
    local deploy="$ROOT_DIR/vim/deploy.ps1"

    assert_not_contains "$deploy" "micromamba"
    assert_not_contains "$deploy" "MAMBA_ROOT_PREFIX"
    assert_not_contains "$deploy" '$corePowerShellCommand'
    assert_not_contains "$deploy" '$uvDeploy'
    assert_contains "$deploy" '$pathUvCommand = Get-Command uv -CommandType Application -ErrorAction SilentlyContinue'
    assert_contains "$deploy" '$localUv = Join-Path $HOME ".local\bin\uv.exe"'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $uvCandidate -Arguments @("--version")'
    assert_contains "$deploy" '$provenUvCommand = $uvCandidate'
    assert_contains "$deploy" '$pythonEnv = Join-Path $env:LOCALAPPDATA "dotfiles\nvim-python"'
    assert_contains "$deploy" '$pythonHost = Join-Path $pythonEnv "Scripts\python.exe"'
    assert_contains "$deploy" 'if (-not (Test-Path $pythonHost)) {'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $provenUvCommand -Arguments @("venv", $pythonEnv)'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $provenUvCommand -Arguments @("pip", "install", "--python", $pythonHost, "-r", $requirements)'
}

test_windows_provider_uses_resolved_python_and_node_commands() {
    local deploy="$ROOT_DIR/vim/deploy.ps1"

    assert_windows_node_provider_contract
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $pythonCandidate -Arguments @("-c", "import sys; print(sys.base_prefix)") -CaptureOutput'
    assert_contains "$deploy" '$provenPythonCommand = $pythonCandidate'
    assert_contains "$deploy" 'Get-ChildItem -Path $pythonBase -Filter "python3*.dll" -File'
    assert_not_matches "$deploy" 'python3[0-9]+\.dll'
    assert_before "$deploy" '$pathUvCommand = Get-Command uv' 'Write-Host "    Copying Configurations"'
    assert_before "$deploy" '$npmCandidate = Get-Command npm' 'Write-Host "    Copying Configurations"'
}

test_windows_native_operations_use_checked_boundary() {
    local deploy="$ROOT_DIR/vim/deploy.ps1"

    assert_windows_checked_failure_contract
    assert_contains "$deploy" '[string[]]$Arguments'
    assert_contains "$deploy" '& $Command.Source @Arguments'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $scoopCommand -Arguments @("install", "main/vim")'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $scoopCommand -Arguments @("install", "main/neovim")'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $scoopCommand -Arguments @("install", "main/nodejs")'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $provenUvCommand -Arguments @("venv", $pythonEnv)'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $provenUvCommand -Arguments @("pip", "install", "--python", $pythonHost, "-r", $requirements)'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $provenNpmCommand -Arguments @("install", "-g", "neovim")'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $batchHelper -Arguments @()'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $pythonCandidate -Arguments @("-c", "import sys; print(sys.base_prefix)") -CaptureOutput'
    assert_contains "$deploy" 'Invoke-CheckedNativeCommand -Command $nvimCommand -Arguments @("--headless", "+PlugInstall", "+qall")'
    assert_not_contains "$deploy" "scoop install"
    assert_not_contains "$deploy" "nvim --headless +PlugInstall +qall"
}

test_windows_batch_helper_quotes_paths_and_propagates_status() {
    local helper="$ROOT_DIR/vim/deploy_dot_vim_dir.bat"
    local last_line

    assert_contains "$helper" 'SET "SCRIPT_DIR=%~dp0"'
    assert_contains "$helper" 'SET "SNIPPETS_DIR=%SCRIPT_DIR%.vim"'
    assert_contains "$helper" 'SET "TARGET_SNIPPETS_DIR=%UserProfile%\.vim"'
    assert_contains "$helper" 'xcopy /s /f /i /y "%SNIPPETS_DIR%" "%TARGET_SNIPPETS_DIR%"'
    last_line=$(tail -n 1 "$helper" | tr -d '\r')
    [ "$last_line" = 'exit /b %ERRORLEVEL%' ] || fail "batch helper does not end by propagating xcopy status"
}

test_python_provider_settings_are_consolidated() {
    assert_not_contains "$ROOT_DIR/vim/.vimrc" "g:python3_host_prog"
    assert_not_contains "$ROOT_DIR/vim/.vimrc" "g:coc_node_path"
    assert_not_contains "$ROOT_DIR/vim/.vimrc" "pythonthreedll"
    assert_not_contains "$ROOT_DIR/vim/.vimrc" "pythonthreehome"
    assert_contains "$ROOT_DIR/vim/deploy.ps1" '$providerConfig = Join-Path $HOME ".vim\dotfiles-providers.vim"'
    assert_contains "$ROOT_DIR/vim/deploy.ps1" "let g:python3_host_prog"
    assert_contains "$ROOT_DIR/vim/deploy.ps1" "let &pythonthreedll"
    assert_contains "$ROOT_DIR/vim/deploy.ps1" "let &pythonthreehome"
}

test_neovim_remote_keeps_pkg_resources_compatible_setuptools() {
    local requirements="$ROOT_DIR/vim/requirements-neovim.txt"

    assert_matches "$requirements" '^neovim-remote$'
    assert_matches "$requirements" '^setuptools<80\.9$'
}

test_readme_does_not_claim_coc_release_branch_bug() {
    if grep -Fq 'does NOT checkout `coc.nvim` to the `release` branch' "$ROOT_DIR/README.md"; then
        fail "README still contains stale coc.nvim release-branch troubleshooting"
    fi
}

test_readme_selective_deployment_mentions_single_core() {
    local readme="$ROOT_DIR/README.md"

    assert_matches "$readme" '^\./setup\.sh[[:space:]]+vim[[:space:]]+agents[[:space:]]*#[[:space:]]*deploy core, plus the named configs$'
    assert_matches "$readme" '^\.\\setup\.ps1[[:space:]]+vim[[:space:]]+agents[[:space:]]*#[[:space:]]*deploy core, plus the named configs$'
    assert_not_contains "$readme" 'deploy only the named configs'
    assert_contains "$readme" 'Core owns the common tools `jaq`, `uv`, and `pixi`.'
    assert_contains "$readme" 'latest stable release'
    assert_contains "$readme" 'reused immediately without a network or update check'
    assert_contains "$readme" 'Core does not set or relocate `PIXI_HOME`.'
    assert_not_contains "$readme" '## Uv'
}

test_readme_documents_linux_node_provider_resolution() {
    local linux_section
    linux_section=$(readme_section \
        '#### Linux (Ubuntu) [vim/deploy.sh](vim/deploy.sh)' \
        '#### Windows [vim/deploy.ps1](vim/deploy.ps1)')

    assert_text_contains "$linux_section" 'resolves a complete Node/npm runtime from the active `PATH` or nvm'
    assert_text_contains "$linux_section" 'writes the proven Node path as `g:coc_node_path`'
    assert_text_contains "$linux_section" 'prepends the proven Node directory to the editor process `PATH`'
    assert_text_contains "$linux_section" 'points `g:node_host_prog` to the npm package'
    assert_text_contains "$linux_section" 'revalidates `vim-plug` with its saved HTTP ETag and downloads it only when upstream changes'
    assert_text_contains "$linux_section" 'Python requirements are installed on every run, and plugin installation runs each time.'
}

test_readme_documents_windows_provider_runtime() {
    local windows_section
    windows_section=$(readme_section \
        '#### Windows [vim/deploy.ps1](vim/deploy.ps1)' \
        '### Modernization Candidates')

    assert_text_not_contains "$windows_section" "micromamba"
    assert_text_contains "$windows_section" '`%LOCALAPPDATA%\dotfiles\nvim-python`'
    assert_text_contains "$windows_section" 'reconciles [requirements-neovim.txt](vim/requirements-neovim.txt) on every run'
    assert_text_contains "$windows_section" 'derives the Node-provider JavaScript entrypoint from npm'
    assert_text_contains "$windows_section" 'prepends the proven Node directory to the editor process `PATH`'
    assert_text_contains "$windows_section" '`g:python3_host_prog`, `g:coc_node_path`, and `g:node_host_prog`'
    assert_text_contains "$windows_section" 'Only when deployment finds a matching `python3*.dll` under Python'\''s resolved `sys.base_prefix`'
}

test_readme_documents_setup_only_entrypoints() {
    local readme="$ROOT_DIR/README.md"

    assert_contains "$readme" 'the only supported public deployment entrypoints'
    assert_contains "$readme" 'Component deploy scripts are internal implementation files'
    assert_not_contains "$readme" 'Making the top-level setup entrypoints the only supported public interface is deferred'
    assert_not_contains "$readme" 'or the sibling uv deployer'
    assert_contains "$readme" 'not a full deployment entrypoint'
    assert_contains "$readme" "Top-level setup activates Core's user-local executable PATH immediately"
    assert_contains "$readme" 'after Core has established a proven uv command'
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

test_vim_deployment_checklist_matches_implementation() {
    local tasks="$ROOT_DIR/vim/DEPLOYMENT_TASKS.md"

    assert_not_contains "$tasks" "micromamba"
    assert_not_matches "$tasks" 'v16([./]|$)|16\.14\.2'
    if grep -Fqx -- '- [x] Resolve Node, npm, and Node-provider paths on Linux and Windows.' "$tasks"; then
        assert_linux_node_provider_contract
        assert_windows_node_provider_contract
    else
        fail "cross-platform Node/provider checklist claim is not checked"
    fi
    assert_contains "$tasks" '- [x] Update and test README deployment notes.'
    if grep -Fqx -- '- [x] Guard repeatable installations and provider environment creation, and stop on checked deployment failures.' "$tasks"; then
        assert_linux_guard_contract
        assert_windows_checked_failure_contract
    else
        fail "guarded/checked-failure checklist claim is not checked"
    fi
    assert_not_contains "$tasks" '- [x] Make Vim deployment fail-fast and idempotent.'
}

test_linux_deploy_manages_bash_editor_block_idempotently
test_linux_deploy_manages_zsh_editor_block_idempotently
test_linux_deploy_rejects_malformed_editor_markers_without_replacing_rc
test_linux_deploy_rejects_unsupported_shell_without_replacing_rc
test_linux_redeploy_moves_editor_block_after_late_override
test_linux_editor_block_failed_commit_cleans_backup_before_retry
test_linux_deploy_rejects_symlinked_editor_rc
test_linux_deploy_bootstraps_nvim_and_providers
test_linux_deploy_preserves_retired_ideavim_config
test_linux_deploy_uses_managed_nvim_after_node_path_prepend
test_linux_deploy_keeps_current_nvim
test_linux_vim_plug_download_is_etag_conditional
test_linux_deploy_keeps_existing_python_provider_env
test_linux_deploy_uses_proven_uv_after_bare_path_changes
test_linux_deploy_rejects_missing_uv_without_deploying_it
test_linux_deploy_refines_uv_once_and_skips_broken_path_candidate
test_linux_deploy_ignores_hostile_outer_xdg_paths
test_linux_deploy_skips_broken_node_pair_for_valid_nvm_runtime
test_linux_deploy_skips_empty_path_entry_for_absolute_nvm_runtime
test_linux_node_provider_uses_javascript_host_with_proven_node_without_nvm_on_path
test_linux_node_host_rejects_relative_npm_prefix
test_linux_node_host_rejects_empty_npm_prefix_before_install
test_linux_nvim_update_preserves_existing_install_for_malformed_archive
test_linux_nvim_update_rolls_back_failed_final_move
test_linux_nvim_update_restores_launcher_after_destructive_update_failure
test_linux_nvim_cleanup_restores_backup_after_removal_error
test_linux_provider_commit_failure_preserves_existing_config
test_inactive_nvm_fixture_is_hermetic
test_linux_deploy_resolves_inactive_nvm_runtime
test_linux_deploy_resolves_complete_nvm_bin_runtime
test_linux_deploy_rejects_missing_node_host
test_windows_deploy_uses_script_root_for_batch_helper
test_windows_checked_boundary_accepts_empty_arguments
test_windows_checked_boundary_requires_application_commands
test_windows_deploy_uses_uv_python_provider
test_windows_provider_uses_resolved_python_and_node_commands
test_windows_native_operations_use_checked_boundary
test_windows_batch_helper_quotes_paths_and_propagates_status
test_python_provider_settings_are_consolidated
test_neovim_remote_keeps_pkg_resources_compatible_setuptools
test_readme_does_not_claim_coc_release_branch_bug
test_readme_selective_deployment_mentions_single_core
test_readme_documents_linux_node_provider_resolution
test_readme_documents_windows_provider_runtime
test_readme_documents_setup_only_entrypoints
test_current_deployment_decisions_complete_issue_3
test_vim_deployment_checklist_matches_implementation

printf 'vim deploy tests passed\n'
