#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TMP_DIR=$(mktemp -d)
BASH_BIN=$(command -v bash)
trap 'rm -rf "$TMP_DIR"' EXIT
JAQ_LIBRARY="$ROOT_DIR/core/jaq.sh"

TOOL_STUB_DIR="$TMP_DIR/existing-tools/bin"
mkdir -p "$TOOL_STUB_DIR"
for tool in jaq uv pixi; do
    printf '%s\n' \
        '#!/usr/bin/env bash' \
        'if [ -n "${CORE_TOOL_LOG:-}" ]; then' \
        '    printf "%s %s\n" "$(basename "$0")" "$*" >> "$CORE_TOOL_LOG"' \
        'fi' \
        'exit 0' > "$TOOL_STUB_DIR/$tool"
    chmod +x "$TOOL_STUB_DIR/$tool"
done
export PATH="$TOOL_STUB_DIR:$PATH"

bash() {
    "$BASH_BIN" "$@"
}

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

assert_equals() {
    local expected=$1
    local actual=$2
    if [ "$expected" != "$actual" ]; then
        printf 'Expected:\n%s\nActual:\n%s\n' "$expected" "$actual" >&2
        fail "values differ"
    fi
}

assert_file() {
    local file=$1
    [ -f "$file" ] || fail "expected file $file"
}

assert_contains() {
    local file=$1
    local pattern=$2
    grep -Fq -- "$pattern" "$file" || fail "expected '$pattern' in $file"
}

write_executable() {
    local path=$1
    shift
    printf '%s\n' '#!/usr/bin/env bash' "$@" > "$path"
    chmod +x "$path"
}

make_linux_platform_fakes() {
    local bin_dir=$1
    local libc=${2:-gnu}

    write_executable "$bin_dir/uname" \
        'case "$1" in' \
        '    -s) printf Linux ;;' \
        '    -m) printf x86_64 ;;' \
        '    *) exit 94 ;;' \
        'esac'
    if [ "$libc" = musl ]; then
        write_executable "$bin_dir/ldd" 'printf "%s\n" "musl libc"'
    else
        write_executable "$bin_dir/ldd" 'printf "%s\n" "ldd (GNU libc)"'
    fi
}

make_download_fake() {
    local bin_dir=$1

    write_executable "$bin_dir/curl" \
        'output=' \
        'url=' \
        'while [ "$#" -gt 0 ]; do' \
        '    case "$1" in' \
        '        -o) shift; output=$1 ;;' \
        '        https://*) url=$1 ;;' \
        '    esac' \
        '    shift' \
        'done' \
        "cat > \"\$output\" <<'JAQ'" \
        '#!/usr/bin/env bash' \
        'printf "downloaded %s\n" "$*" >> "$JAQ_TEST_LOG"' \
        'exit "${JAQ_TEST_DOWNLOADED_STATUS:-0}"' \
        'JAQ' \
        'printf "%s\n" "$url" >> "$DOWNLOAD_LOG"'
}

test_jaq_asset_matrix() {
    local os arch libc expected
    # shellcheck source=core/jaq.sh
    . "$JAQ_LIBRARY"

    while IFS='|' read -r os arch libc expected; do
        assert_equals "$expected" "$(jaq_asset_name "$os" "$arch" "$libc")"
    done <<'EOF'
Linux|x86_64|gnu|jaq-x86_64-unknown-linux-gnu
Linux|x86_64|musl|jaq-x86_64-unknown-linux-musl
Linux|aarch64|gnu|jaq-aarch64-unknown-linux-gnu
Darwin|x86_64|none|jaq-x86_64-apple-darwin
Darwin|arm64|none|jaq-aarch64-apple-darwin
Windows|x86_64|none|jaq-x86_64-pc-windows-msvc.exe
EOF

    if jaq_asset_name Linux aarch64 musl > "$TMP_DIR/unsupported.out" 2>&1; then
        fail "Linux AArch64 musl unexpectedly resolved"
    fi
    assert_contains "$TMP_DIR/unsupported.out" "unsupported jaq platform: Linux aarch64 musl"

    if jaq_asset_name Darwin i686 none > "$TMP_DIR/unsupported.out" 2>&1; then
        fail "32-bit macOS unexpectedly resolved"
    fi
}

