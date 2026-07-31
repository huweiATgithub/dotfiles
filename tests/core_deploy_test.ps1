param([switch]$ParseOnly)

$ErrorActionPreference = "Stop"

$rootDir = Split-Path $PSScriptRoot -Parent
$envScript = Join-Path $rootDir "core\env.ps1"
$deployScript = Join-Path $rootDir "core\deploy.ps1"
$jaqScript = Join-Path $rootDir "core\jaq.ps1"
$jaqManifest = Join-Path $rootDir "core\jaq-v3.1.0.sha256"

if ($ParseOnly) {
    foreach ($parseFile in @($PSCommandPath, $envScript, $deployScript, $jaqScript)) {
        $tokens = $null
        $parseErrors = $null
        [System.Management.Automation.Language.Parser]::ParseFile(
            $parseFile,
            [ref]$tokens,
            [ref]$parseErrors
        ) | Out-Null
        if ($parseErrors.Count -gt 0) {
            throw "PowerShell parse failed for ${parseFile}: $($parseErrors -join '; ')"
        }
    }

    Write-Host "core PowerShell parse checks passed"
    exit 0
}

$suiteRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("dotfiles-core-test-" + [System.Guid]::NewGuid())

function Fail([string]$message) {
    throw "FAIL: $message"
}

function Assert-Equal($expected, $actual, [string]$message) {
    if ($expected -ne $actual) {
        Fail "$message. Expected '$expected', got '$actual'"
    }
}

function Assert-True([bool]$condition, [string]$message) {
    if (-not $condition) {
        Fail $message
    }
}

function Get-NormalizedPathEntry([string]$entry) {
    return $entry.Trim().TrimEnd([char[]]"\/")
}

function Set-FixtureHome([string]$fixtureHome) {
    Set-Variable -Name HOME -Value $fixtureHome -Scope Global -Force
}

function Add-FixtureJaq([string]$fixtureHome) {
    $localBin = Join-Path $fixtureHome ".local\bin"
    New-Item -ItemType Directory -Path $localBin -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $localBin "jaq.exe"), "existing-jaq")
}

