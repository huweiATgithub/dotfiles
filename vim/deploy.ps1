# Installation of Plugin Manager
Write-Host "    Installing Plugin Manager"
Invoke-WebRequest -useb https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim |`
    New-Item $HOME/.vim/autoload/plug.vim -Force

# Copying configurations
Write-Host "    Copying Configurations"
Copy-Item -PassThru -Path "$PSScriptRoot\.ideavimrc"  -Destination $HOME 
Copy-Item -PassThru -Path "$PSScriptRoot\.vimrc"  -Destination "$HOME/_vimrc"
Copy-Item -PassThru -Path "$PSScriptRoot\init.vim"  -Destination "$env:LOCALAPPDATA/nvim"

# Installation of plugins
nvim --headless +PlugInstall +qall


Write-Host "    Copying Usnippets files"
& .\vim\deploy_plugin_confs.bat
