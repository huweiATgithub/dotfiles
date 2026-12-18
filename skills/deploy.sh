#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    printf 'Error: direct invocation of skills/deploy.sh is unsupported. Run: %s/setup.sh skills\n' "$REPO_ROOT" >&2
    exit 2
fi

skills add "$SCRIPT_DIR" --skill '*' --agent codex --global --yes --copy
