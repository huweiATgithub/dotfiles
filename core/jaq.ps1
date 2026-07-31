$DotfilesJaqVersion = "3.1.0"

function Get-DotfilesJaqAsset {
    param([Parameter(Mandatory = $true)][string]$Architecture)

    if ($Architecture -eq "X64") {
        return "jaq-x86_64-pc-windows-msvc.exe"
    }
    throw "unsupported jaq platform: Windows $Architecture"
}

function Get-DotfilesJaqDigest {
    param(
        [Parameter(Mandatory = $true)][string]$ManifestPath,
        [Parameter(Mandatory = $true)][string]$Asset
    )

    $matches = @()
    foreach ($line in [System.IO.File]::ReadAllLines($ManifestPath)) {
        $parts = @($line -split "\s+" | Where-Object { $_ -ne "" })
        if ($parts.Count -eq 2 -and $parts[1] -eq $Asset) {
            $matches += $parts[0]
        }
    }
    if ($matches.Count -ne 1 -or $matches[0] -notmatch "^[0-9a-f]{64}$") {
        throw "expected exactly one valid digest for $Asset in $ManifestPath"
    }
    return $matches[0]
}

function Install-DotfilesJaq {
    param(
        [Parameter(Mandatory = $true)][string]$LocalBin,
        [Parameter(Mandatory = $true)][string]$ManifestPath,
        [string]$Architecture = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString(),
        [scriptblock]$CommandResolver = {
            param($Name)
            Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue
        },
        [scriptblock]$Downloader = {
            param($Uri, $OutFile)
            Invoke-WebRequest -UseBasicParsing -Uri $Uri -OutFile $OutFile
        },
        [scriptblock]$Hasher = {
            param($Path)
            (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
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
    if (Test-Path -LiteralPath $target -PathType Leaf) {
        Write-Host "jaq already installed at $target"
        return
    }
    if (& $CommandResolver "jaq") {
        Write-Host "jaq already available on PATH"
        return
    }

    $asset = Get-DotfilesJaqAsset -Architecture $Architecture
    $expected = Get-DotfilesJaqDigest -ManifestPath $ManifestPath -Asset $asset
    $uri = "https://github.com/01mf02/jaq/releases/download/v$DotfilesJaqVersion/$asset"
    New-Item -ItemType Directory -Path $LocalBin -Force | Out-Null
    $stage = Join-Path $LocalBin (".jaq." + [System.Guid]::NewGuid().ToString("N") + ".exe")

    try {
        & $Downloader $uri $stage
        if (-not (Test-Path -LiteralPath $stage -PathType Leaf)) {
            throw "jaq download did not create $stage"
        }
        $actual = [string](& $Hasher $stage)
        if (-not [string]::Equals($actual, $expected, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw "checksum mismatch for $asset"
        }
        & $Mover $stage $target
        Write-Host "Installed jaq $DotfilesJaqVersion to $target"
    }
    finally {
        Remove-Item -LiteralPath $stage -Force -ErrorAction SilentlyContinue
    }
}
