$ErrorActionPreference = "Stop"

$rootDir = Split-Path $PSScriptRoot -Parent
$uvLibrary = Join-Path $rootDir "core\uv.ps1"
$powerShellCommand = Get-Command powershell -CommandType Application -ErrorAction Stop
$suiteRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("dotfiles-uv-test-" + [System.Guid]::NewGuid())
$fixtureApplication = Join-Path $suiteRoot "fixture-uv.exe"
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
        [Parameter(Mandatory = $true)]
        [string]$destination,
        [Parameter(Mandatory = $true)]
        [string]$label,
        [Parameter(Mandatory = $true)]
        [int]$exitCode
    )

    $parent = Split-Path $destination -Parent
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    Copy-Item -Path $fixtureApplication -Destination $destination -Force
    [System.IO.File]::WriteAllText("$destination.label", $label, $utf8NoBom)
    [System.IO.File]::WriteAllText("$destination.exit-code", $exitCode.ToString(), $utf8NoBom)
}

function Install-UnlaunchableApplication([string]$destination) {
    $parent = Split-Path $destination -Parent
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    [System.IO.File]::WriteAllBytes($destination, [byte[]](0, 1, 2, 3))
}

function New-UvFixture {
    $path = Join-Path $suiteRoot ([System.Guid]::NewGuid().ToString())
    $fixtureHome = Join-Path $path "home"
    $bin = Join-Path $path "bin"
    $log = Join-Path $path "deploy.log"
    $environmentLog = Join-Path $path "environment.log"
    $installer = Join-Path $path "installer.ps1"
    $harness = Join-Path $path "harness.ps1"
    New-Item -ItemType Directory -Path $fixtureHome, $bin -Force | Out-Null
    [System.IO.File]::WriteAllText($log, "", $utf8NoBom)

    $installerSource = @'
$ErrorActionPreference = "Stop"
$target = Join-Path $env:UV_INSTALL_DIR "uv.exe"
New-Item -ItemType Directory -Path $env:UV_INSTALL_DIR -Force | Out-Null
Copy-Item -Path $env:UV_TEST_APP_SOURCE -Destination $target -Force
[System.IO.File]::WriteAllText("$target.label", "installed")
[System.IO.File]::WriteAllText("$target.exit-code", $env:UV_TEST_INSTALLED_EXIT_CODE)
[System.IO.File]::AppendAllText(
    $env:UV_TEST_LOG,
    "installer exit $($env:UV_TEST_INSTALLER_EXIT_CODE)" + [System.Environment]::NewLine
)
exit ([int]$env:UV_TEST_INSTALLER_EXIT_CODE)
'@
    [System.IO.File]::WriteAllText($installer, $installerSource, $utf8NoBom)

    $harnessSource = @'
param(
    [Parameter(Mandatory = $true)]
    [string]$LibraryPath
)

$ErrorActionPreference = "Stop"

function Invoke-WebRequest {
    param(
        [switch]$UseBasicParsing,
        [string]$Uri,
        [string]$OutFile
    )

    Copy-Item -Path $env:UV_TEST_INSTALLER_SOURCE -Destination $OutFile -Force
    Write-Output "downloader-noise"
}

Set-Variable -Name HOME -Value $env:UV_TEST_HOME -Scope Global -Force

if ($env:UV_TEST_DEFINE_FUNCTION -eq "1") {
    Set-Item -Path Function:\uv -Value {
        [System.IO.File]::AppendAllText(
            $env:UV_TEST_LOG,
            "function-uv invoked" + [System.Environment]::NewLine
        )
    }
}

$status = 0
try {
    . $LibraryPath
    $localBin = Join-Path $HOME ".local\bin"
    Install-DotfilesUv -LocalBin $localBin | Write-Output
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    $status = 1
}
finally {
    [System.IO.File]::WriteAllText(
        $env:UV_TEST_ENVIRONMENT_LOG,
        "$($env:UV_INSTALL_DIR)|$($env:UV_NO_MODIFY_PATH)"
    )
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
        Installer = $installer
        Harness = $harness
        LocalUv = Join-Path $fixtureHome ".local\bin\uv.exe"
    }
}

