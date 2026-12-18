#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/test editor" <<'EDITOR'
#!/bin/sh
set -eu
printf '%s\n' "$@" > "$HOME/editor.args"
if [ "$1" = "--save" ]; then
    [ ! -e "$2" ]
    printf 'test-key\n' > "$2"
fi
EDITOR
chmod +x "$tmp/test editor"

env -i HOME="$tmp" PATH=/usr/bin:/bin zsh -f -s -- "$ROOT_DIR/zsh/dotfiles.zsh" <<'ZSH'
source "$1"
set -eu
umask 022
prefix="$HOME/.codex/auth.openai.key"
link="$HOME/.codex/auth.openai.current"
export EDITOR="$HOME/test editor"

listing=$(codex-key list)
[[ -z "$listing" && ! -e "$HOME/.codex" ]]
help_text=$(codex-key -h)
[[ "$help_text" == *"codex-key list"* && "$help_text" == "$(codex-key --help)" ]]
[[ "$help_text" == *"codex-key use <name>"* ]]
if codex-key use missing 2>/dev/null; then exit 1; fi
[[ ! -L "$link" && ! -e "$prefix.missing" ]]
if codex-key edit 2>/dev/null; then exit 1; fi
if codex-key edit ../bad 2>/dev/null; then exit 1; fi
[[ ! -e "$HOME/editor.args" ]]

codex-key edit work
[[ "$(<"$HOME/editor.args")" == "$prefix.work" && ! -e "$prefix.work" ]]
EDITOR="\"$EDITOR\" --save" codex-key edit work
[[ "$(stat -c %a "$prefix.work")" == 600 && "$(umask)" == 022 ]]
[[ ! -L "$link" && "$(codex-key l)" == "  work" ]]
[[ "$(codex-key use work)" == work ]]
[[ "$(readlink "$link")" == "$prefix.work" ]]
codex-key edit
[[ "$(<"$HOME/editor.args")" == "$prefix.work" ]]

EDITOR="\"$EDITOR\" --save" codex-key edit other
[[ -s "$prefix.other" && "$(codex-key)" == work ]]
[[ "$link" -ef "$prefix.work" ]]
if EDITOR=false codex-key edit work; then exit 1; fi
codex-key e
[[ "$(<"$HOME/editor.args")" == "$prefix.work" ]]
codex-key e other
[[ "$(<"$HOME/editor.args")" == "$prefix.other" ]]

: > "$prefix.empty"
mkdir "$prefix.directory"
[[ "$(codex-key list)" == $'  other\n* work' ]]
[[ "$(codex-key l)" == "$(codex-key list)" ]]

assert_switch_rejected() {
    if codex-key "$@" >"$HOME/out" 2>"$HOME/err"; then
        print -ru2 -- "Expected codex-key $* to fail"
        exit 1
    fi
    [[ ! -s "$HOME/out" && -s "$HOME/err" ]]
    [[ "$(readlink "$link")" == "$prefix.work" && "$(codex-key)" == work ]]
}

assert_switch_rejected l other
assert_switch_rejected use wrok
assert_switch_rejected u wrok
[[ ! -e "$prefix.wrok" ]]
assert_switch_rejected use empty
assert_switch_rejected use directory
assert_switch_rejected use
assert_switch_rejected u work other
assert_switch_rejected other
[[ "$(<"$HOME/err")" == *"codex-key use <name>"* ]]
assert_switch_rejected -- other
[[ "$(<"$HOME/err")" == *"codex-key use <name>"* ]]

cat > "$HOME/.codex/config.toml" <<EOF
[model_providers.example]
name = "Example"
auth = { command = "/bin/cat", args = ["$link"] }
EOF
[[ "$(codex-key -p)" == 'example (name = "Example")' ]]
[[ "$(codex-key --providers)" == "$(codex-key -p)" ]]

ln -s "$prefix.work" "$prefix.e"
[[ "$(codex-key u e)" == e ]]
[[ "$(codex-key)" == e && "$(codex-key l)" == $'* e\n  other\n  work' ]]
ZSH

printf 'codex-key tests passed\n'
