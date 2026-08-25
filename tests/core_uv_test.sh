#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
UV_LIBRARY="$ROOT_DIR/core/uv.sh"

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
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

assert_equals() {
    local expected=$1
    local actual=$2
    if [ "$expected" != "$actual" ]; then
        printf 'Expected:\n%s\nActual:\n%s\n' "$expected" "$actual" >&2
        fail "values differ"
    fi
}

test_uv_deploy_exits_fast_when_uv_is_already_available() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    mkdir -p "$tmp/bin" "$tmp/home"
    cat > "$tmp/bin/uv" <<'EOF'
#!/usr/bin/env bash
printf 'path-uv %s\n' "$*" >> "$UV_DEPLOY_TEST_LOG"
printf 'uv 0.9.0\n'
EOF
    chmod +x "$tmp/bin/uv"
    cat > "$tmp/bin/curl" <<'EOF'
#!/usr/bin/env bash
printf 'curl should not run\n' >&2
exit 1
EOF
    chmod +x "$tmp/bin/curl"
    : > "$tmp/uv.log"

    UV_DEPLOY_TEST_LOG="$tmp/uv.log" HOME="$tmp/home" PATH="$tmp/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_uv "$2"' bash "$UV_LIBRARY" "$tmp/home/.local/bin" > "$tmp/out"

    assert_equals "$tmp/bin/uv" "$(cat "$tmp/out")"
    assert_contains "$tmp/uv.log" "path-uv --version"
}

test_uv_deploy_installs_to_local_bin_without_profile_edits() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    mkdir -p "$tmp/bin" "$tmp/home"
    cat > "$tmp/bin/curl" <<'EOF'
#!/usr/bin/env bash
args="$*"
out=
while [ "$#" -gt 0 ]; do
    case "$1" in
        -o)
            shift
            out=$1
            ;;
    esac
    shift || true
done
printf 'curl %s\n' "$args" >> "$UV_DEPLOY_TEST_LOG"
cat > "$out" <<'INSTALL'
#!/usr/bin/env sh
mkdir -p "$UV_INSTALL_DIR"
cat > "$UV_INSTALL_DIR/uv" <<'UV'
#!/usr/bin/env sh
printf 'installed-uv %s\n' "$*" >> "$UV_DEPLOY_TEST_LOG"
printf 'uv installed\n'
UV
chmod +x "$UV_INSTALL_DIR/uv"
printf 'UV_INSTALL_DIR=%s\n' "$UV_INSTALL_DIR" >> "$UV_DEPLOY_TEST_LOG"
printf 'UV_NO_MODIFY_PATH=%s\n' "$UV_NO_MODIFY_PATH" >> "$UV_DEPLOY_TEST_LOG"
INSTALL
EOF
    chmod +x "$tmp/bin/curl"

    UV_DEPLOY_TEST_LOG="$tmp/install.log" HOME="$tmp/home" PATH="$tmp/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_uv "$2"' bash "$UV_LIBRARY" "$tmp/home/.local/bin" > "$tmp/out"

    [ -x "$tmp/home/.local/bin/uv" ] || fail "uv was not installed to local bin"
    assert_equals "$tmp/home/.local/bin/uv" "$(cat "$tmp/out")"
    assert_contains "$tmp/install.log" "curl -LsSf -o"
    assert_contains "$tmp/install.log" "UV_INSTALL_DIR=$tmp/home/.local/bin"
    assert_contains "$tmp/install.log" "UV_NO_MODIFY_PATH=1"
    assert_contains "$tmp/install.log" "installed-uv --version"
}

test_uv_deploy_rejects_broken_path_uv_and_installs_valid_local_uv() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    mkdir -p "$tmp/bin" "$tmp/home"
    cat > "$tmp/bin/uv" <<'EOF'
#!/usr/bin/env bash
printf 'broken-path-uv %s\n' "$*" >> "$UV_DEPLOY_TEST_LOG"
exit 9
EOF
    chmod +x "$tmp/bin/uv"
    cat > "$tmp/bin/curl" <<'EOF'
#!/usr/bin/env bash
out=
while [ "$#" -gt 0 ]; do
    if [ "$1" = "-o" ]; then
        shift
        out=$1
    fi
    shift || true
done
cat > "$out" <<'INSTALL'
#!/usr/bin/env sh
mkdir -p "$UV_INSTALL_DIR"
cat > "$UV_INSTALL_DIR/uv" <<'UV'
#!/usr/bin/env sh
printf 'installed-uv %s\n' "$*" >> "$UV_DEPLOY_TEST_LOG"
printf 'uv repaired\n'
UV
chmod +x "$UV_INSTALL_DIR/uv"
INSTALL
EOF
    chmod +x "$tmp/bin/curl"

    UV_DEPLOY_TEST_LOG="$tmp/deploy.log" HOME="$tmp/home" PATH="$tmp/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_uv "$2"' bash "$UV_LIBRARY" "$tmp/home/.local/bin" > "$tmp/out"

    assert_equals "$tmp/home/.local/bin/uv" "$(cat "$tmp/out")"
    assert_contains "$tmp/deploy.log" "broken-path-uv --version"
    assert_contains "$tmp/deploy.log" "installed-uv --version"
    [ -x "$tmp/home/.local/bin/uv" ] || fail "valid local uv was not installed"
}

test_uv_deploy_fails_when_installed_uv_fails_version_probe() {
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN

    mkdir -p "$tmp/bin" "$tmp/home"
    cat > "$tmp/bin/curl" <<'EOF'
#!/usr/bin/env bash
out=
while [ "$#" -gt 0 ]; do
    if [ "$1" = "-o" ]; then
        shift
        out=$1
    fi
    shift || true
done
cat > "$out" <<'INSTALL'
#!/usr/bin/env sh
mkdir -p "$UV_INSTALL_DIR"
cat > "$UV_INSTALL_DIR/uv" <<'UV'
#!/usr/bin/env sh
printf 'broken-installed-uv %s\n' "$*" >> "$UV_DEPLOY_TEST_LOG"
exit 12
UV
chmod +x "$UV_INSTALL_DIR/uv"
INSTALL
EOF
    chmod +x "$tmp/bin/curl"

    local status=0
    UV_DEPLOY_TEST_LOG="$tmp/deploy.log" HOME="$tmp/home" PATH="$tmp/bin:/usr/bin:/bin" \
        bash -c '. "$1"; install_dotfiles_uv "$2"' bash "$UV_LIBRARY" "$tmp/home/.local/bin" \
        > "$tmp/out" 2>&1 || status=$?

    [ "$status" -ne 0 ] || fail "deploy succeeded with an installed uv that fails --version"
    assert_contains "$tmp/deploy.log" "broken-installed-uv --version"
}

test_uv_deploy_exits_fast_when_uv_is_already_available
test_uv_deploy_installs_to_local_bin_without_profile_edits
test_uv_deploy_rejects_broken_path_uv_and_installs_valid_local_uv
test_uv_deploy_fails_when_installed_uv_fails_version_probe

printf 'Core uv tests passed\n'