function Test-JaqAssetAndManifestContract {
    $asset = Get-DotfilesJaqAsset -Architecture "X64"
    Assert-Equal "jaq-x86_64-pc-windows-msvc.exe" $asset "Windows x64 asset mismatch"
    Assert-Equal `
        "8f4acdbd567f5f4615d95c64b0409f6d73d1597a8b1d847efae50aeacde5a43a" `
        (Get-DotfilesJaqDigest -ManifestPath $jaqManifest -Asset $asset) `
        "Windows x64 digest mismatch"

    $failed = $false
    try {
        Get-DotfilesJaqAsset -Architecture "Arm64" | Out-Null
    }
    catch {
        $failed = $true
    }
    Assert-True $failed "Windows Arm64 unexpectedly resolved"
}

function Test-JaqInstallSuccessAndChecksumFailure {
    $caseRoot = Join-Path $suiteRoot "jaq-install"
    $localBin = Join-Path $caseRoot "home\.local\bin"
    $target = Join-Path $localBin "jaq.exe"
    $expectedDigest = Get-DotfilesJaqDigest `
        -ManifestPath $jaqManifest `
        -Asset "jaq-x86_64-pc-windows-msvc.exe"
    $downloadLog = New-Object System.Collections.Generic.List[string]
    $resolver = { param($Name) return $null }.GetNewClosure()
    $downloader = {
        param($Uri, $OutFile)
        $downloadLog.Add($Uri)
        [System.IO.File]::WriteAllText($OutFile, "fixture-binary")
    }.GetNewClosure()
    $hasher = { param($Path) return $expectedDigest }.GetNewClosure()

    Install-DotfilesJaq `
        -LocalBin $localBin `
        -ManifestPath $jaqManifest `
        -Architecture "X64" `
        -CommandResolver $resolver `
        -Downloader $downloader `
        -Hasher $hasher

    Assert-True (Test-Path -LiteralPath $target -PathType Leaf) "jaq.exe was not installed"
    Assert-Equal "fixture-binary" ([System.IO.File]::ReadAllText($target)) "installed jaq bytes differ"
    Assert-Equal 1 $downloadLog.Count "jaq download count mismatch"
    Assert-True `
        ($downloadLog[0] -like "*/v3.1.0/jaq-x86_64-pc-windows-msvc.exe") `
        "jaq download URL was not pinned"
    Assert-Equal `
        0 `
        @(Get-ChildItem -LiteralPath $localBin -Filter ".jaq.*.exe" -ErrorAction SilentlyContinue).Count `
        "successful install leaked staging files"

    Remove-Item -LiteralPath $target -Force
    $failed = $false
    try {
        Install-DotfilesJaq `
            -LocalBin $localBin `
            -ManifestPath $jaqManifest `
            -Architecture "X64" `
            -CommandResolver $resolver `
            -Downloader $downloader `
            -Hasher { param($Path) return ("0" * 64) }
    }
    catch {
        $failed = $true
    }
    Assert-True $failed "checksum mismatch succeeded"
    Assert-True (-not (Test-Path -LiteralPath $target)) "checksum mismatch exposed jaq.exe"
    Assert-Equal `
        0 `
        @(Get-ChildItem -LiteralPath $localBin -Filter ".jaq.*.exe" -ErrorAction SilentlyContinue).Count `
        "checksum mismatch leaked staging files"
}

function Test-JaqSkipUnsupportedAndMoveFailure {
    $caseRoot = Join-Path $suiteRoot "jaq-boundaries"
    $localBin = Join-Path $caseRoot "home\.local\bin"
    $target = Join-Path $localBin "jaq.exe"
    New-Item -ItemType Directory -Path $localBin -Force | Out-Null
    [System.IO.File]::WriteAllText($target, "existing-jaq")
    $throwingDownloader = { param($Uri, $OutFile) throw "downloader must not run" }

    Install-DotfilesJaq `
        -LocalBin $localBin `
        -ManifestPath $jaqManifest `
        -Architecture "X64" `
        -CommandResolver { param($Name) return $null } `
        -Downloader $throwingDownloader
    Assert-Equal "existing-jaq" ([System.IO.File]::ReadAllText($target)) "existing target changed"

    Remove-Item -LiteralPath $target -Force
    Install-DotfilesJaq `
        -LocalBin $localBin `
        -ManifestPath $jaqManifest `
        -Architecture "X64" `
        -CommandResolver { param($Name) return [pscustomobject]@{ Source = "fixture-jaq" } } `
        -Downloader $throwingDownloader
    Assert-True (-not (Test-Path -LiteralPath $target)) "PATH skip created a target"

    $downloadCount = 0
    $failed = $false
    $countingDownloader = {
        param($Uri, $OutFile)
        $downloadCount++
        throw "unsupported platform reached downloader"
    }.GetNewClosure()
    try {
        Install-DotfilesJaq `
            -LocalBin $localBin `
            -ManifestPath $jaqManifest `
            -Architecture "Arm64" `
            -CommandResolver { param($Name) return $null } `
            -Downloader $countingDownloader
    }
    catch {
        $failed = $true
    }
    Assert-True $failed "unsupported Windows architecture succeeded"
    Assert-Equal 0 $downloadCount "unsupported architecture reached downloader"

    $expectedDigest = Get-DotfilesJaqDigest `
        -ManifestPath $jaqManifest `
        -Asset "jaq-x86_64-pc-windows-msvc.exe"
    $raceDownloader = {
        param($Uri, $OutFile)
        [System.IO.File]::WriteAllText($OutFile, "new-jaq")
        [System.IO.File]::WriteAllText($target, "race-existing")
    }.GetNewClosure()
    $failed = $false
    try {
        Install-DotfilesJaq `
            -LocalBin $localBin `
            -ManifestPath $jaqManifest `
            -Architecture "X64" `
            -CommandResolver { param($Name) return $null } `
            -Downloader $raceDownloader `
            -Hasher { param($Path) return $expectedDigest }.GetNewClosure() `
            -Mover { param($Stage, $Target) throw "fixture move failure" }
    }
    catch {
        $failed = $true
    }
    Assert-True $failed "move failure succeeded"
    Assert-Equal "race-existing" ([System.IO.File]::ReadAllText($target)) "move failure changed target"
    Assert-Equal `
        0 `
        @(Get-ChildItem -LiteralPath $localBin -Filter ".jaq.*.exe" -ErrorAction SilentlyContinue).Count `
        "move failure leaked staging files"
}

