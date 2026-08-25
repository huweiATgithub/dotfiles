$ErrorActionPreference = "Stop"

$rootDir = Split-Path $PSScriptRoot -Parent
$setupSource = Join-Path $rootDir "setup.ps1"
$powerShellCommand = Get-Command powershell -CommandType Application -ErrorAction Stop
$suiteRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("dotfiles-setup-test-" + [System.Guid]::NewGuid())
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

function New-SetupFixture {
    $path = Join-Path $suiteRoot ([System.Guid]::NewGuid().ToString())
    $fixtureHome = Join-Path $path "home"
    New-Item -ItemType Directory -Path $path, $fixtureHome -Force | Out-Null
    Copy-Item -Path $setupSource -Destination (Join-Path $path "setup.ps1")

    $fixture = [PSCustomObject]@{
        Path = $path
        Home = $fixtureHome
        Setup = Join-Path $path "setup.ps1"
        Log = Join-Path $path "deploy.log"
        PathLog = Join-Path $path "path.log"
        CorePathLog = Join-Path $path "core-path.log"
    }

    Add-LoggingDeployer -Fixture $fixture -Name "core"
    $environmentSource = @'
Set-Variable -Name HOME -Value $env:DOTFILES_TEST_HOME -Scope Global -Force
$dotfilesLocalBin = Join-Path $HOME ".local\bin"
if ([string]::IsNullOrEmpty($env:Path)) {
    $env:Path = $dotfilesLocalBin
} else {
    $env:Path = $dotfilesLocalBin + ";" + $env:Path
}
'@
    [System.IO.File]::WriteAllText((Join-Path $fixture.Path "core\env.ps1"), $environmentSource, $utf8NoBom)

    return $fixture
}

function Add-Deployer {
    param(
        [Parameter(Mandatory = $true)]
        $fixture,
        [Parameter(Mandatory = $true)]
        [string]$name,
        [Parameter(Mandatory = $true)]
        [string]$source
    )

    $directory = Join-Path $fixture.Path $name
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
    $contextPrologue = @'
param([switch]$DotfilesSetupChild)
if (-not $DotfilesSetupChild) { exit 97 }
'@
    $guardedSource = $contextPrologue + [System.Environment]::NewLine + $source
    [System.IO.File]::WriteAllText((Join-Path $directory "deploy.ps1"), $guardedSource, $utf8NoBom)
}

function Add-LoggingDeployer($fixture, [string]$name) {
    $source = @'
[System.IO.File]::AppendAllText(
    $env:DEPLOY_LOG,
    "{0}" + [System.Environment]::NewLine
)
'@ -f $name
    Add-Deployer -Fixture $fixture -Name $name -Source $source
}

function Add-PathLoggingDeployer($fixture, [string]$name, [string]$pathLogVariable) {
    $source = @'
[System.IO.File]::AppendAllText(
    $env:DEPLOY_LOG,
    "{0}" + [System.Environment]::NewLine
)
[System.IO.File]::WriteAllText(
    [System.Environment]::GetEnvironmentVariable("{1}", "Process"),
    $env:Path
)
'@ -f $name, $pathLogVariable
    Add-Deployer -Fixture $fixture -Name $name -Source $source
}

function Invoke-SetupFixture {
    param(
        [Parameter(Mandatory = $true)]
        $fixture,
        [string[]]$targets = @()
    )

    $environment = @{
        DEPLOY_LOG = $fixture.Log
        DOTFILES_TEST_HOME = $fixture.Home
        PATH_LOG = $fixture.PathLog
        CORE_PATH_LOG = $fixture.CorePathLog
    }
    $previous = @{}
    foreach ($name in $environment.Keys) {
        $previous[$name] = [System.Environment]::GetEnvironmentVariable($name, "Process")
    }
    try {
        foreach ($name in $environment.Keys) {
            [System.Environment]::SetEnvironmentVariable($name, $environment[$name], "Process")
        }
        $arguments = @(
            "-NoLogo",
            "-NoProfile",
            "-NonInteractive",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            $fixture.Setup
        ) + $targets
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
        foreach ($name in $environment.Keys) {
            [System.Environment]::SetEnvironmentVariable($name, $previous[$name], "Process")
        }
    }
}