test_jaq_resolver_detects_musl() {
    local case_dir="$TMP_DIR/jaq-musl"
    mkdir -p "$case_dir/bin"
    make_linux_platform_fakes "$case_dir/bin" musl

    assert_equals \
        jaq-x86_64-unknown-linux-musl \
        "$(PATH="$case_dir/bin:/usr/bin:/bin" bash -c '. "$1"; resolve_jaq_asset' bash "$JAQ_LIBRARY")"
}

test_jaq_installs_latest_and_reuses_proven_local_target() {
    local case_dir="$TMP_DIR/jaq-install"
    local local_bin="$case_dir/home/.local/bin"
    local target="$local_bin/jaq"
    mkdir -p "$case_dir/bin"
    make_linux_platform_fakes "$case_dir/bin" gnu
    make_download_fake "$case_dir/bin"

    DOWNLOAD_LOG="$case_dir/download.log" JAQ_TEST_LOG="$case_dir/jaq.log" \
        PATH="$case_dir/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_jaq "$2"' \
        bash "$JAQ_LIBRARY" "$local_bin" > "$case_dir/first.out"

    [ -x "$target" ] || fail "jaq target is not executable"
    assert_equals "$target" "$(cat "$case_dir/first.out")"
    assert_equals \
        "https://github.com/01mf02/jaq/releases/latest/download/jaq-x86_64-unknown-linux-gnu" \
        "$(cat "$case_dir/download.log")"
    assert_equals 2 "$(grep -cF 'downloaded --version' "$case_dir/jaq.log")"

    DOWNLOAD_LOG="$case_dir/download.log" JAQ_TEST_LOG="$case_dir/jaq.log" \
        PATH="$case_dir/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_jaq "$2"' \
        bash "$JAQ_LIBRARY" "$local_bin" > "$case_dir/second.out"
    assert_equals "$target" "$(cat "$case_dir/second.out")"
    assert_equals 1 "$(wc -l < "$case_dir/download.log")"
    assert_equals 3 "$(grep -cF 'downloaded --version' "$case_dir/jaq.log")"
}

test_jaq_reuses_proven_path_before_platform_detection() {
    local case_dir="$TMP_DIR/jaq-path-skip"
    local local_bin="$case_dir/home/.local/bin"
    mkdir -p "$case_dir/bin"
    write_executable "$case_dir/bin/jaq" \
        'printf "path %s\n" "$*" >> "$JAQ_TEST_LOG"' \
        'exit 0'
    write_executable "$case_dir/bin/uname" 'exit 95'
    write_executable "$case_dir/bin/curl" 'printf called > "$DOWNLOAD_LOG"; exit 96'

    DOWNLOAD_LOG="$case_dir/download.log" JAQ_TEST_LOG="$case_dir/jaq.log" \
        PATH="$case_dir/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_jaq "$2"' \
        bash "$JAQ_LIBRARY" "$local_bin" > "$case_dir/out"

    assert_equals "$case_dir/bin/jaq" "$(cat "$case_dir/out")"
    assert_contains "$case_dir/jaq.log" "path --version"
    [ ! -e "$local_bin/jaq" ] || fail "PATH skip installed a target"
    [ ! -e "$case_dir/download.log" ] || fail "PATH skip called downloader"
}

test_jaq_unsupported_platform_fails_before_download() {
    local case_dir="$TMP_DIR/jaq-unsupported"
    local local_bin="$case_dir/home/.local/bin"
    local status=0
    mkdir -p "$case_dir/bin"
    write_executable "$case_dir/bin/uname" \
        'case "$1" in -s) printf FreeBSD ;; -m) printf x86_64 ;; esac'
    write_executable "$case_dir/bin/curl" 'printf called > "$DOWNLOAD_LOG"; exit 96'

    DOWNLOAD_LOG="$case_dir/download.log" PATH="$case_dir/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_jaq "$2"' \
        bash "$JAQ_LIBRARY" "$local_bin" \
        > "$case_dir/output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "unsupported platform succeeded"
    assert_contains "$case_dir/output" "unsupported jaq platform: FreeBSD x86_64 none"
    [ ! -e "$case_dir/download.log" ] || fail "unsupported platform called downloader"
}

