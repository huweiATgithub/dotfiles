$ErrorActionPreference = "Stop"
# Installation of vim if not already installed
if (-not (Get-Command vim -ErrorAction SilentlyContinue)) {
    Write-Host "    Installing Vim"
    scoop install main/vim
}

# Installtion of neovim if not already installed
if (-not (Get-Command nvim -ErrorAction SilentlyContinue)) {
    Write-Host "    Installing Neovim"
    scoop install main/neovim
}

# Installation of Plugin Manager
Write-Host "    Installing Plugin Manager"
Invoke-WebRequest -useb https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim |`
    New-Item $HOME/.vim/autoload/plug.vim -Force

# Copying configurations
Write-Host "    Copying Configurations"
Copy-Item -PassThru -Path "$PSScriptRoot\.ideavimrc"  -Destination "$HOME/_ideavimrc"
Copy-Item -PassThru -Path "$PSScriptRoot\.vimrc"  -Destination "$HOME/_vimrc"
# if the nvim folder does not exist, create it
if (-not (Test-Path "$env:LOCALAPPDATA/nvim")) {
    New-Item -ItemType Directory -Path "$env:LOCALAPPDATA/nvim"
}
Copy-Item -PassThru -Path "$PSScriptRoot\init.vim"  -Destination "$env:LOCALAPPDATA/nvim/init.vim"

# The Copy-Item command also works. We use xcopy to demonstrate how to do copy in .bat script.
# Also, the xcopy has better messages printed to console.
# Copy-Item -PassThru -Path "$PSScriptRoot\.vim"  -Destination "$HOME" -Recurse -Force
Write-Host "    Copying .vim folder"
& ./vim/deploy_dot_vim_dir.bat

# Installation of node if not already installed
if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
    Write-Host "    Installing Node"
    scoop install main/nodejs
}

# Installation of Python
## If micromamba is being installed (tested by checking the MAMBAMAMBA_ROOT_PREFIX environment variable and `micromamba.exe` executable)
if ($env:MAMBA_ROOT_PREFIX -and (Get-Command micromamba.exe -ErrorAction SilentlyContinue)) {
    micromamba.exe shell hook -s powershell | Out-String | Invoke-Expression
    # check if the env has been created
    if (-not (micromamba.exe env list | Select-String -Pattern "vim" -Quiet)) {
        Write-Host "    Installing Python env for Neovim using micromamba"
        micromamba create --name vim -y python pynvim -c conda-forge
    }
}else {
## Currently, no other package manager is supported. If you are using another package manager, please install python and pynvim manually.
    Write-Host "    Python env for Neovim not installed. Please install python and pynvim manually."
    exit 1
}

# Installation of plugins
Write-Host "   Installling Plugins"
nvim --headless +PlugInstall +qall