function Read-DeployLog($fixture) {
    if (-not [System.IO.File]::Exists($fixture.Log)) {
        Fail "expected deploy log: $($fixture.Log)"
    }
    return ([System.IO.File]::ReadAllLines($fixture.Log) -join [System.Environment]::NewLine)
}

function Test-CoreTargetRunsOnceBeforeSelectedTargets {
    $fixture = New-SetupFixture
    Add-LoggingDeployer -Fixture $fixture -Name "vim"
    Add-LoggingDeployer -Fixture $fixture -Name "agents"

    $result = Invoke-SetupFixture -Fixture $fixture -Targets @("core", "vim", "agents", "vim", "core")
    $log = Read-DeployLog $fixture
    $expected = @("core", "vim", "agents") -join [System.Environment]::NewLine

    Assert-Equal 0 $result.ExitCode "ordered setup fixture should succeed"
    Assert-Equal $expected $log "core-first ordering or deduplication changed"
}

function Test-CoreEnvironmentIsActiveForSelectedTarget {
    $fixture = New-SetupFixture
    Add-PathLoggingDeployer -Fixture $fixture -Name "agents" -PathLogVariable "PATH_LOG"

    $result = Invoke-SetupFixture -Fixture $fixture -Targets @("agents")
    $log = Read-DeployLog $fixture
    $expected = @("core", "agents") -join [System.Environment]::NewLine
    $localBin = Join-Path $fixture.Home ".local\bin"
    $selectedFirstPathEntry = @([System.IO.File]::ReadAllText($fixture.PathLog) -split ";")[0]

    Assert-Equal 0 $result.ExitCode "PATH setup fixture should succeed"
    Assert-Equal $expected $log "PATH setup ordering changed"
    Assert-Equal $localBin $selectedFirstPathEntry "core environment was not active for selected target"
}

function Test-HandledNativeFailureDoesNotLeakIntoSetupStatus {
    $fixture = New-SetupFixture
    $handledSource = @'
& $env:ComSpec /d /c "exit 7"
$handledExitCode = $LASTEXITCODE
[System.IO.File]::AppendAllText(
    $env:DEPLOY_LOG,
    "handled:$handledExitCode" + [System.Environment]::NewLine
)
'@
    Add-Deployer -Fixture $fixture -Name "handled" -Source $handledSource

    $result = Invoke-SetupFixture -Fixture $fixture -Targets @("handled")
    $log = Read-DeployLog $fixture
    $expected = @("core", "handled:7") -join [System.Environment]::NewLine

    Assert-Equal 0 $result.ExitCode "handled native exit 7 should not fail setup"
    Assert-Equal $expected $log "handled deployer did not complete after native exit 7"
}

function Test-ExplicitChildFailureStopsLaterTargets {
    $fixture = New-SetupFixture
    $failingSource = @'
[System.IO.File]::AppendAllText(
    $env:DEPLOY_LOG,
    "failing" + [System.Environment]::NewLine
)
exit 13
'@
    Add-Deployer -Fixture $fixture -Name "failing" -Source $failingSource
    Add-LoggingDeployer -Fixture $fixture -Name "later"

    $result = Invoke-SetupFixture -Fixture $fixture -Targets @("failing", "later")
    $log = Read-DeployLog $fixture
    $expected = @("core", "failing") -join [System.Environment]::NewLine

    if ($result.ExitCode -eq 0) {
        Fail "explicit child exit 13 was reported as setup success"
    }
    Assert-Contains $result.Output "Deployment failed for failing with exit code 13" "setup did not report the child exit code"
    Assert-Equal $expected $log "setup ran a later target after child failure"
    Assert-NotContains $log "later" "later target ran after child failure"
}