test_jaq_failed_stage_probe_preserves_target() {
    local case_dir="$TMP_DIR/jaq-stage-probe"
    local local_bin="$case_dir/home/.local/bin"
    local target="$local_bin/jaq"
    local status=0
    mkdir -p "$case_dir/bin" "$local_bin"
    printf old-target > "$target"
    cp "$target" "$case_dir/saved"
    make_linux_platform_fakes "$case_dir/bin" gnu
    make_download_fake "$case_dir/bin"

    DOWNLOAD_LOG="$case_dir/download.log" JAQ_TEST_LOG="$case_dir/jaq.log" \
        JAQ_TEST_DOWNLOADED_STATUS=12 PATH="$case_dir/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_jaq "$2"' \
        bash "$JAQ_LIBRARY" "$local_bin" \
        > "$case_dir/output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "failed staged version probe succeeded"
    assert_contains "$case_dir/jaq.log" "downloaded --version"
    cmp -s "$case_dir/saved" "$target" || fail "failed staged probe replaced target bytes"
    assert_equals 0 "$(find "$local_bin" -name '.jaq.*' | wc -l)"
}

test_jaq_move_failure_preserves_target() {
    local case_dir="$TMP_DIR/jaq-move"
    local local_bin="$case_dir/home/.local/bin"
    local target="$local_bin/jaq"
    local status=0
    mkdir -p "$case_dir/bin" "$local_bin"
    printf old-target > "$target"
    cp "$target" "$case_dir/saved"
    make_linux_platform_fakes "$case_dir/bin" gnu
    make_download_fake "$case_dir/bin"
    write_executable "$case_dir/bin/mv" 'exit 44'

    DOWNLOAD_LOG="$case_dir/download.log" JAQ_TEST_LOG="$case_dir/jaq.log" \
        PATH="$case_dir/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_jaq "$2"' \
        bash "$JAQ_LIBRARY" "$local_bin" \
        > "$case_dir/output" 2>&1 || status=$?

    assert_equals 1 "$status"
    cmp -s "$case_dir/saved" "$target" || fail "move failure replaced target bytes"
    assert_equals 0 "$(find "$local_bin" -name '.jaq.*' | wc -l)"
}

assert_invalid_target_unchanged() {
    local case_name=$1
    local content=$2
    local home="$TMP_DIR/$case_name/home"
    local saved="$TMP_DIR/$case_name/bashrc.saved"
    local output="$TMP_DIR/$case_name/deploy.out"

    mkdir -p "$home"
    printf '%s\n' "$content" > "$home/.bashrc"
    cp "$home/.bashrc" "$saved"

    if HOME="$home" XDG_CONFIG_HOME="$home/.config" ZDOTDIR="$home" \
        "$ROOT_DIR/core/deploy.sh" --dotfiles-setup-child > "$output" 2>&1; then
        fail "$case_name markers were accepted"
    fi

    cmp -s "$saved" "$home/.bashrc" || fail "$case_name target changed"
    assert_equals "0" "$(find "$home" -maxdepth 1 -name '.bashrc.bak.*' | wc -l)"
}

test_env_path_policy() {
    local home="$TMP_DIR/env/home"
    mkdir -p "$home"

    assert_equals "$home/.local/bin" "$(HOME="$home" PATH= bash -c '. "$1"; printf %s "$PATH"' bash "$ROOT_DIR/core/env.sh")"
    assert_equals "$home/.local/bin:/usr/bin:/bin" "$(HOME="$home" PATH="$home/.local/bin:/usr/bin:/bin" bash -c '. "$1"; printf %s "$PATH"' bash "$ROOT_DIR/core/env.sh")"
}

