#!/bin/bash
# Install tmux
if ! [ -x "$(command -v tmux)" ];then
    sudo apt update && sudo apt install -y tmux
fi
SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )
# Copy tmux config to user home
cp "$SCRIPT_DIR/.tmux.conf" "$HOME/"
