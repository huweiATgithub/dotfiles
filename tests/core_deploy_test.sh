#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TMP_DIR=$(mktemp -d)
BASH_BIN=$(command -v bash)
trap 'rm -rf "$TMP_DIR"' EXIT
JAQ_LIBRARY="$ROOT_DIR/core/jaq.sh"
JAQ_MANIFEST="$ROOT_DIR/core/jaq-v3.1.0.sha256"

JAQ_STUB_DIR="$TMP_DIR/existing-jaq/bin"
mkdir -p "$JAQ_STUB_DIR"
printf '%s\n' '#!/usr/bin/env bash' 'exit 0' > "$JAQ_STUB_DIR/jaq"
chmod +x "$JAQ_STUB_DIR/jaq"
export PATH="$JAQ_STUB_DIR:$PATH"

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
        'printf fixture-binary > "$output"' \
        'printf "%s\n" "$url" >> "$DOWNLOAD_LOG"'
}

make_hash_fake() {
    local bin_dir=$1
    local digest=$2

    write_executable "$bin_dir/sha256sum" \
        "printf '%s  %s\\n' '$digest' \"\$1\""
}

test_jaq_asset_matrix_and_manifest() {
    local os arch libc expected digest
    # shellcheck source=core/jaq.sh
    . "$JAQ_LIBRARY"

    while IFS='|' read -r os arch libc expected digest; do
        assert_equals "$expected" "$(jaq_asset_name "$os" "$arch" "$libc")"
        assert_equals "$digest" "$(jaq_manifest_digest "$JAQ_MANIFEST" "$expected")"
    done <<'EOF'
Linux|x86_64|gnu|jaq-x86_64-unknown-linux-gnu|093d741fdd262467f33a4c326acf989e05b03e36677ba190220ca6798326be86
Linux|x86_64|musl|jaq-x86_64-unknown-linux-musl|e860b9d74cdc5a55327415ba7b7897843dbfb74aa2d1ebfe15f27102848104ea
Linux|aarch64|gnu|jaq-aarch64-unknown-linux-gnu|80fbbb82008d5f4dd3bb378740faf784445184429f2ba082e6b1fbf76360c251
Darwin|x86_64|none|jaq-x86_64-apple-darwin|7ef31a6f506e23be8ffee1116a4764b8761628432928aea4db2e9b8a22c28999
Darwin|arm64|none|jaq-aarch64-apple-darwin|56dd7006a4d8d9d5a0b599fba844e94fc9c4013551a0c997cf93e0950dd3736d
Windows|x86_64|none|jaq-x86_64-pc-windows-msvc.exe|8f4acdbd567f5f4615d95c64b0409f6d73d1597a8b1d847efae50aeacde5a43a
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

test_jaq_installs_and_skips_existing_target() {
    local case_dir="$TMP_DIR/jaq-install"
    local local_bin="$case_dir/home/.local/bin"
    local target="$local_bin/jaq"
    local digest=093d741fdd262467f33a4c326acf989e05b03e36677ba190220ca6798326be86
    mkdir -p "$case_dir/bin"
    make_linux_platform_fakes "$case_dir/bin" gnu
    make_download_fake "$case_dir/bin"
    make_hash_fake "$case_dir/bin" "$digest"

    DOWNLOAD_LOG="$case_dir/download.log" PATH="$case_dir/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_jaq "$2" "$3"' \
        bash "$JAQ_LIBRARY" "$local_bin" "$JAQ_MANIFEST"

    [ -x "$target" ] || fail "jaq target is not executable"
    assert_equals fixture-binary "$(cat "$target")"
    assert_equals \
        "https://github.com/01mf02/jaq/releases/download/v3.1.0/jaq-x86_64-unknown-linux-gnu" \
        "$(cat "$case_dir/download.log")"

    DOWNLOAD_LOG="$case_dir/download.log" PATH="$case_dir/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_jaq "$2" "$3"' \
        bash "$JAQ_LIBRARY" "$local_bin" "$JAQ_MANIFEST" >/dev/null
    assert_equals 1 "$(wc -l < "$case_dir/download.log")"
}

test_jaq_skips_path_executable_before_platform_detection() {
    local case_dir="$TMP_DIR/jaq-path-skip"
    local local_bin="$case_dir/home/.local/bin"
    mkdir -p "$case_dir/bin"
    write_executable "$case_dir/bin/jaq" 'exit 0'
    write_executable "$case_dir/bin/uname" 'exit 95'
    write_executable "$case_dir/bin/curl" 'printf called > "$DOWNLOAD_LOG"; exit 96'

    DOWNLOAD_LOG="$case_dir/download.log" PATH="$case_dir/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_jaq "$2" "$3"' \
        bash "$JAQ_LIBRARY" "$local_bin" "$JAQ_MANIFEST" >/dev/null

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
        bash -c '. "$1"; install_dotfiles_jaq "$2" "$3"' \
        bash "$JAQ_LIBRARY" "$local_bin" "$JAQ_MANIFEST" \
        > "$case_dir/output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "unsupported platform succeeded"
    assert_contains "$case_dir/output" "unsupported jaq platform: FreeBSD x86_64 none"
    [ ! -e "$case_dir/download.log" ] || fail "unsupported platform called downloader"
}

test_jaq_checksum_failure_preserves_target() {
    local case_dir="$TMP_DIR/jaq-checksum"
    local local_bin="$case_dir/home/.local/bin"
    local target="$local_bin/jaq"
    local status=0
    mkdir -p "$case_dir/bin" "$local_bin"
    printf old-target > "$target"
    cp "$target" "$case_dir/saved"
    make_linux_platform_fakes "$case_dir/bin" gnu
    make_download_fake "$case_dir/bin"
    make_hash_fake "$case_dir/bin" 0000000000000000000000000000000000000000000000000000000000000000

    DOWNLOAD_LOG="$case_dir/download.log" PATH="$case_dir/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_jaq "$2" "$3"' \
        bash "$JAQ_LIBRARY" "$local_bin" "$JAQ_MANIFEST" \
        > "$case_dir/output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "checksum mismatch succeeded"
    cmp -s "$case_dir/saved" "$target" || fail "checksum mismatch replaced target bytes"
    assert_equals 0 "$(find "$local_bin" -name '.jaq.*' | wc -l)"
}

test_jaq_move_failure_preserves_target() {
    local case_dir="$TMP_DIR/jaq-move"
    local local_bin="$case_dir/home/.local/bin"
    local target="$local_bin/jaq"
    local digest=093d741fdd262467f33a4c326acf989e05b03e36677ba190220ca6798326be86
    local status=0
    mkdir -p "$case_dir/bin" "$local_bin"
    printf old-target > "$target"
    cp "$target" "$case_dir/saved"
    make_linux_platform_fakes "$case_dir/bin" gnu
    make_download_fake "$case_dir/bin"
    make_hash_fake "$case_dir/bin" "$digest"
    write_executable "$case_dir/bin/mv" 'exit 44'

    DOWNLOAD_LOG="$case_dir/download.log" PATH="$case_dir/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_jaq "$2" "$3"' \
        bash "$JAQ_LIBRARY" "$local_bin" "$JAQ_MANIFEST" \
        > "$case_dir/output" 2>&1 || status=$?

    assert_equals 1 "$status"
    cmp -s "$case_dir/saved" "$target" || fail "move failure replaced target bytes"
    assert_equals 0 "$(find "$local_bin" -name '.jaq.*' | wc -l)"
}

test_jaq_duplicate_manifest_fails_before_download() {
    local case_dir="$TMP_DIR/jaq-manifest"
    local local_bin="$case_dir/home/.local/bin"
    local manifest="$case_dir/duplicate.sha256"
    local digest=093d741fdd262467f33a4c326acf989e05b03e36677ba190220ca6798326be86
    local status=0
    mkdir -p "$case_dir/bin"
    printf '%s  %s\n%s  %s\n' \
        "$digest" jaq-x86_64-unknown-linux-gnu \
        "$digest" jaq-x86_64-unknown-linux-gnu > "$manifest"
    make_linux_platform_fakes "$case_dir/bin" gnu
    write_executable "$case_dir/bin/curl" 'printf called > "$DOWNLOAD_LOG"; exit 96'

    DOWNLOAD_LOG="$case_dir/download.log" PATH="$case_dir/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_jaq "$2" "$3"' \
        bash "$JAQ_LIBRARY" "$local_bin" "$manifest" \
        > "$case_dir/output" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "duplicate manifest succeeded"
    [ ! -e "$case_dir/download.log" ] || fail "duplicate manifest called downloader"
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

test_jaq_asset_matrix_and_manifest
test_jaq_resolver_detects_musl
test_jaq_installs_and_skips_existing_target
test_jaq_skips_path_executable_before_platform_detection
test_jaq_unsupported_platform_fails_before_download
test_jaq_checksum_failure_preserves_target
test_jaq_move_failure_preserves_target
test_jaq_duplicate_manifest_fails_before_download
test_env_path_policy
test_deploy_is_atomic_and_idempotent
test_redeploy_preserves_unterminated_rc_files
test_deploy_quotes_target_env_for_posix_shell
test_invalid_markers_are_rejected_without_changes

printf 'core deploy tests passed\n'