test_core_proves_tools_in_order_before_path_deployment() {
    local success_home="$TMP_DIR/tool-order/home"
    local failure_home="$TMP_DIR/tool-failure/home"
    local tool_bin="$TMP_DIR/tool-order/bin"
    local failure_bin="$TMP_DIR/tool-failure/bin"
    local failure_status=0

    mkdir -p "$success_home" "$tool_bin" "$failure_home" "$failure_bin"
    for tool in jaq uv pixi; do
        write_executable "$tool_bin/$tool" \
            'printf "%s %s\n" "$(basename "$0")" "$*" >> "$CORE_TOOL_LOG"' \
            'exit 0'
    done

    CORE_TOOL_LOG="$TMP_DIR/tool-order/tools.log" HOME="$success_home" \
        XDG_CONFIG_HOME="$success_home/.config" ZDOTDIR="$success_home" \
        PATH="$tool_bin:/usr/bin:/bin" \
        "$ROOT_DIR/core/deploy.sh" --dotfiles-setup-child

    assert_equals $'jaq --version\nuv --version\npixi --version' "$(cat "$TMP_DIR/tool-order/tools.log")"
    assert_file "$success_home/.config/dotfiles/core/env.sh"
    assert_file "$success_home/.bashrc"
    assert_file "$success_home/.zshenv"

    write_executable "$failure_bin/jaq" \
        'printf "jaq %s\n" "$*" >> "$CORE_TOOL_LOG"' \
        'exit 0'
    write_executable "$failure_bin/uv" \
        'printf "uv %s\n" "$*" >> "$CORE_TOOL_LOG"' \
        'exit 9'
    write_executable "$failure_bin/pixi" \
        'printf "pixi %s\n" "$*" >> "$CORE_TOOL_LOG"' \
        'exit 0'
    write_executable "$failure_bin/curl" 'exit 77'
    printf '# unchanged\n' > "$failure_home/.bashrc"
    cp "$failure_home/.bashrc" "$failure_home/.bashrc.saved"

    CORE_TOOL_LOG="$TMP_DIR/tool-failure/tools.log" HOME="$failure_home" \
        XDG_CONFIG_HOME="$failure_home/.config" ZDOTDIR="$failure_home" \
        PATH="$failure_bin:/usr/bin:/bin" \
        "$ROOT_DIR/core/deploy.sh" --dotfiles-setup-child \
        > "$TMP_DIR/tool-failure/deploy.out" 2>&1 || failure_status=$?

    [ "$failure_status" -ne 0 ] || fail "Core succeeded after uv failed"
    assert_equals $'jaq --version\nuv --version' "$(cat "$TMP_DIR/tool-failure/tools.log")"
    [ ! -e "$failure_home/.config/dotfiles/core/env.sh" ] || fail "Core deployed env.sh after uv failed"
    cmp -s "$failure_home/.bashrc.saved" "$failure_home/.bashrc" || fail "Core changed .bashrc after uv failed"
    [ ! -e "$failure_home/.zshenv" ] || fail "Core created .zshenv after uv failed"
}

test_deploy_is_atomic_and_idempotent() {
    local home="$TMP_DIR/deploy/home"
    local bashrc_after_first="$TMP_DIR/deploy/bashrc.after-first"
    local zshenv_after_first="$TMP_DIR/deploy/zshenv.after-first"

    mkdir -p "$home"
    printf '# existing bash content\n' > "$home/.bashrc"
    printf '# existing zsh content\n' > "$home/.zshenv"

    HOME="$home" XDG_CONFIG_HOME="$home/.config" ZDOTDIR="$home" \
        "$ROOT_DIR/core/deploy.sh" --dotfiles-setup-child

    assert_file "$home/.config/dotfiles/core/env.sh"
    assert_equals "1" "$(grep -cF '# >>> dotfiles core >>>' "$home/.bashrc")"
    assert_equals "1" "$(grep -cF '# >>> dotfiles core >>>' "$home/.zshenv")"
    assert_contains "$home/.bashrc" 'existing bash content'
    assert_contains "$home/.zshenv" 'existing zsh content'
    assert_equals "1" "$(find "$home" -maxdepth 1 -name '.bashrc.bak.*' | wc -l)"
    assert_equals "1" "$(find "$home" -maxdepth 1 -name '.zshenv.bak.*' | wc -l)"

    cp "$home/.bashrc" "$bashrc_after_first"
    cp "$home/.zshenv" "$zshenv_after_first"

    HOME="$home" XDG_CONFIG_HOME="$home/.config" ZDOTDIR="$home" \
        "$ROOT_DIR/core/deploy.sh" --dotfiles-setup-child

    cmp -s "$bashrc_after_first" "$home/.bashrc" || fail ".bashrc changed on second deploy"
    cmp -s "$zshenv_after_first" "$home/.zshenv" || fail ".zshenv changed on second deploy"
    assert_equals "1" "$(find "$home" -maxdepth 1 -name '.bashrc.bak.*' | wc -l)"
    assert_equals "1" "$(find "$home" -maxdepth 1 -name '.zshenv.bak.*' | wc -l)"
}