function Test-ProcessDeploymentPrependsLocalBinAndIsIdempotent {
    $fixtureHome = Join-Path $suiteRoot "prepend\home"
    $localBin = Join-Path $fixtureHome ".local\bin"
    $unrelatedFirst = Join-Path $suiteRoot "unrelated-first"
    $unrelatedSecond = Join-Path $suiteRoot "unrelated-second"
    Set-FixtureHome $fixtureHome
    $env:Path = @($unrelatedFirst, $unrelatedSecond) -join ";"
    Add-FixtureJaq $fixtureHome

    & $deployScript -DotfilesSetupChild -EnvironmentTarget Process

    Assert-True (Test-Path -LiteralPath $localBin -PathType Container) "process deployment did not create local-bin"
    $entries = @($env:Path -split ";")
    Assert-Equal $localBin $entries[0] "process PATH does not start with fixture local-bin"
    Assert-Equal (@($unrelatedFirst, $unrelatedSecond) -join ";") (@($entries[1], $entries[2]) -join ";") "unrelated PATH entries changed order"

    $pathAfterFirstRun = $env:Path
    & $deployScript -DotfilesSetupChild -EnvironmentTarget Process
    Assert-Equal $pathAfterFirstRun $env:Path "second process deployment changed PATH"
}

function Test-EquivalentLocalBinIsNotDuplicated {
    $fixtureHome = Join-Path $suiteRoot "equivalent\home"
    $localBin = Join-Path $fixtureHome ".local\bin"
    $equivalentLocalBin = $localBin.ToUpperInvariant() + "\"
    $unrelatedFirst = Join-Path $suiteRoot "equivalent-first"
    $unrelatedSecond = Join-Path $suiteRoot "equivalent-second"
    $initialPath = @($equivalentLocalBin, $unrelatedFirst, $unrelatedSecond) -join ";"
    Set-FixtureHome $fixtureHome
    $env:Path = $initialPath
    Add-FixtureJaq $fixtureHome

    & $deployScript -DotfilesSetupChild -EnvironmentTarget Process

    Assert-Equal $initialPath $env:Path "mixed-case trailing-separator local-bin changed PATH"
    $localBinKey = Get-NormalizedPathEntry $localBin
    $equivalentEntries = @($env:Path -split ";" | Where-Object {
        [string]::Equals(
            (Get-NormalizedPathEntry $_),
            $localBinKey,
            [System.StringComparison]::OrdinalIgnoreCase
        )
    })
    Assert-Equal 1 $equivalentEntries.Count "equivalent local-bin entry was duplicated"
    $entries = @($env:Path -split ";")
    Assert-Equal (@($unrelatedFirst, $unrelatedSecond) -join ";") (@($entries[1], $entries[2]) -join ";") "equivalent-path deployment reordered unrelated entries"
}

$originalHome = $HOME
$originalPath = [System.Environment]::GetEnvironmentVariable("Path", "Process")
New-Item -ItemType Directory -Path $suiteRoot -Force | Out-Null
try {
    . $jaqScript
    Test-JaqAssetAndManifestContract
    Test-JaqInstallSuccessAndChecksumFailure
    Test-JaqSkipUnsupportedAndMoveFailure
    Test-ProcessDeploymentPrependsLocalBinAndIsIdempotent
    Test-EquivalentLocalBinIsNotDuplicated
}
finally {
    Set-FixtureHome $originalHome
    [System.Environment]::SetEnvironmentVariable("Path", $originalPath, "Process")
    Remove-Item -Path $suiteRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "core PowerShell tests passed"
