param([switch]$DotfilesSetupChild)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path $PSScriptRoot -Parent
$setupScript = Join-Path $repoRoot "setup.ps1"
if (-not $DotfilesSetupChild) {
    [Console]::Error.WriteLine("Error: direct invocation of uv\deploy.ps1 is unsupported. Run: & `"$setupScript`" uv")
    exit 2
}

$localBin = Join-Path $HOME ".local\bin"
$localUv = Join-Path $localBin "uv.exe"

function Resolve-ValidUvApplication([string]$name) {
    $candidate = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue
    if (-not $candidate) {
        return $null
    }

    try {
        & $candidate.Source --version > $null 2>&1
        $invocationSucceeded = $?
        $exitCode = $LASTEXITCODE
    }
    catch {
        return $null
    }
    if (-not $invocationSucceeded -or $exitCode -ne 0) {
        return $null
    }

    return $candidate
}

function Resolve-ValidLocalUv([string]$path) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        return $null
    }

    return Resolve-ValidUvApplication $path
}

$uvCommand = Resolve-ValidUvApplication "uv"
if ($uvCommand) {
    Write-Host "uv already installed: $($uvCommand.Source)"
    exit 0
}

$uvCommand = Resolve-ValidLocalUv $localUv
if ($uvCommand) {
    Write-Host "uv already installed: $($uvCommand.Source)"
    exit 0
}

New-Item -ItemType Directory -Path $localBin -Force | Out-Null

$tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ([System.Guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $tmpDir | Out-Null
$installer = Join-Path $tmpDir "uv-install.ps1"
$previousUvInstallDir = [System.Environment]::GetEnvironmentVariable("UV_INSTALL_DIR", "Process")
$previousUvNoModifyPath = [System.Environment]::GetEnvironmentVariable("UV_NO_MODIFY_PATH", "Process")

try {
    Invoke-WebRequest -UseBasicParsing -Uri "https://astral.sh/uv/install.ps1" -OutFile $installer
    $env:UV_INSTALL_DIR = $localBin
    $env:UV_NO_MODIFY_PATH = "1"
    $powerShellCommand = Get-Command powershell -CommandType Application -ErrorAction Stop
    & $powerShellCommand.Source -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $installer
    $installerSucceeded = $?
    $installerExitCode = $LASTEXITCODE
    if (-not $installerSucceeded -or $installerExitCode -ne 0) {
        throw "uv installer failed with exit code $installerExitCode"
    }

    if (-not (Test-Path -LiteralPath $localUv -PathType Leaf)) {
        throw "uv installer completed, but $localUv was not created"
    }

    $uvCommand = Resolve-ValidUvApplication $localUv
    if (-not $uvCommand) {
        throw "uv installer completed, but $localUv failed its version probe"
    }

    Write-Host "uv installed: $($uvCommand.Source)"
}
finally {
    [System.Environment]::SetEnvironmentVariable("UV_INSTALL_DIR", $previousUvInstallDir, "Process")
    [System.Environment]::SetEnvironmentVariable("UV_NO_MODIFY_PATH", $previousUvNoModifyPath, "Process")
    Remove-Item -Recurse -Force $tmpDir -ErrorAction SilentlyContinue
}
