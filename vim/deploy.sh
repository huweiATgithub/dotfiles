cp -r ".vimrc" ".ideavimrc" ".vim" "$HOME/"
mkdir -p "$HOME/.config/nvim"
cp init.vim "$HOME/.config/nvim/"

# Plug
curl -fLo ~/.vim/autoload/plug.vim --create-dirs \
    https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim
