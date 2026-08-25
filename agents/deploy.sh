#!/bin/bash
set -e
SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    printf 'Error: direct invocation of agents/deploy.sh is unsupported. Run: %s/setup.sh agents\n' "$REPO_ROOT" >&2
    exit 2
fi
shift
SOURCE="$SCRIPT_DIR/AGENTS.md"
CODEX_GH_RULE_SOURCE="$SCRIPT_DIR/codex/rules/gh-cli.rules"

# Returns 0 if $1's git blob hash exists as an object in the dotfiles repo,
# i.e. its content matches some version we have committed at any point.
is_historical_blob() {
    local file="$1"
    local blob
    blob=$(git hash-object "$file" 2>/dev/null) || return 1
    git -C "$SCRIPT_DIR" cat-file -e "$blob" 2>/dev/null
}

deploy_file() {
    # Usage: deploy_file <source> <target>
    local source="$1"
    local target="$2"

    mkdir -p "$(dirname "$target")"

    if [ -f "$target" ]; then
        if cmp -s "$source" "$target"; then
            echo "$target already up to date"
            return
        fi
        if is_historical_blob "$target"; then
            echo "Overwriting $target (matches an older committed version)"
        else
            cp "$target" "$target.bak"
            echo "Backed up unknown content at $target to $target.bak"
        fi
    fi
    cp "$source" "$target"
    echo "Deployed to $target"
}

# Codex reads its global guidelines from ~/.codex/AGENTS.md.
deploy_file "$SOURCE" "$HOME/.codex/AGENTS.md"

# Codex loads user command rules from ~/.codex/rules/ at startup.
deploy_file "$CODEX_GH_RULE_SOURCE" "$HOME/.codex/rules/gh-cli.rules"

# Claude Code reads ~/.claude/CLAUDE.md and supports @path imports,
# so point it at the canonical AGENTS.md instead of duplicating content.
CLAUDE_STUB=$(mktemp)
trap 'rm -f "$CLAUDE_STUB"' EXIT
printf '@~/.codex/AGENTS.md\n' > "$CLAUDE_STUB"
deploy_file "$CLAUDE_STUB" "$HOME/.claude/CLAUDE.md"
