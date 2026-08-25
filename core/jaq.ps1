function Resolve-ValidJaqApplication([string]$Name) {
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

function Get-DotfilesJaqAsset {
    param([Parameter(Mandatory = $true)][string]$Architecture)

    if ($Architecture -eq "X64") {
        return "jaq-x86_64-pc-windows-msvc.exe"
    }
    throw "unsupported jaq platform: Windows $Architecture"
}

function Install-DotfilesJaq {
    param(
        [Parameter(Mandatory = $true)][string]$LocalBin,
        [string]$Architecture = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString(),
        [scriptblock]$Downloader = {
            param($Uri, $OutFile)
            Invoke-WebRequest -UseBasicParsing -Uri $Uri -OutFile $OutFile
        },
        [scriptblock]$Mover = {
            param($Stage, $Target)
            if (Test-Path -LiteralPath $Target -PathType Leaf) {
                [System.IO.File]::Replace($Stage, $Target, $null)
            }
            else {
                [System.IO.File]::Move($Stage, $Target)
            }
        }
    )

    $target = Join-Path $LocalBin "jaq.exe"
    $jaqCommand = Resolve-ValidJaqApplication "jaq"
    if ($jaqCommand) {
        return $jaqCommand.Source
    }

    $jaqCommand = Resolve-ValidJaqApplication $target
    if ($jaqCommand) {
        return $jaqCommand.Source
    }

    $asset = Get-DotfilesJaqAsset -Architecture $Architecture
    $uri = "https://github.com/01mf02/jaq/releases/latest/download/$asset"
    New-Item -ItemType Directory -Path $LocalBin -Force | Out-Null
    $stage = Join-Path $LocalBin (".jaq." + [System.Guid]::NewGuid().ToString("N") + ".exe")

    try {
        & $Downloader $uri $stage | Out-Null
        if (-not (Test-Path -LiteralPath $stage -PathType Leaf)) {
            throw "jaq download did not create $stage"
        }

        $jaqCommand = Resolve-ValidJaqApplication $stage
        if (-not $jaqCommand) {
            throw "downloaded jaq executable failed its version probe"
        }

        & $Mover $stage $target | Out-Null

        $jaqCommand = Resolve-ValidJaqApplication $target
        if (-not $jaqCommand) {
            throw "installed jaq at $target failed its version probe"
        }

        return $jaqCommand.Source
    }
    finally {
        Remove-Item -LiteralPath $stage -Force -ErrorAction SilentlyContinue
    }
}