function Invoke-UvLibrary {
    param(
        [Parameter(Mandatory = $true)]
        $fixture,
        [int]$installerExitCode = 0,
        [int]$installedExitCode = 0,
        [switch]$DefineUvFunction,
        [string]$initialInstallDir = "sentinel-install-dir",
        [string]$initialNoModifyPath = "sentinel-no-modify-path"
    )

    $environmentNames = @(
        "Path",
        "UV_INSTALL_DIR",
        "UV_NO_MODIFY_PATH",
        "UV_TEST_APP_SOURCE",
        "UV_TEST_DEFINE_FUNCTION",
        "UV_TEST_ENVIRONMENT_LOG",
        "UV_TEST_HOME",
        "UV_TEST_INSTALLED_EXIT_CODE",
        "UV_TEST_INSTALLER_EXIT_CODE",
        "UV_TEST_INSTALLER_SOURCE",
        "UV_TEST_LOG"
    )
    $previous = @{}
    foreach ($name in $environmentNames) {
        $previous[$name] = [System.Environment]::GetEnvironmentVariable($name, "Process")
    }

    try {
        $powerShellBin = Split-Path $powerShellCommand.Source -Parent
        $env:Path = @($fixture.Bin, $powerShellBin, "$env:SystemRoot\System32") -join ";"
        $env:UV_INSTALL_DIR = $initialInstallDir
        $env:UV_NO_MODIFY_PATH = $initialNoModifyPath
        $env:UV_TEST_APP_SOURCE = $fixtureApplication
        $env:UV_TEST_DEFINE_FUNCTION = if ($DefineUvFunction) { "1" } else { "0" }
        $env:UV_TEST_ENVIRONMENT_LOG = $fixture.EnvironmentLog
        $env:UV_TEST_HOME = $fixture.Home
        $env:UV_TEST_INSTALLED_EXIT_CODE = $installedExitCode.ToString()
        $env:UV_TEST_INSTALLER_EXIT_CODE = $installerExitCode.ToString()
        $env:UV_TEST_INSTALLER_SOURCE = $fixture.Installer
        $env:UV_TEST_LOG = $fixture.Log

        $arguments = @(
            "-NoLogo",
            "-NoProfile",
            "-NonInteractive",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            $fixture.Harness,
            "-LibraryPath",
            $uvLibrary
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

function Test-ValidUvFastExitInvokesVersion {
    $fixture = New-UvFixture
    $pathUv = Join-Path $fixture.Bin "uv.exe"
    Install-TestApplication -Destination $pathUv -Label "path-valid" -ExitCode 0

    $result = Invoke-UvLibrary -Fixture $fixture
    $log = Read-TestFile $fixture.Log

    Assert-Equal 0 $result.ExitCode "valid PATH uv should succeed"
    Assert-Contains $log "path-valid --version" "valid PATH uv was not proven"
    Assert-NotContains $log "installer exit" "installer ran for a valid PATH uv"
}

function Test-BrokenPathUvCanBeRepairedByInstaller {
    $fixture = New-UvFixture
    $pathUv = Join-Path $fixture.Bin "uv.exe"
    Install-TestApplication -Destination $pathUv -Label "path-broken" -ExitCode 9

    $result = Invoke-UvLibrary -Fixture $fixture
    $log = Read-TestFile $fixture.Log

    Assert-Equal 0 $result.ExitCode "broken PATH uv should be repaired"
    Assert-Equal $fixture.LocalUv $result.Output "installed uv did not return only its exact path"
    Assert-Contains $log "path-broken --version" "broken PATH uv was not checked"
    Assert-Contains $log "installer exit 0" "installer did not run after the broken PATH uv"
    Assert-Contains $log "installed --version" "installed local uv was not proven"
    Assert-NotContains $result.Output "uv already installed: $pathUv" "broken PATH uv triggered fast success"
    $environment = Read-TestFile $fixture.EnvironmentLog
    Assert-Equal "sentinel-install-dir|sentinel-no-modify-path" $environment "installer environment leaked from deploy.ps1"
}

function Test-BrokenPathUvFallsBackToValidLocalUv {
    $fixture = New-UvFixture
    $pathUv = Join-Path $fixture.Bin "uv.exe"
    Install-TestApplication -Destination $pathUv -Label "path-broken" -ExitCode 5
    Install-TestApplication -Destination $fixture.LocalUv -Label "local-valid" -ExitCode 0

    $result = Invoke-UvLibrary -Fixture $fixture
    $log = Read-TestFile $fixture.Log

    Assert-Equal 0 $result.ExitCode "valid local uv should follow a broken PATH uv"
    Assert-Contains $log "path-broken --version" "broken PATH uv was not checked before local fallback"
    Assert-Contains $log "local-valid --version" "valid local uv was not proven"
    Assert-NotContains $log "installer exit" "installer ran despite a valid local uv"
}

function Test-NonzeroInstallerFailsBeforeArtifactProbe {
    $fixture = New-UvFixture

    $result = Invoke-UvLibrary -Fixture $fixture -InstallerExitCode 7
    $log = Read-TestFile $fixture.Log

    if ($result.ExitCode -eq 0) {
        Fail "installer exit 7 was reported as deployment success"
    }
    Assert-Contains $log "installer exit 7" "nonzero installer fixture did not run"
    Assert-NotContains $log "installed --version" "artifact was probed after installer failure"
}

function Test-NonApplicationUvDefinitionDoesNotSatisfyResolution {
    $fixture = New-UvFixture

    $result = Invoke-UvLibrary -Fixture $fixture -DefineUvFunction
    $log = Read-TestFile $fixture.Log

    Assert-Equal 0 $result.ExitCode "function-only uv should fall through to installation"
    Assert-NotContains $log "function-uv invoked" "non-Application uv function was invoked"
    Assert-Contains $log "installer exit 0" "function-only uv prevented installation"
    Assert-Contains $log "installed --version" "installed uv was not proven after ignoring function"
}

function Test-UnlaunchablePathUvFallsBackToInstaller {
    $fixture = New-UvFixture
    $pathUv = Join-Path $fixture.Bin "uv.exe"
    Install-UnlaunchableApplication -Destination $pathUv

    $result = Invoke-UvLibrary -Fixture $fixture
    $log = Read-TestFile $fixture.Log

    Assert-Equal 0 $result.ExitCode "unlaunchable PATH uv should fall through to installation"
    Assert-Contains $log "installer exit 0" "unlaunchable PATH uv prevented installation"
    Assert-Contains $log "installed --version" "installed uv was not proven after launch failure"
}

New-Item -ItemType Directory -Path $suiteRoot -Force | Out-Null
try {
    $applicationSource = @'
using System;
using System.IO;
using System.Reflection;

public static class UvFixtureApplication
{
    public static int Main(string[] args)
    {
        string executable = Assembly.GetExecutingAssembly().Location;
        string label = File.ReadAllText(executable + ".label");
        string log = Environment.GetEnvironmentVariable("UV_TEST_LOG");
        File.AppendAllText(log, label + " " + String.Join(" ", args) + Environment.NewLine);
        return Int32.Parse(File.ReadAllText(executable + ".exit-code"));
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

    Test-ValidUvFastExitInvokesVersion
    Test-BrokenPathUvCanBeRepairedByInstaller
    Test-BrokenPathUvFallsBackToValidLocalUv
    Test-NonzeroInstallerFailsBeforeArtifactProbe
    Test-NonApplicationUvDefinitionDoesNotSatisfyResolution
    Test-UnlaunchablePathUvFallsBackToInstaller
}
finally {
    Remove-Item -Path $suiteRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "Core uv PowerShell tests passed"
