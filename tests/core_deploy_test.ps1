param([switch]$ParseOnly)

$ErrorActionPreference = "Stop"

$rootDir = Split-Path $PSScriptRoot -Parent
$envScript = Join-Path $rootDir "core\env.ps1"
$deployScript = Join-Path $rootDir "core\deploy.ps1"

if ($ParseOnly) {
    foreach ($parseFile in @($PSCommandPath, $envScript, $deployScript)) {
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

function Test-ProcessDeploymentPrependsLocalBinAndIsIdempotent {
    $fixtureHome = Join-Path $suiteRoot "prepend\home"
    $localBin = Join-Path $fixtureHome ".local\bin"
    $unrelatedFirst = Join-Path $suiteRoot "unrelated-first"
    $unrelatedSecond = Join-Path $suiteRoot "unrelated-second"
    Set-FixtureHome $fixtureHome
    $env:Path = @($unrelatedFirst, $unrelatedSecond) -join ";"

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
    Test-ProcessDeploymentPrependsLocalBinAndIsIdempotent
    Test-EquivalentLocalBinIsNotDuplicated
}
finally {
    Set-FixtureHome $originalHome
    [System.Environment]::SetEnvironmentVariable("Path", $originalPath, "Process")
    Remove-Item -Path $suiteRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "core PowerShell tests passed"
