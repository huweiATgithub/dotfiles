#!/bin/bash
set -e
SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )
TARGET_DIR="$HOME/.codex"
TARGET="$TARGET_DIR/AGENTS.md"
SOURCE="$SCRIPT_DIR/AGENTS.md"

mkdir -p "$TARGET_DIR"

if [ -f "$TARGET" ]; then
    if cmp -s "$SOURCE" "$TARGET"; then
        echo "AGENTS.md already up to date at $TARGET"
    else
        echo "Warning: $TARGET differs from $SOURCE. Skipping to preserve local changes."
        echo "Run 'diff \"$SOURCE\" \"$TARGET\"' to inspect, or remove $TARGET to redeploy."
    fi
else
    cp "$SOURCE" "$TARGET"
    echo "Deployed AGENTS.md to $TARGET"
fi
