#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
PIXI_LIBRARY="$ROOT_DIR/core/pixi.sh"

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

assert_contains() {
    local file=$1
    local pattern=$2
    grep -Fq -- "$pattern" "$file" || fail "expected '$pattern' in $file"
}

write_pixi() {
    local target=$1
    local label=$2
    local status=${3:-0}
    cat > "$target" <<EOF
#!/usr/bin/env bash
printf '%s %s\n' '$label' "\$*" >> "\$PIXI_TEST_LOG"
exit $status
EOF
    chmod +x "$target"
}

write_installer_downloader() {
    local target=$1
    local installed_status=${2:-0}
    cat > "$target" <<EOF
#!/usr/bin/env bash
out=
url=
while [ "\$#" -gt 0 ]; do
    case "\$1" in
        -o) shift; out=\$1 ;;
        https://*) url=\$1 ;;
    esac
    shift
done
printf 'download %s\n' "\$url" >> "\$PIXI_TEST_LOG"
cat > "\$out" <<'INSTALL'
#!/usr/bin/env sh
mkdir -p "\$PIXI_BIN_DIR"
cat > "\$PIXI_BIN_DIR/pixi" <<'PIXI'
#!/usr/bin/env sh
printf 'installed %s\n' "\$*" >> "\$PIXI_TEST_LOG"
exit INSTALLED_STATUS
PIXI
sed -i 's/INSTALLED_STATUS/REPLACE_STATUS/' "\$PIXI_BIN_DIR/pixi"
chmod +x "\$PIXI_BIN_DIR/pixi"
printf 'PIXI_BIN_DIR=%s\n' "\$PIXI_BIN_DIR" >> "\$PIXI_TEST_LOG"
printf 'PIXI_NO_PATH_UPDATE=%s\n' "\$PIXI_NO_PATH_UPDATE" >> "\$PIXI_TEST_LOG"
printf 'PIXI_HOME=%s\n' "\${PIXI_HOME-unset}" >> "\$PIXI_TEST_LOG"
INSTALL
sed -i 's/REPLACE_STATUS/$installed_status/' "\$out"
EOF
    chmod +x "$target"
}

test_pixi_reuses_valid_path_without_download() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    mkdir -p "$tmp/bin" "$tmp/home"
    write_pixi "$tmp/bin/pixi" path-valid
    cat > "$tmp/bin/curl" <<'EOF'
#!/usr/bin/env sh
printf 'curl should not run\n' >&2
exit 98
EOF
    chmod +x "$tmp/bin/curl"

    PIXI_TEST_LOG="$tmp/pixi.log" HOME="$tmp/home" PATH="$tmp/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_pixi "$2"' \
        bash "$PIXI_LIBRARY" "$tmp/home/.local/bin" > "$tmp/out"

    assert_equals "$tmp/bin/pixi" "$(cat "$tmp/out")"
    assert_contains "$tmp/pixi.log" "path-valid --version"
}

test_pixi_installs_in_core_bin_without_changing_pixi_home() {
    local tmp pixi_home
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    pixi_home="$tmp/pixi-home"
    mkdir -p "$tmp/bin" "$tmp/home"
    write_installer_downloader "$tmp/bin/curl"

    PIXI_TEST_LOG="$tmp/pixi.log" PIXI_HOME="$pixi_home" HOME="$tmp/home" \
        PATH="$tmp/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_pixi "$2"' \
        bash "$PIXI_LIBRARY" "$tmp/home/.local/bin" > "$tmp/out"

    assert_equals "$tmp/home/.local/bin/pixi" "$(cat "$tmp/out")"
    assert_contains "$tmp/pixi.log" "download https://pixi.sh/install.sh"
    assert_contains "$tmp/pixi.log" "PIXI_BIN_DIR=$tmp/home/.local/bin"
    assert_contains "$tmp/pixi.log" "PIXI_NO_PATH_UPDATE=1"
    assert_contains "$tmp/pixi.log" "PIXI_HOME=$pixi_home"
    assert_contains "$tmp/pixi.log" "installed --version"
}

test_pixi_falls_back_from_broken_path_to_valid_local() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    mkdir -p "$tmp/bin" "$tmp/home/.local/bin"
    write_pixi "$tmp/bin/pixi" path-broken 9
    write_pixi "$tmp/home/.local/bin/pixi" local-valid
    cat > "$tmp/bin/curl" <<'EOF'
#!/usr/bin/env sh
exit 98
EOF
    chmod +x "$tmp/bin/curl"

    PIXI_TEST_LOG="$tmp/pixi.log" HOME="$tmp/home" PATH="$tmp/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_pixi "$2"' \
        bash "$PIXI_LIBRARY" "$tmp/home/.local/bin" > "$tmp/out"

    assert_equals "$tmp/home/.local/bin/pixi" "$(cat "$tmp/out")"
    assert_contains "$tmp/pixi.log" "path-broken --version"
    assert_contains "$tmp/pixi.log" "local-valid --version"
}

test_pixi_rejects_installed_binary_that_fails_probe() {
    local tmp status=0
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    mkdir -p "$tmp/bin" "$tmp/home"
    write_installer_downloader "$tmp/bin/curl" 12

    PIXI_TEST_LOG="$tmp/pixi.log" HOME="$tmp/home" PATH="$tmp/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_pixi "$2"' \
        bash "$PIXI_LIBRARY" "$tmp/home/.local/bin" > "$tmp/out" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "Pixi install succeeded despite a failed final version probe"
    assert_contains "$tmp/pixi.log" "installed --version"
}

test_pixi_reuses_valid_path_without_download
test_pixi_installs_in_core_bin_without_changing_pixi_home
test_pixi_falls_back_from_broken_path_to_valid_local
test_pixi_rejects_installed_binary_that_fails_probe

printf 'Core Pixi tests passed\n'
