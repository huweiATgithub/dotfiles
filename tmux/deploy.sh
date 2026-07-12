#!/bin/bash
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &> /dev/null && pwd -P)
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    printf 'Error: direct invocation of tmux/deploy.sh is unsupported. Run: %s/setup.sh tmux\n' "$REPO_ROOT" >&2
    exit 2
fi
shift

# Install tmux
if ! [ -x "$(command -v tmux)" ];then
    sudo apt update && sudo apt install -y tmux
fi
# Copy tmux config to user home
cp "$SCRIPT_DIR/.tmux.conf" "$HOME/"
