$ErrorActionPreference = "Stop"

$rootDir = Split-Path $PSScriptRoot -Parent
$pixiLibrary = Join-Path $rootDir "core\pixi.ps1"
$powerShellCommand = Get-Command powershell -CommandType Application -ErrorAction Stop
$suiteRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("dotfiles-pixi-test-" + [System.Guid]::NewGuid())
$fixtureApplication = Join-Path $suiteRoot "fixture-pixi.exe"
$utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false

function Fail([string]$message) {
    throw "FAIL: $message"
}

function Assert-Equal($expected, $actual, [string]$message) {
    if ($expected -ne $actual) {
        Fail "$message. Expected '$expected', got '$actual'"
    }
}

function Assert-Contains([string]$text, [string]$expected, [string]$message) {
    if (-not $text.Contains($expected)) {
        Fail "$message. Missing '$expected' in: $text"
    }
}

function Assert-NotContains([string]$text, [string]$unexpected, [string]$message) {
    if ($text.Contains($unexpected)) {
        Fail "$message. Found '$unexpected' in: $text"
    }
}

function Read-TestFile([string]$path) {
    if (-not [System.IO.File]::Exists($path)) {
        Fail "expected test output file: $path"
    }
    return [System.IO.File]::ReadAllText($path)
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

function New-PixiFixture {
    $path = Join-Path $suiteRoot ([System.Guid]::NewGuid().ToString())
    $fixtureHome = Join-Path $path "home"
    $bin = Join-Path $path "bin"
    $log = Join-Path $path "pixi.log"
    $environmentLog = Join-Path $path "environment.log"
    $harness = Join-Path $path "harness.ps1"
    New-Item -ItemType Directory -Path $fixtureHome, $bin -Force | Out-Null
    [System.IO.File]::WriteAllText($log, "", $utf8NoBom)

    $harnessSource = @'
param(
    [Parameter(Mandatory = $true)][string]$LibraryPath,
    [Parameter(Mandatory = $true)][string]$Architecture
)

$ErrorActionPreference = "Stop"

function Invoke-WebRequest {
    param(
        [switch]$UseBasicParsing,
        [string]$Uri,
        [string]$OutFile
    )

    [System.IO.File]::AppendAllText(
        $env:PIXI_TEST_LOG,
        "download $Uri" + [System.Environment]::NewLine
    )
    [System.IO.File]::WriteAllText($OutFile, "fixture archive")
}

function Expand-Archive {
    param(
        [string]$LiteralPath,
        [string]$DestinationPath,
        [switch]$Force
    )

    [System.IO.File]::AppendAllText(
        $env:PIXI_TEST_LOG,
        "extract $LiteralPath" + [System.Environment]::NewLine
    )
    New-Item -ItemType Directory -Path $DestinationPath -Force | Out-Null
    $staged = Join-Path $DestinationPath "pixi.exe"
    Copy-Item -Path $env:PIXI_TEST_APP_SOURCE -Destination $staged -Force
    [System.IO.File]::WriteAllText("$staged.label", "staged")
    [System.IO.File]::WriteAllText("$staged.exit-code", $env:PIXI_TEST_STAGED_EXIT_CODE)
}

Set-Variable -Name HOME -Value $env:PIXI_TEST_HOME -Scope Global -Force

$status = 0
try {
    . $LibraryPath
    $localBin = Join-Path $HOME ".local\bin"
    Install-DotfilesPixi -LocalBin $localBin -Architecture $Architecture | Write-Output
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    $status = 1
}
finally {
    [System.IO.File]::WriteAllText($env:PIXI_TEST_ENVIRONMENT_LOG, $env:PIXI_HOME)
}

exit $status
'@
    [System.IO.File]::WriteAllText($harness, $harnessSource, $utf8NoBom)

    return [PSCustomObject]@{
        Path = $path
        Home = $fixtureHome
        Bin = $bin
        Log = $log
        EnvironmentLog = $environmentLog
        Harness = $harness
        LocalPixi = Join-Path $fixtureHome ".local\bin\pixi.exe"
    }
}

function Invoke-PixiLibrary {
    param(
        [Parameter(Mandatory = $true)]$Fixture,
        [string]$Architecture = "X64",
        [int]$StagedExitCode = 0,
        [string]$PixiHome = "sentinel-pixi-home"
    )

    $environmentNames = @(
        "Path",
        "PIXI_HOME",
        "PIXI_TEST_APP_SOURCE",
        "PIXI_TEST_ENVIRONMENT_LOG",
        "PIXI_TEST_HOME",
        "PIXI_TEST_LOG",
        "PIXI_TEST_STAGED_EXIT_CODE"
    )
    $previous = @{}
    foreach ($name in $environmentNames) {
        $previous[$name] = [System.Environment]::GetEnvironmentVariable($name, "Process")
    }

    try {
        $powerShellBin = Split-Path $powerShellCommand.Source -Parent
        $env:Path = @($Fixture.Bin, $powerShellBin, "$env:SystemRoot\System32") -join ";"
        $env:PIXI_HOME = $PixiHome
        $env:PIXI_TEST_APP_SOURCE = $fixtureApplication
        $env:PIXI_TEST_ENVIRONMENT_LOG = $Fixture.EnvironmentLog
        $env:PIXI_TEST_HOME = $Fixture.Home
        $env:PIXI_TEST_LOG = $Fixture.Log
        $env:PIXI_TEST_STAGED_EXIT_CODE = $StagedExitCode.ToString()

        $arguments = @(
            "-NoLogo",
            "-NoProfile",
            "-NonInteractive",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            $Fixture.Harness,
            "-LibraryPath",
            $pixiLibrary,
            "-Architecture",
            $Architecture
        )
        Push-Location ([System.IO.Path]::GetTempPath())
        $previousErrorActionPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = "Continue"
            $output = & $powerShellCommand.Source @arguments 2>&1
            $exitCode = $LASTEXITCODE
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
            Pop-Location
        }

        return [PSCustomObject]@{
            ExitCode = $exitCode
            Output = (($output | Out-String).Trim())
        }
    }
    finally {
        foreach ($name in $environmentNames) {
            [System.Environment]::SetEnvironmentVariable($name, $previous[$name], "Process")
        }
    }
}

