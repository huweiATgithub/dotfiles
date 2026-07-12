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
    local expected_stderr="$case_dir/expected-stderr"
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
    printf 'Error: direct invocation of %s/deploy.sh is unsupported. Run: %s/setup.sh %s\n' \
        "$component" "$ROOT_DIR" "$component" > "$expected_stderr"
    cmp -s "$expected_stderr" "$stderr" ||
        fail "$component $case_name did not write exactly one expected stderr line"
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
