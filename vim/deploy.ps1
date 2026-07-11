param(
    [ValidateSet("User", "Process")]
    [string]$EnvironmentTarget = "User"
)

$ErrorActionPreference = "Stop"

function ConvertTo-VimPath($path) {
    return $path.Replace('\', '/').Replace("'", "''")
}

function ConvertTo-AbsoluteWindowsPath {
    param(
        [AllowEmptyString()]
        [string]$Path,
        [string]$Description
    )

    $trimmedPath = $Path.Trim()
    $isDriveAbsolute = $trimmedPath.Length -ge 3 -and
        [char]::IsLetter($trimmedPath[0]) -and
        $trimmedPath[1] -eq ':' -and
        ($trimmedPath[2] -eq '\' -or $trimmedPath[2] -eq '/')
    $isUncAbsolute = $trimmedPath.StartsWith('\\') -or $trimmedPath.StartsWith('//')
    if (-not $isDriveAbsolute -and -not $isUncAbsolute) {
        throw "$Description is not an absolute path: $trimmedPath"
    }

    return [System.IO.Path]::GetFullPath($trimmedPath)
}

function Invoke-CheckedNativeCommand {
    param(
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.ApplicationInfo]$Command,
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [string[]]$Arguments,
        [switch]$CaptureOutput
    )

    if ($CaptureOutput) {
        $output = & $Command.Source @Arguments
    } else {
        & $Command.Source @Arguments
    }

    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        throw "Native command failed with exit code ${exitCode}: $($Command.Source) $($Arguments -join ' ')"
    }

    if ($CaptureOutput) {
        return $output
    }
}

# Installation of vim if not already installed
$vimCommand = Get-Command vim -CommandType Application -ErrorAction SilentlyContinue
if (-not $vimCommand) {
    Write-Host "    Installing Vim"
    $scoopCommand = Get-Command scoop -CommandType Application -ErrorAction Stop
    Invoke-CheckedNativeCommand -Command $scoopCommand -Arguments @("install", "main/vim")
    $vimCommand = Get-Command vim -CommandType Application -ErrorAction SilentlyContinue
    if (-not $vimCommand) {
        throw "Vim installation completed, but vim could not be resolved"
    }
}

# Installation of neovim if not already installed
$nvimCommand = Get-Command nvim -CommandType Application -ErrorAction SilentlyContinue
if (-not $nvimCommand) {
    Write-Host "    Installing Neovim"
    $scoopCommand = Get-Command scoop -CommandType Application -ErrorAction Stop
    Invoke-CheckedNativeCommand -Command $scoopCommand -Arguments @("install", "main/neovim")
    $nvimCommand = Get-Command nvim -CommandType Application -ErrorAction SilentlyContinue
    if (-not $nvimCommand) {
        throw "Neovim installation completed, but nvim could not be resolved"
    }
}

Invoke-CheckedNativeCommand -Command $nvimCommand -Arguments @("--version") | Out-Null
$env:EDITOR = "nvim"
[Environment]::SetEnvironmentVariable("EDITOR", "nvim", $EnvironmentTarget)

# Run the core uv deployer before resolving uv for provider work
$uvDeploy = Join-Path (Split-Path $PSScriptRoot -Parent) "uv\deploy.ps1"
$corePowerShellCommand = Get-Command powershell -CommandType Application -ErrorAction Stop
Invoke-CheckedNativeCommand -Command $corePowerShellCommand -Arguments @(
    "-NoLogo",
    "-NoProfile",
    "-NonInteractive",
    "-ExecutionPolicy",
    "Bypass",
    "-File",
    $uvDeploy
)

# Resolve and prove uv from PATH or the local core installation
$pathUvCommand = Get-Command uv -CommandType Application -ErrorAction SilentlyContinue |
    Select-Object -First 1
$localUv = Join-Path $HOME ".local\bin\uv.exe"
$localUvCommand = Get-Command $localUv -CommandType Application -ErrorAction SilentlyContinue |
    Select-Object -First 1
$provenUvCommand = $null
$seenUvSources = @()
foreach ($uvCandidate in @($pathUvCommand, $localUvCommand)) {
    if (-not $uvCandidate -or $seenUvSources -contains $uvCandidate.Source) {
        continue
    }

    $seenUvSources += $uvCandidate.Source
    try {
        Invoke-CheckedNativeCommand -Command $uvCandidate -Arguments @("--version") | Out-Null
        $provenUvCommand = $uvCandidate
        break
    } catch {
        Write-Warning "Ignoring unusable uv candidate $($uvCandidate.Source): $($_.Exception.Message)"
    }
}
if (-not $provenUvCommand) {
    throw "No working uv command is available for the Neovim Python provider"
}

# Create and update the dedicated Neovim Python environment
$pythonEnv = Join-Path $env:LOCALAPPDATA "dotfiles\nvim-python"
$pythonHost = Join-Path $pythonEnv "Scripts\python.exe"
$requirements = Join-Path $PSScriptRoot "requirements-neovim.txt"
if (-not (Test-Path $pythonHost)) {
    Invoke-CheckedNativeCommand -Command $provenUvCommand -Arguments @("venv", $pythonEnv)
}
if (-not (Test-Path $pythonHost)) {
    throw "Python provider executable not found: $pythonHost"
}
$pythonCandidate = Get-Command $pythonHost -CommandType Application -ErrorAction Stop
Invoke-CheckedNativeCommand -Command $provenUvCommand -Arguments @("pip", "install", "--python", $pythonHost, "-r", $requirements)

# Installation of node if not already installed
$nodeCandidate = Get-Command node -CommandType Application -ErrorAction SilentlyContinue |
    Select-Object -First 1