function Test-PixiAssetMapping {
    . $pixiLibrary

    Assert-Equal `
        "pixi-x86_64-pc-windows-msvc.zip" `
        (Get-DotfilesPixiAsset -Architecture "X64") `
        "Windows x64 Pixi asset mismatch"
    Assert-Equal `
        "pixi-aarch64-pc-windows-msvc.zip" `
        (Get-DotfilesPixiAsset -Architecture "Arm64") `
        "Windows Arm64 Pixi asset mismatch"
}

function Test-ValidPathPixiReturnsExactPathWithoutDownload {
    $fixture = New-PixiFixture
    $pathPixi = Join-Path $fixture.Bin "pixi.exe"
    Install-TestApplication -Destination $pathPixi -Label "path-valid" -ExitCode 0

    $result = Invoke-PixiLibrary -Fixture $fixture
    $log = Read-TestFile $fixture.Log

    Assert-Equal 0 $result.ExitCode "valid PATH Pixi should succeed"
    Assert-Equal $pathPixi $result.Output "valid PATH Pixi did not return its exact path"
    Assert-Contains $log "path-valid --version" "valid PATH Pixi was not proven"
    Assert-NotContains $log "download " "downloader ran for a valid PATH Pixi"
}

function Test-BrokenPathPixiFallsBackToValidLocalPixi {
    $fixture = New-PixiFixture
    $pathPixi = Join-Path $fixture.Bin "pixi.exe"
    Install-TestApplication -Destination $pathPixi -Label "path-broken" -ExitCode 9
    Install-TestApplication -Destination $fixture.LocalPixi -Label "local-valid" -ExitCode 0

    $result = Invoke-PixiLibrary -Fixture $fixture
    $log = Read-TestFile $fixture.Log

    Assert-Equal 0 $result.ExitCode "valid local Pixi should follow a broken PATH Pixi"
    Assert-Equal $fixture.LocalPixi $result.Output "local Pixi did not return its exact path"
    Assert-Contains $log "path-broken --version" "broken PATH Pixi was not checked"
    Assert-Contains $log "local-valid --version" "valid local Pixi was not proven"
    Assert-NotContains $log "download " "downloader ran despite a valid local Pixi"
}

