$ErrorActionPreference = "Stop"

$rootDir = Split-Path $PSScriptRoot -Parent
$powerShellCommand = Get-Command powershell -CommandType Application -ErrorAction Stop
$suiteRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("dotfiles-agents-test-" + [guid]::NewGuid().ToString("N"))
$harness = Join-Path $suiteRoot "deploy-harness.ps1"
$utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false

function Fail([string]$message) {
    throw "FAIL: $message"
}

function Assert-SameFile([string]$expected, [string]$actual, [string]$message) {
    if (-not [System.IO.File]::Exists($actual)) {
        Fail "$message`: missing $actual"
    }
    $expectedBytes = [System.IO.File]::ReadAllBytes($expected)
    $actualBytes = [System.IO.File]::ReadAllBytes($actual)
    if ($expectedBytes.Length -ne $actualBytes.Length) {
        Fail "$message`: file lengths differ"
    }
    for ($index = 0; $index -lt $expectedBytes.Length; $index++) {
        if ($expectedBytes[$index] -ne $actualBytes[$index]) {
            Fail "$message`: files differ"
        }
    }
}

function Invoke-AgentsDeploy([string]$fixture) {
    $testHome = Join-Path $fixture "home"
    $arguments = @(
        "-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
        "-File", ('"{0}"' -f $harness),
        "-Deployer", ('"{0}"' -f (Join-Path $rootDir "agents\deploy.ps1")),
        "-TestHome", ('"{0}"' -f $testHome)
    )
    $process = Start-Process -FilePath $powerShellCommand.Source -ArgumentList ($arguments -join " ") -NoNewWindow -PassThru -Wait
    if ($process.ExitCode -ne 0) {
        Fail "agents deployer exited $($process.ExitCode)"
    }
}

function Test-CodexRuleExamplesAreRepositoryNeutral {
    $rule = Join-Path $rootDir "agents\codex\rules\gh-cli.rules"
    $content = [System.IO.File]::ReadAllText($rule)
    $repositoryMatches = [regex]::Matches($content, '--repo ([^ "\r\n]+)')
    if ($repositoryMatches.Count -eq 0) {
        Fail "generic Codex rule has no repository examples"
    }
    foreach ($repositoryMatch in $repositoryMatches) {
        $repository = $repositoryMatch.Groups[1].Value
        if ($repository -notin @("octo-org/example-repo", "someone/untrusted")) {
            Fail "generic Codex rule contains a non-neutral repository example: $repository"
        }
    }
}

function Test-AgentsDeploysRepoOwnedCodexRule {
    $fixture = Join-Path $suiteRoot "deploy"
    $testHome = Join-Path $fixture "home"
    New-Item -ItemType Directory -Path $testHome -Force | Out-Null

    Invoke-AgentsDeploy $fixture

    Assert-SameFile (Join-Path $rootDir "agents\AGENTS.md") (Join-Path $testHome ".codex\AGENTS.md") "global agent instructions were not deployed"
    Assert-SameFile (Join-Path $rootDir "agents\codex\rules\gh-cli.rules") (Join-Path $testHome ".codex\rules\gh-cli.rules") "Codex GitHub CLI rule was not deployed"
    $stub = [System.IO.File]::ReadAllText((Join-Path $testHome ".claude\CLAUDE.md")).Trim()
    if ($stub -ne "@~/.codex/AGENTS.md") {
        Fail "Claude import stub changed"
    }
}

function Test-AgentsDeployIsIdempotent {
    $fixture = Join-Path $suiteRoot "idempotent"
    $testHome = Join-Path $fixture "home"
    New-Item -ItemType Directory -Path $testHome -Force | Out-Null

    Invoke-AgentsDeploy $fixture
    Invoke-AgentsDeploy $fixture

    Assert-SameFile (Join-Path $rootDir "agents\codex\rules\gh-cli.rules") (Join-Path $testHome ".codex\rules\gh-cli.rules") "idempotent deployment changed the Codex rule"
    $backups = @(Get-ChildItem -Path $testHome -Filter "*.bak" -File -Recurse -ErrorAction SilentlyContinue)
    if ($backups.Count -ne 0) {
        Fail "idempotent deployment created a backup"
    }
}

function Test-AgentsDeployBacksUpUnknownCodexRule {
    $fixture = Join-Path $suiteRoot "backup"
    $testHome = Join-Path $fixture "home"
    $target = Join-Path $testHome ".codex\rules\gh-cli.rules"
    New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
    [System.IO.File]::WriteAllText($target, "locally managed rule`n", $utf8NoBom)

    Invoke-AgentsDeploy $fixture

    $backup = "$target.bak"
    if (-not [System.IO.File]::Exists($backup)) {
        Fail "unknown Codex rule was not backed up"
    }
    if ([System.IO.File]::ReadAllText($backup) -ne "locally managed rule`n") {
        Fail "Codex rule backup did not preserve unknown content"
    }
    Assert-SameFile (Join-Path $rootDir "agents\codex\rules\gh-cli.rules") $target "Codex rule was not deployed after backup"
}

$harnessSource = @'
param(
    [Parameter(Mandatory = $true)][string]$Deployer,
    [Parameter(Mandatory = $true)][string]$TestHome
)

$ErrorActionPreference = "Stop"
Set-Variable -Name HOME -Value $TestHome -Scope Global -Force
$env:USERPROFILE = $TestHome
$repoRoot = Split-Path (Split-Path $Deployer -Parent) -Parent
$env:GIT_CONFIG_COUNT = "1"
$env:GIT_CONFIG_KEY_0 = "safe.directory"
$env:GIT_CONFIG_VALUE_0 = $repoRoot.Replace('\', '/')
& $Deployer -DotfilesSetupChild
exit 0
'@

New-Item -ItemType Directory -Path $suiteRoot -Force | Out-Null
[System.IO.File]::WriteAllText($harness, $harnessSource, $utf8NoBom)
try {
    Test-CodexRuleExamplesAreRepositoryNeutral
    Test-AgentsDeploysRepoOwnedCodexRule
    Test-AgentsDeployIsIdempotent
    Test-AgentsDeployBacksUpUnknownCodexRule
}
finally {
    Remove-Item -Path $suiteRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "agents deployment PowerShell tests passed"
