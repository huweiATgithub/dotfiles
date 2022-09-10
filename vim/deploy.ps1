# Installation of Plugin Manager
Write-Host "    Installing Plugin Manager"
Invoke-WebRequest -useb https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim |`
    New-Item $HOME/.vim/autoload/plug.vim -Force

# Copying configurations
Write-Host "    Copying Configurations"
Copy-Item -PassThru -Path "$PSScriptRoot\.ideavimrc"  -Destination "$HOME"
Copy-Item -PassThru -Path "$PSScriptRoot\.vimrc"  -Destination "$HOME/_vimrc"
Copy-Item -PassThru -Path "$PSScriptRoot\init.vim"  -Destination "$env:LOCALAPPDATA/nvim"

# The Copy-Item command also works. We use xcopy to demonstrate how to do copy in .bat script.
# Also, the xcopy has better messages printed to console.
# Copy-Item -PassThru -Path "$PSScriptRoot\.vim"  -Destination "$HOME" -Recurse -Force
Write-Host "    Copying .vim folder"
& ./vim/deploy_dot_vim_dir.bat

# Installation of plugins
nvim --headless +PlugInstall +qall