function Test-PixiInstallUsesLatestArchiveAndPreservesPixiHome {
    $fixture = New-PixiFixture

    $result = Invoke-PixiLibrary -Fixture $fixture -PixiHome "custom-pixi-home"
    $log = Read-TestFile $fixture.Log

    Assert-Equal 0 $result.ExitCode "fresh Pixi installation should succeed"
    Assert-Equal $fixture.LocalPixi $result.Output "installed Pixi did not return its exact path"
    Assert-Contains `
        $log `
        "download https://github.com/prefix-dev/pixi/releases/latest/download/pixi-x86_64-pc-windows-msvc.zip" `
        "Pixi did not use the latest x64 archive"
    Assert-Contains $log "staged --version" "staged Pixi was not proven"
    Assert-Contains $log "final --version" "installed Pixi was not reproven"
    Assert-Equal "custom-pixi-home" (Read-TestFile $fixture.EnvironmentLog) "Pixi installation changed PIXI_HOME"
}

function Test-UnsupportedArchitectureFailsBeforeDownload {
    $fixture = New-PixiFixture

    $result = Invoke-PixiLibrary -Fixture $fixture -Architecture "X86"
    $log = Read-TestFile $fixture.Log

    if ($result.ExitCode -eq 0) {
        Fail "unsupported Windows architecture succeeded"
    }
    Assert-NotContains $log "download " "unsupported architecture reached downloader"
}

function Test-FailedStageProbePreservesExistingTarget {
    $fixture = New-PixiFixture
    $targetBytes = [byte[]](0, 1, 2, 3)
    New-Item -ItemType Directory -Path (Split-Path $fixture.LocalPixi -Parent) -Force | Out-Null
    [System.IO.File]::WriteAllBytes($fixture.LocalPixi, $targetBytes)

    $result = Invoke-PixiLibrary -Fixture $fixture -StagedExitCode 12
    $log = Read-TestFile $fixture.Log

    if ($result.ExitCode -eq 0) {
        Fail "failed staged Pixi probe succeeded"
    }
    Assert-Contains $log "staged --version" "staged Pixi was not probed"
    Assert-NotContains $log "final --version" "failed staged Pixi replaced the target"
    Assert-Equal `
        ([System.Convert]::ToBase64String($targetBytes)) `
        ([System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($fixture.LocalPixi))) `
        "failed staged Pixi probe changed the existing target"
}

New-Item -ItemType Directory -Path $suiteRoot -Force | Out-Null
try {
    $applicationSource = @'
using System;
using System.IO;
using System.Reflection;

public static class PixiFixtureApplication
{
    public static int Main(string[] args)
    {
        string executable = Assembly.GetExecutingAssembly().Location;
        string labelPath = executable + ".label";
        string exitCodePath = executable + ".exit-code";
        string label = File.Exists(labelPath) ? File.ReadAllText(labelPath) : "final";
        int exitCode = File.Exists(exitCodePath) ? Int32.Parse(File.ReadAllText(exitCodePath)) : 0;
        string log = Environment.GetEnvironmentVariable("PIXI_TEST_LOG");
        File.AppendAllText(log, label + " " + String.Join(" ", args) + Environment.NewLine);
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

    Test-PixiAssetMapping
    Test-ValidPathPixiReturnsExactPathWithoutDownload
    Test-BrokenPathPixiFallsBackToValidLocalPixi
    Test-PixiInstallUsesLatestArchiveAndPreservesPixiHome
    Test-UnsupportedArchitectureFailsBeforeDownload
    Test-FailedStageProbePreservesExistingTarget
}
finally {
    Remove-Item -Path $suiteRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "Core Pixi PowerShell tests passed"
