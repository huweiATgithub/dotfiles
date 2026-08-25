param([switch]$ParseOnly)

$ErrorActionPreference = "Stop"

$rootDir = Split-Path $PSScriptRoot -Parent
$envScript = Join-Path $rootDir "core\env.ps1"
$deployScript = Join-Path $rootDir "core\deploy.ps1"
$jaqScript = Join-Path $rootDir "core\jaq.ps1"
$uvScript = Join-Path $rootDir "core\uv.ps1"
$pixiScript = Join-Path $rootDir "core\pixi.ps1"
$powerShellCommand = Get-Command powershell -CommandType Application -ErrorAction Stop

if ($ParseOnly) {
    foreach ($parseFile in @($PSCommandPath, $envScript, $deployScript, $jaqScript, $uvScript, $pixiScript)) {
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
$fixtureApplication = Join-Path $suiteRoot "fixture-tool.exe"
$utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false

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

function Assert-Contains([string]$text, [string]$expected, [string]$message) {
    if (-not $text.Contains($expected)) {
        Fail "$message. Missing '$expected' in: $text"
    }
}

function Get-NormalizedPathEntry([string]$entry) {
    return $entry.Trim().TrimEnd([char[]]"\/")
}

function Set-FixtureHome([string]$fixtureHome) {
    Set-Variable -Name HOME -Value $fixtureHome -Scope Global -Force
}

function Install-TestApplication {
    param(
        [Parameter(Mandatory = $true)][string]$Destination,
        [Parameter(Mandatory = $true)][string]$Label,
        [Parameter(Mandatory = $true)][int]$ExitCode
    )

    $parent = Split-Path $Destination -Parent
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    Copy-Item -Path $fixtureApplication -Destination $Destination -Force
    [System.IO.File]::WriteAllText("$Destination.label", $Label, $utf8NoBom)
    [System.IO.File]::WriteAllText("$Destination.exit-code", $ExitCode.ToString(), $utf8NoBom)
}

function Add-FixtureCoreTools {
    param(
        [Parameter(Mandatory = $true)][string]$FixtureHome,
        [int]$UvExitCode = 0
    )

    $localBin = Join-Path $FixtureHome ".local\bin"
    Install-TestApplication -Destination (Join-Path $localBin "jaq.exe") -Label "existing-jaq" -ExitCode 0
    Install-TestApplication -Destination (Join-Path $localBin "uv.exe") -Label "existing-uv" -ExitCode $UvExitCode
    Install-TestApplication -Destination (Join-Path $localBin "pixi.exe") -Label "existing-pixi" -ExitCode 0
}

function Test-JaqAssetContract {
    $asset = Get-DotfilesJaqAsset -Architecture "X64"
    Assert-Equal "jaq-x86_64-pc-windows-msvc.exe" $asset "Windows x64 asset mismatch"

    $failed = $false
    try {
        Get-DotfilesJaqAsset -Architecture "Arm64" | Out-Null
    }
    catch {
        $failed = $true
    }
    Assert-True $failed "Windows Arm64 unexpectedly resolved"
}

function Test-JaqInstallUsesLatestReleaseAndReturnsProvenPath {
    $caseRoot = Join-Path $suiteRoot "jaq-install"
    $localBin = Join-Path $caseRoot "home\.local\bin"
    $target = Join-Path $localBin "jaq.exe"
    $log = Join-Path $caseRoot "jaq.log"
    $downloadLog = New-Object System.Collections.Generic.List[string]
    $downloader = {
        param($Uri, $OutFile)
        Write-Output "downloader-noise"
        $downloadLog.Add($Uri)
        Copy-Item -Path $fixtureApplication -Destination $OutFile -Force
        [System.IO.File]::WriteAllText("$OutFile.label", "staged", $utf8NoBom)
        [System.IO.File]::WriteAllText("$OutFile.exit-code", "0", $utf8NoBom)
    }.GetNewClosure()
    $env:JAQ_TEST_LOG = $log
    $powerShellBin = Split-Path $powerShellCommand.Source -Parent
    $env:Path = @($powerShellBin, "$env:SystemRoot\System32") -join ";"

    $result = Install-DotfilesJaq `
        -LocalBin $localBin `
        -Architecture "X64" `
        -Downloader $downloader

    Assert-True (Test-Path -LiteralPath $target -PathType Leaf) "jaq.exe was not installed"
    Assert-Equal $target $result "installed jaq did not return its exact path"
    Assert-Equal 1 $downloadLog.Count "jaq download count mismatch"
    Assert-Equal `
        "https://github.com/01mf02/jaq/releases/latest/download/jaq-x86_64-pc-windows-msvc.exe" `
        $downloadLog[0] `
        "jaq download URL did not use latest stable"
    $probeLog = [System.IO.File]::ReadAllText($log)
    Assert-Contains $probeLog "staged --version" "staged jaq was not proven"
    Assert-Contains $probeLog "final --version" "installed jaq was not reproven"
    Assert-Equal `
        0 `
        @(Get-ChildItem -LiteralPath $localBin -Filter ".jaq.*.exe" -ErrorAction SilentlyContinue).Count `
        "successful install leaked staging files"

    $result = Install-DotfilesJaq -LocalBin $localBin -Architecture "X64" -Downloader {
        param($Uri, $OutFile)
        throw "downloader must not run for proven local jaq"
    }
    Assert-Equal $target $result "proven local jaq did not return its exact path"
    Assert-Equal 1 $downloadLog.Count "proven local jaq triggered another download"
}

function Test-JaqReusesProvenPathThenValidLocalFallback {
    $caseRoot = Join-Path $suiteRoot "jaq-resolution"
    $pathBin = Join-Path $caseRoot "path-bin"
    $localBin = Join-Path $caseRoot "home\.local\bin"
    $pathJaq = Join-Path $pathBin "jaq.exe"
    $localJaq = Join-Path $localBin "jaq.exe"
    $log = Join-Path $caseRoot "jaq.log"
    $powerShellBin = Split-Path $powerShellCommand.Source -Parent
    $env:JAQ_TEST_LOG = $log
    $env:Path = @($pathBin, $powerShellBin, "$env:SystemRoot\System32") -join ";"
    Install-TestApplication -Destination $pathJaq -Label "path-valid" -ExitCode 0

    $result = Install-DotfilesJaq -LocalBin $localBin -Architecture "X64" -Downloader {
        param($Uri, $OutFile)
        throw "downloader must not run for proven PATH jaq"
    }
    Assert-Equal $pathJaq $result "proven PATH jaq did not return its exact path"
    Assert-Contains ([System.IO.File]::ReadAllText($log)) "path-valid --version" "PATH jaq was not proven"

    Install-TestApplication -Destination $pathJaq -Label "path-broken" -ExitCode 9
    Install-TestApplication -Destination $localJaq -Label "local-valid" -ExitCode 0
    $result = Install-DotfilesJaq -LocalBin $localBin -Architecture "X64" -Downloader {
        param($Uri, $OutFile)
        throw "downloader must not run for proven local jaq"
    }
    $probeLog = [System.IO.File]::ReadAllText($log)
    Assert-Equal $localJaq $result "valid local jaq did not follow a broken PATH jaq"
    Assert-Contains $probeLog "path-broken --version" "broken PATH jaq was not checked"
    Assert-Contains $probeLog "local-valid --version" "local jaq was not proven"
}

function Test-JaqUnsupportedAndFailedStageBoundaries {
    $caseRoot = Join-Path $suiteRoot "jaq-boundaries"
    $localBin = Join-Path $caseRoot "home\.local\bin"
    $target = Join-Path $localBin "jaq.exe"
    $powerShellBin = Split-Path $powerShellCommand.Source -Parent
    $env:Path = @($powerShellBin, "$env:SystemRoot\System32") -join ";"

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
            -Architecture "Arm64" `
            -Downloader $countingDownloader
    }
    catch {
        $failed = $true
    }
    Assert-True $failed "unsupported Windows architecture succeeded"
    Assert-Equal 0 $downloadCount "unsupported architecture reached downloader"

    New-Item -ItemType Directory -Path $localBin -Force | Out-Null
    $oldTarget = [byte[]](0, 1, 2, 3)
    [System.IO.File]::WriteAllBytes($target, $oldTarget)
    $env:JAQ_TEST_LOG = Join-Path $caseRoot "jaq.log"
    $failingDownloader = {
        param($Uri, $OutFile)
        Copy-Item -Path $fixtureApplication -Destination $OutFile -Force
        [System.IO.File]::WriteAllText("$OutFile.label", "staged-broken", $utf8NoBom)
        [System.IO.File]::WriteAllText("$OutFile.exit-code", "12", $utf8NoBom)
    }.GetNewClosure()
    $failed = $false
    try {
        Install-DotfilesJaq `
            -LocalBin $localBin `
            -Architecture "X64" `
            -Downloader $failingDownloader
    }
    catch {
        $failed = $true
    }
    Assert-True $failed "failed staged jaq probe succeeded"
    Assert-Contains `
        ([System.IO.File]::ReadAllText($env:JAQ_TEST_LOG)) `
        "staged-broken --version" `
        "staged jaq was not probed"
    Assert-Equal `
        ([System.Convert]::ToBase64String($oldTarget)) `
        ([System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($target))) `
        "failed staged probe changed the target"
    Assert-Equal `
        0 `
        @(Get-ChildItem -LiteralPath $localBin -Filter ".jaq.*.exe" -ErrorAction SilentlyContinue).Count `
        "failed staged probe leaked staging files"
}

function Test-CoreProvesToolsInOrderBeforePathDeployment {
    $successHome = Join-Path $suiteRoot "tool-order\home"
    $successLocalBin = Join-Path $successHome ".local\bin"
    $successLog = Join-Path $suiteRoot "tool-order\tools.log"
    $unrelatedPath = Join-Path $suiteRoot "tool-order-unrelated"
    Set-FixtureHome $successHome
    $env:Path = $unrelatedPath
    $env:JAQ_TEST_LOG = $successLog
    Add-FixtureCoreTools -FixtureHome $successHome

    & $deployScript -DotfilesSetupChild -EnvironmentTarget Process

    $successLines = @([System.IO.File]::ReadAllLines($successLog))
    Assert-Equal 3 $successLines.Count "Core tool probe count mismatch"
    Assert-Equal "existing-jaq --version" $successLines[0] "Core did not prove jaq first"
    Assert-Equal "existing-uv --version" $successLines[1] "Core did not prove uv second"
    Assert-Equal "existing-pixi --version" $successLines[2] "Core did not prove Pixi third"
    Assert-Equal $successLocalBin @($env:Path -split ";")[0] "Core did not deploy PATH after tool proof"

    $failureHome = Join-Path $suiteRoot "tool-failure\home"
    $failureLog = Join-Path $suiteRoot "tool-failure\tools.log"
    $failurePath = Join-Path $suiteRoot "tool-failure-unrelated"
    Set-FixtureHome $failureHome
    $env:Path = $failurePath
    $env:JAQ_TEST_LOG = $failureLog
    Add-FixtureCoreTools -FixtureHome $failureHome -UvExitCode 9
    function global:Invoke-WebRequest {
        throw "fixture uv download failure"
    }

    $failed = $false
    try {
        & $deployScript -DotfilesSetupChild -EnvironmentTarget Process
    }
    catch {
        $failed = $true
    }
    finally {
        Remove-Item -Path Function:\Invoke-WebRequest -Force -ErrorAction SilentlyContinue
    }

    Assert-True $failed "Core succeeded after uv failed"
    $failureLines = @([System.IO.File]::ReadAllLines($failureLog))
    Assert-Equal 2 $failureLines.Count "Core continued probing after uv failure"
    Assert-Equal "existing-jaq --version" $failureLines[0] "failed Core run did not prove jaq first"
    Assert-Equal "existing-uv --version" $failureLines[1] "failed Core run did not stop at uv"
    Assert-Equal $failurePath $env:Path "Core changed process PATH after uv failed"
}

function Test-ProcessDeploymentPrependsLocalBinAndIsIdempotent {
    $fixtureHome = Join-Path $suiteRoot "prepend\home"
    $localBin = Join-Path $fixtureHome ".local\bin"
    $unrelatedFirst = Join-Path $suiteRoot "unrelated-first"
    $unrelatedSecond = Join-Path $suiteRoot "unrelated-second"
    Set-FixtureHome $fixtureHome
    $env:Path = @($unrelatedFirst, $unrelatedSecond) -join ";"
    Add-FixtureCoreTools -FixtureHome $fixtureHome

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
    Add-FixtureCoreTools -FixtureHome $fixtureHome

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
$originalJaqTestLog = [System.Environment]::GetEnvironmentVariable("JAQ_TEST_LOG", "Process")
New-Item -ItemType Directory -Path $suiteRoot -Force | Out-Null
try {
    $applicationSource = @'
using System;
using System.IO;
using System.Reflection;

public static class CoreFixtureApplication
{
    public static int Main(string[] args)
    {
        string executable = Assembly.GetExecutingAssembly().Location;
        string labelPath = executable + ".label";
        string exitCodePath = executable + ".exit-code";
        string label = File.Exists(labelPath) ? File.ReadAllText(labelPath) : "final";
        int exitCode = File.Exists(exitCodePath) ? Int32.Parse(File.ReadAllText(exitCodePath)) : 0;
        string log = Environment.GetEnvironmentVariable("JAQ_TEST_LOG");
        if (!String.IsNullOrEmpty(log))
        {
            File.AppendAllText(log, label + " " + String.Join(" ", args) + Environment.NewLine);
        }
        return exitCode;
    }
}
'@
    $addTypeArguments = @{
        TypeDefinition = $applicationSource
        Language = "CSharp"
        OutputAssembly = $fixtureApplication
        OutputType = "ConsoleApplication"
    }
    Add-Type @addTypeArguments

    . $jaqScript
    Test-JaqAssetContract
    Test-JaqInstallUsesLatestReleaseAndReturnsProvenPath
    Test-JaqReusesProvenPathThenValidLocalFallback
    Test-JaqUnsupportedAndFailedStageBoundaries
    Test-CoreProvesToolsInOrderBeforePathDeployment
    Test-ProcessDeploymentPrependsLocalBinAndIsIdempotent
    Test-EquivalentLocalBinIsNotDuplicated
}
finally {
    Set-FixtureHome $originalHome
    [System.Environment]::SetEnvironmentVariable("Path", $originalPath, "Process")
    [System.Environment]::SetEnvironmentVariable("JAQ_TEST_LOG", $originalJaqTestLog, "Process")
    Remove-Item -Path $suiteRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "core PowerShell tests passed"