test_redeploy_preserves_unterminated_rc_files() {
    local home="$TMP_DIR/unterminated/home"
    local bashrc_after_first="$TMP_DIR/unterminated/bashrc.after-first"
    local zshenv_after_first="$TMP_DIR/unterminated/zshenv.after-first"
    local changed=

    mkdir -p "$home"
    printf '%s' '# unterminated bash content' > "$home/.bashrc"
    printf '%s' '# unterminated zsh content' > "$home/.zshenv"

    HOME="$home" XDG_CONFIG_HOME="$home/.config" ZDOTDIR="$home" \
        "$ROOT_DIR/core/deploy.sh" --dotfiles-setup-child
    cp "$home/.bashrc" "$bashrc_after_first"
    cp "$home/.zshenv" "$zshenv_after_first"

    HOME="$home" XDG_CONFIG_HOME="$home/.config" ZDOTDIR="$home" \
        "$ROOT_DIR/core/deploy.sh" --dotfiles-setup-child

    if ! cmp -s "$bashrc_after_first" "$home/.bashrc"; then
        changed=.bashrc
    fi
    if ! cmp -s "$zshenv_after_first" "$home/.zshenv"; then
        changed="${changed:+$changed, }.zshenv"
    fi
    [ -z "$changed" ] || fail "unterminated $changed changed on second deploy"
}

test_deploy_quotes_target_env_for_posix_shell() {
    local home="$TMP_DIR/quoted-target/home"
    local config_home="$home/"$'config $literal "quoted" `:` \\slash and \'quote\''
    local path

    mkdir -p "$home"
    HOME="$home" XDG_CONFIG_HOME="$config_home" ZDOTDIR="$home" \
        "$ROOT_DIR/core/deploy.sh" --dotfiles-setup-child

    sh -n "$home/.bashrc"
    path=$(HOME="$home" PATH=/usr/bin:/bin /bin/sh -c '. "$1"; printf %s "$PATH"' sh "$home/.bashrc")
    assert_equals "$home/.local/bin:/usr/bin:/bin" "$path"
}

test_invalid_markers_are_rejected_without_changes() {
    assert_invalid_target_unchanged malformed $'# existing content\n# >>> dotfiles core >>>\n# missing end marker'
    assert_invalid_target_unchanged duplicate $'# >>> dotfiles core >>>\n# <<< dotfiles core <<<\n# >>> dotfiles core >>>\n# <<< dotfiles core <<<'
    assert_invalid_target_unchanged reversed $'# <<< dotfiles core <<<\n# existing content\n# >>> dotfiles core >>>'
}

test_jaq_asset_matrix
test_jaq_resolver_detects_musl
test_jaq_installs_latest_and_reuses_proven_local_target
test_jaq_reuses_proven_path_before_platform_detection
test_jaq_unsupported_platform_fails_before_download
test_jaq_failed_stage_probe_preserves_target
test_jaq_move_failure_preserves_target
test_env_path_policy
test_core_proves_tools_in_order_before_path_deployment
test_deploy_is_atomic_and_idempotent
test_redeploy_preserves_unterminated_rc_files
test_deploy_quotes_target_env_for_posix_shell
test_invalid_markers_are_rejected_without_changes

printf 'core deploy tests passed\n'
