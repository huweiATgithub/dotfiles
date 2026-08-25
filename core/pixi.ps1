function Resolve-ValidPixiApplication([string]$Name) {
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

function Get-DotfilesPixiAsset {
    param([Parameter(Mandatory = $true)][string]$Architecture)

    if ($Architecture -eq "X64") {
        return "pixi-x86_64-pc-windows-msvc.zip"
    }
    if ($Architecture -eq "Arm64") {
        return "pixi-aarch64-pc-windows-msvc.zip"
    }
    throw "unsupported Pixi platform: Windows $Architecture"
}

function Install-DotfilesPixi {
    param(
        [Parameter(Mandatory = $true)][string]$LocalBin,
        [string]$Architecture = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
    )

    $localPixi = Join-Path $LocalBin "pixi.exe"
    $pixiCommand = Resolve-ValidPixiApplication "pixi"
    if ($pixiCommand) {
        return $pixiCommand.Source
    }

    $pixiCommand = Resolve-ValidPixiApplication $localPixi
    if ($pixiCommand) {
        return $pixiCommand.Source
    }

    $asset = Get-DotfilesPixiAsset -Architecture $Architecture
    $uri = "https://github.com/prefix-dev/pixi/releases/latest/download/$asset"
    New-Item -ItemType Directory -Path $LocalBin -Force | Out-Null
    $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ([System.Guid]::NewGuid().ToString())
    $archive = Join-Path $tmpDir $asset
    $extracted = Join-Path $tmpDir "extracted"
    $stagedPixi = Join-Path $extracted "pixi.exe"

    try {
        New-Item -ItemType Directory -Path $tmpDir | Out-Null
        Invoke-WebRequest -UseBasicParsing -Uri $uri -OutFile $archive | Out-Null
        Expand-Archive -LiteralPath $archive -DestinationPath $extracted -Force | Out-Null

        $pixiCommand = Resolve-ValidPixiApplication $stagedPixi
        if (-not $pixiCommand) {
            throw "downloaded Pixi executable failed its version probe"
        }

        if (Test-Path -LiteralPath $localPixi -PathType Leaf) {
            [System.IO.File]::Replace($stagedPixi, $localPixi, $null)
        }
        else {
            [System.IO.File]::Move($stagedPixi, $localPixi)
        }

        $pixiCommand = Resolve-ValidPixiApplication $localPixi
        if (-not $pixiCommand) {
            throw "installed Pixi at $localPixi failed its version probe"
        }

        return $pixiCommand.Source
    }
    finally {
        Remove-Item -Recurse -Force $tmpDir -ErrorAction SilentlyContinue
    }
}