function Test-CoreFailureStopsSelectedTargets {
    $fixture = New-SetupFixture
    $failingCoreSource = @'
[System.IO.File]::WriteAllText($env:CORE_PATH_LOG, $env:Path)
[System.IO.File]::AppendAllText(
    $env:DEPLOY_LOG,
    "core" + [System.Environment]::NewLine
)
exit 31
'@
    Add-Deployer -Fixture $fixture -Name "core" -Source $failingCoreSource
    Add-LoggingDeployer -Fixture $fixture -Name "vim"

    $result = Invoke-SetupFixture -Fixture $fixture -Targets @("vim")
    $log = Read-DeployLog $fixture
    $localBin = Join-Path $fixture.Home ".local\bin"

    if ($result.ExitCode -eq 0) {
        Fail "core child exit 31 was reported as setup success"
    }
    if (-not [System.IO.File]::Exists($fixture.CorePathLog)) {
        Fail "failing core did not record its initial PATH"
    }
    Assert-NotContains ([System.IO.File]::ReadAllText($fixture.CorePathLog)) $localBin "core environment was active before the core child failed"
    Assert-Contains $result.Output "Deployment failed for core with exit code 31" "setup did not report the core child exit code"
    Assert-Equal "core" $log "setup ran a selected target after core failure"
    Assert-NotContains $log "vim" "selected target ran after core failure"
}

function Test-FullDeploymentRunsEveryTargetOnceWithCoreFirst {
    $fixture = New-SetupFixture
    Add-LoggingDeployer -Fixture $fixture -Name "vim"
    Add-LoggingDeployer -Fixture $fixture -Name "agents"

    $result = Invoke-SetupFixture -Fixture $fixture
    $lines = @([System.IO.File]::ReadAllLines($fixture.Log))

    Assert-Equal 0 $result.ExitCode "full setup fixture should succeed"
    Assert-Equal "core" $lines[0] "full setup did not start with core"
    foreach ($target in @("core", "vim", "agents")) {
        Assert-Equal 1 @($lines | Where-Object { $_ -eq $target }).Count "$target did not run exactly once"
    }
}

function Test-UnknownTargetFailsBeforeDeployment {
    $fixture = New-SetupFixture
    $result = Invoke-SetupFixture -Fixture $fixture -Targets @("missing")

    if ($result.ExitCode -eq 0) { Fail "unknown target succeeded" }
    Assert-Contains $result.Output "unknown config 'missing'" "unknown-target error was not explicit"
    if ([System.IO.File]::Exists($fixture.Log)) {
        Assert-Equal "" ([System.IO.File]::ReadAllText($fixture.Log)) "deployment started for an unknown target"
    }
}

function Test-CoreOwnedToolsAreRejectedBeforeDeployment {
    foreach ($target in @("uv", "pixi")) {
        $fixture = New-SetupFixture
        $result = Invoke-SetupFixture -Fixture $fixture -Targets @($target)

        if ($result.ExitCode -eq 0) { Fail "Core-owned tool target '$target' succeeded" }
        Assert-Contains $result.Output "unknown config '$target'" "Core-owned tool target '$target' did not report an unknown-target error"
        if ([System.IO.File]::Exists($fixture.Log)) {
            Assert-Equal "" ([System.IO.File]::ReadAllText($fixture.Log)) "deployment started for Core-owned tool target '$target'"
        }
    }
}

New-Item -ItemType Directory -Path $suiteRoot -Force | Out-Null
try {
    Test-CoreTargetRunsOnceBeforeSelectedTargets
    Test-CoreEnvironmentIsActiveForSelectedTarget
    Test-HandledNativeFailureDoesNotLeakIntoSetupStatus
    Test-ExplicitChildFailureStopsLaterTargets
    Test-CoreFailureStopsSelectedTargets
    Test-FullDeploymentRunsEveryTargetOnceWithCoreFirst
    Test-UnknownTargetFailsBeforeDeployment
    Test-CoreOwnedToolsAreRejectedBeforeDeployment
}
finally {
    Remove-Item -Path $suiteRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "setup PowerShell tests passed"