if (-not $nodeCandidate) {
    Write-Host "    Installing Node"
    $scoopCommand = Get-Command scoop -CommandType Application -ErrorAction Stop
    Invoke-CheckedNativeCommand -Command $scoopCommand -Arguments @("install", "main/nodejs")
    $nodeCandidate = Get-Command node -CommandType Application -ErrorAction SilentlyContinue |
        Select-Object -First 1
}
if (-not $nodeCandidate) {
    throw "Node installation completed, but node could not be resolved"
}
Invoke-CheckedNativeCommand -Command $nodeCandidate -Arguments @("--version") | Out-Null
$provenNodeCommand = $nodeCandidate

$nodeCommandDirectory = Split-Path $provenNodeCommand.Source -Parent
$npmCandidate = Get-Command npm -CommandType Application -ErrorAction SilentlyContinue |
    Where-Object {
        [string]::Equals(
            (Split-Path $_.Source -Parent),
            $nodeCommandDirectory,
            [System.StringComparison]::OrdinalIgnoreCase
        )
    } |
    Select-Object -First 1
if (-not $npmCandidate) {
    throw "npm could not be resolved alongside the proven Node command"
}
Invoke-CheckedNativeCommand -Command $npmCandidate -Arguments @("--version") | Out-Null
$provenNpmCommand = $npmCandidate

$npmRootOutput = Invoke-CheckedNativeCommand -Command $provenNpmCommand -Arguments @("root", "-g") -CaptureOutput
$npmRootCandidate = $npmRootOutput | Select-Object -Last 1
$absoluteNpmRoot = ConvertTo-AbsoluteWindowsPath -Path $npmRootCandidate -Description "npm global root"
$nodeHostJavaScript = Join-Path $absoluteNpmRoot "neovim\bin\cli.js"
if (-not (Test-Path -LiteralPath $nodeHostJavaScript -PathType Leaf)) {
    Invoke-CheckedNativeCommand -Command $provenNpmCommand -Arguments @("install", "-g", "neovim")
}
if (-not (Test-Path -LiteralPath $nodeHostJavaScript -PathType Leaf)) {
    throw "Neovim Node-provider JavaScript was not found after npm installation: $nodeHostJavaScript"
}
Invoke-CheckedNativeCommand -Command $provenNodeCommand -Arguments @($nodeHostJavaScript, "--version") | Out-Null
$provenNodeHostPath = $nodeHostJavaScript

# Discover the real Python base for optional classic-Vim settings
$pythonBaseOutput = Invoke-CheckedNativeCommand -Command $pythonCandidate -Arguments @("-c", "import sys; print(sys.base_prefix)") -CaptureOutput
$provenPythonCommand = $pythonCandidate
$pythonBase = $pythonBaseOutput | Select-Object -Last 1
if ([string]::IsNullOrWhiteSpace($pythonBase)) {
    throw "Python provider did not report sys.base_prefix"
}
$pythonBase = $pythonBase.Trim()
$pythonDll = Get-ChildItem -Path $pythonBase -Filter "python3*.dll" -File |
    Sort-Object Name |
    Select-Object -First 1

# Installation of Plugin Manager
Write-Host "    Installing Plugin Manager"
$pluginManager = Join-Path $HOME ".vim\autoload\plug.vim"
New-Item -ItemType Directory -Path (Split-Path $pluginManager -Parent) -Force | Out-Null
Invoke-WebRequest -UseBasicParsing -Uri https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim -OutFile $pluginManager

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
$batchHelper = Get-Command "$PSScriptRoot\deploy_dot_vim_dir.bat" -CommandType Application -ErrorAction Stop
Invoke-CheckedNativeCommand -Command $batchHelper -Arguments @()

$providerConfig = Join-Path $HOME ".vim\dotfiles-providers.vim"
$providerLines = @(
    '" Generated by dotfiles vim/deploy.ps1. Do not edit by hand.'
    "let g:python3_host_prog = '$(ConvertTo-VimPath $provenPythonCommand.Source)'"
    "let g:coc_node_path = '$(ConvertTo-VimPath $provenNodeCommand.Source)'"
    "let `$PATH = '$(ConvertTo-VimPath $nodeCommandDirectory);' . `$PATH"
    "let g:node_host_prog = '$(ConvertTo-VimPath $provenNodeHostPath)'"
)

if ($pythonDll) {
    $providerLines += "if !has('nvim')"
    $providerLines += "    let &pythonthreedll = '$(ConvertTo-VimPath $pythonDll.FullName)'"
    $providerLines += "    let &pythonthreehome = '$(ConvertTo-VimPath $pythonBase)'"
    $providerLines += "endif"
}

$utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false
$providerDirectory = Split-Path $providerConfig -Parent
$providerTemp = Join-Path $providerDirectory (".dotfiles-providers." + [guid]::NewGuid().ToString("N"))
try {
    [System.IO.File]::WriteAllLines($providerTemp, $providerLines, $utf8NoBom)
    if ([System.IO.File]::Exists($providerConfig)) {
        $providerBackup = [System.Management.Automation.Language.NullString]::Value
        [System.IO.File]::Replace($providerTemp, $providerConfig, $providerBackup)
    } else {
        [System.IO.File]::Move($providerTemp, $providerConfig)
    }
} finally {
    if ([System.IO.File]::Exists($providerTemp)) {
        [System.IO.File]::Delete($providerTemp)
    }
}

# Installation of plugins
Write-Host "   Installling Plugins"
Invoke-CheckedNativeCommand -Command $nvimCommand -Arguments @("--headless", "+PlugInstall", "+qall")
