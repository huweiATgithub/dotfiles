function Resolve-ValidUvApplication([string]$Name) {
    $candidate = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue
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

function Install-DotfilesUv {
    param([Parameter(Mandatory = $true)][string]$LocalBin)

    $localUv = Join-Path $LocalBin "uv.exe"
    $uvCommand = Resolve-ValidUvApplication "uv"
    if ($uvCommand) {
        return $uvCommand.Source
    }

    $uvCommand = Resolve-ValidUvApplication $localUv
    if ($uvCommand) {
        return $uvCommand.Source
    }

    New-Item -ItemType Directory -Path $LocalBin -Force | Out-Null
    $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ([System.Guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path $tmpDir | Out-Null
    $installer = Join-Path $tmpDir "uv-install.ps1"
    $previousUvInstallDir = [System.Environment]::GetEnvironmentVariable("UV_INSTALL_DIR", "Process")
    $previousUvNoModifyPath = [System.Environment]::GetEnvironmentVariable("UV_NO_MODIFY_PATH", "Process")

    try {
        Invoke-WebRequest -UseBasicParsing -Uri "https://astral.sh/uv/install.ps1" -OutFile $installer | Out-Null
        $env:UV_INSTALL_DIR = $LocalBin
        $env:UV_NO_MODIFY_PATH = "1"
        $powerShellCommand = Get-Command powershell -CommandType Application -ErrorAction Stop
        & $powerShellCommand.Source -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $installer | Out-Host
        $installerSucceeded = $?
        $installerExitCode = $LASTEXITCODE
        if (-not $installerSucceeded -or $installerExitCode -ne 0) {
            throw "uv installer failed with exit code $installerExitCode"
        }

        $uvCommand = Resolve-ValidUvApplication $localUv
        if (-not $uvCommand) {
            throw "uv installer completed, but $localUv failed its version probe"
        }

        return $uvCommand.Source
    }
    finally {
        [System.Environment]::SetEnvironmentVariable("UV_INSTALL_DIR", $previousUvInstallDir, "Process")
        [System.Environment]::SetEnvironmentVariable("UV_NO_MODIFY_PATH", $previousUvNoModifyPath, "Process")
        Remove-Item -Recurse -Force $tmpDir -ErrorAction SilentlyContinue
    }
}
