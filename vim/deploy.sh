#!/bin/bash
SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )
cp -r "$SCRIPT_DIR/.vimrc" "$SCRIPT_DIR/.ideavimrc" "$SCRIPT_DIR/.vim" "$HOME/"
mkdir -p "$HOME/.config/nvim"
cp "$SCRIPT_DIR/init.vim" "$HOME/.config/nvim/"

# Install Plugin Manager
curl -fLo "$HOME/.vim/autoload/plug.vim" --create-dirs \
    https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim

# Install Plugins (see https://github.com/junegunn/vim-plug/issues/225)
nvim --headless +PlugInstall +qall
