# Installation of Plugin Manager
Write-Host "    Installing Plugin Manager"
Invoke-WebRequest -useb https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim |`
    New-Item $HOME/.vim/autoload/plug.vim -Force
# Installation of plugins
nvim --headless +PlugInstall +qall

Write-Host "    Copying Usnippets files"
& .\vim\deploy_plugin_confs.bat
