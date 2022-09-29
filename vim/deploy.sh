#!/bin/bash
# Install Vim
if ! [ -x "$(command -v vim)" ];then
    sudo apt update && sudo apt install -y vim
fi
# Install Neovim
if ! [ -x "$(command -v nvim)" ];then
    sudo add-apt-repository -y ppa:neovim-ppa/stable
    sudo apt-get update && sudo apt-get install -y neovim && python -m pip install neovim
fi
SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )
# Copy to user folder <= files: .vimrc, .ideavimrc, folder: .vim
cp -r "$SCRIPT_DIR/.vimrc" "$SCRIPT_DIR/.ideavimrc" "$SCRIPT_DIR/.vim" "$HOME/"
# Deploy neovim configs
mkdir -p "$HOME/.config/nvim"
cp "$SCRIPT_DIR/init.vim" "$HOME/.config/nvim/"

# Install Plugin Manager
curl -fLo "$HOME/.vim/autoload/plug.vim" --create-dirs \
    https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim

# Install Plugins (see https://github.com/junegunn/vim-plug/issues/225)
nvim --headless +PlugInstall +qall
