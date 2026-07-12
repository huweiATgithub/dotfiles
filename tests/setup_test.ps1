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
        UvPathLog = Join-Path $path "uv-path.log"
        CorePathLog = Join-Path $path "core-path.log"
    }

    Add-LoggingDeployer -Fixture $fixture -Name "core"
    Add-PathLoggingDeployer -Fixture $fixture -Name "uv" -PathLogVariable "UV_PATH_LOG"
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
        UV_PATH_LOG = $fixture.UvPathLog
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

function Test-CoreTargetsRunOnceBeforeSelectedTargets {
    $fixture = New-SetupFixture
    Add-LoggingDeployer -Fixture $fixture -Name "vim"
    Add-LoggingDeployer -Fixture $fixture -Name "agents"

    $result = Invoke-SetupFixture -Fixture $fixture -Targets @("core", "uv", "vim", "agents", "vim")
    $log = Read-DeployLog $fixture
    $expected = @("core", "uv", "vim", "agents") -join [System.Environment]::NewLine

    Assert-Equal 0 $result.ExitCode "ordered setup fixture should succeed"
    Assert-Equal $expected $log "core-first ordering or deduplication changed"
}

function Test-CoreEnvironmentIsActiveForUvAndSelectedTarget {
    $fixture = New-SetupFixture
    Add-PathLoggingDeployer -Fixture $fixture -Name "agents" -PathLogVariable "PATH_LOG"

    $result = Invoke-SetupFixture -Fixture $fixture -Targets @("agents")
    $log = Read-DeployLog $fixture
    $expected = @("core", "uv", "agents") -join [System.Environment]::NewLine
    $localBin = Join-Path $fixture.Home ".local\bin"
    $uvFirstPathEntry = @([System.IO.File]::ReadAllText($fixture.UvPathLog) -split ";")[0]
    $selectedFirstPathEntry = @([System.IO.File]::ReadAllText($fixture.PathLog) -split ";")[0]

    Assert-Equal 0 $result.ExitCode "PATH setup fixture should succeed"
    Assert-Equal $expected $log "PATH setup ordering changed"
    Assert-Equal $localBin $uvFirstPathEntry "core environment was not active for uv"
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
    $expected = @("core", "uv", "handled:7") -join [System.Environment]::NewLine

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
    $expected = @("core", "uv", "failing") -join [System.Environment]::NewLine

    if ($result.ExitCode -eq 0) {
        Fail "explicit child exit 13 was reported as setup success"
    }
    Assert-Contains $result.Output "Deployment failed for failing with exit code 13" "setup did not report the child exit code"
    Assert-Equal $expected $log "setup ran a later target after child failure"
    Assert-NotContains $log "later" "later target ran after child failure"
}

function Test-CoreFailureStopsUvAndSelectedTargets {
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
    Assert-Equal "core" $log "setup ran uv or a selected target after core failure"
    Assert-NotContains $log "uv" "uv ran after core failure"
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
    Assert-Equal "uv" $lines[1] "full setup did not run uv second"
    foreach ($target in @("core", "uv", "vim", "agents")) {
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

function Test-UvFailureStopsSelectedTargets {
    $fixture = New-SetupFixture
    $source = @'
[System.IO.File]::AppendAllText($env:DEPLOY_LOG, "uv" + [System.Environment]::NewLine)
exit 32
'@
    Add-Deployer -Fixture $fixture -Name "uv" -Source $source
    Add-LoggingDeployer -Fixture $fixture -Name "vim"

    $result = Invoke-SetupFixture -Fixture $fixture -Targets @("vim")
    $log = Read-DeployLog $fixture

    if ($result.ExitCode -eq 0) { Fail "uv child exit 32 was reported as success" }
    Assert-Contains $result.Output "Deployment failed for uv with exit code 32" "setup omitted the uv child exit code"
    Assert-Equal (@("core", "uv") -join [System.Environment]::NewLine) $log "selected target ran after uv failure"
}

New-Item -ItemType Directory -Path $suiteRoot -Force | Out-Null
try {
    Test-CoreTargetsRunOnceBeforeSelectedTargets
    Test-CoreEnvironmentIsActiveForUvAndSelectedTarget
    Test-HandledNativeFailureDoesNotLeakIntoSetupStatus
    Test-ExplicitChildFailureStopsLaterTargets
    Test-CoreFailureStopsUvAndSelectedTargets
    Test-FullDeploymentRunsEveryTargetOnceWithCoreFirst
    Test-UnknownTargetFailsBeforeDeployment
    Test-UvFailureStopsSelectedTargets
}
finally {
    Remove-Item -Path $suiteRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "setup PowerShell tests passed"
