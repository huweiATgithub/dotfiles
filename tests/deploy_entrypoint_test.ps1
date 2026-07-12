$ErrorActionPreference = "Stop"

$rootDir = Split-Path $PSScriptRoot -Parent
$powerShellCommand = Get-Command powershell -CommandType Application -ErrorAction Stop
$suiteRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("dotfiles entrypoint test-" + [guid]::NewGuid().ToString("N"))
$harness = Join-Path $suiteRoot "harness.ps1"
$utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false

function Fail([string]$message) {
    throw "FAIL: $message"
}

function Assert-Equal($expected, $actual, [string]$message) {
    if ($expected -ne $actual) {
        Fail "$message. Expected '$expected', got '$actual'"
    }
}

function Assert-ExactString([string]$expected, [string]$actual, [string]$message) {
    if (-not [string]::Equals($expected, $actual, [System.StringComparison]::Ordinal)) {
        Fail "$message. Expected '$expected', got '$actual'"
    }
}

$harnessSource = @'
param(
    [Parameter(Mandatory = $true)][string]$Deployer,
    [Parameter(Mandatory = $true)][string]$Component,
    [Parameter(Mandatory = $true)][string]$TestHome,
    [Parameter(Mandatory = $true)][string]$MutationLog,
    [switch]$FalseContext
)

$ErrorActionPreference = "Stop"
Set-Variable -Name HOME -Value $TestHome -Scope Global -Force
$env:USERPROFILE = $TestHome
$env:LOCALAPPDATA = Join-Path $TestHome "AppData\Local"
$env:Path = "$env:SystemRoot\System32;$env:SystemRoot"

function global:Write-DotfilesMutation([string]$name) {
    [System.IO.File]::AppendAllText($MutationLog, $name + [System.Environment]::NewLine)
    throw "mutation tripwire: $name"
}
function global:New-Item { Write-DotfilesMutation "New-Item" }
function global:Copy-Item { Write-DotfilesMutation "Copy-Item" }
function global:Invoke-WebRequest { Write-DotfilesMutation "Invoke-WebRequest" }
function global:Get-Command { Write-DotfilesMutation "Get-Command" }
function global:New-TemporaryFile { Write-DotfilesMutation "New-TemporaryFile" }
function global:Set-Content { Write-DotfilesMutation "Set-Content" }
function global:Set-Item { Write-DotfilesMutation "Set-Item" }
function global:git { Write-DotfilesMutation "git" }
function global:scoop { Write-DotfilesMutation "scoop" }

switch ($Component) {
    "core" {
        if ($FalseContext) { . $Deployer -DotfilesSetupChild:$false -EnvironmentTarget Process }
        else { . $Deployer -EnvironmentTarget Process }
    }
    "vim" {
        if ($FalseContext) { . $Deployer -DotfilesSetupChild:$false -EnvironmentTarget Process }
        else { . $Deployer -EnvironmentTarget Process }
    }
    default {
        if ($FalseContext) { . $Deployer -DotfilesSetupChild:$false }
        else { . $Deployer }
    }
}
exit $LASTEXITCODE
'@

New-Item -ItemType Directory -Path $suiteRoot -Force | Out-Null
[System.IO.File]::WriteAllText($harness, $harnessSource, $utf8NoBom)

try {
    $deployers = Get-ChildItem -Path "$rootDir\*\deploy.ps1"
    foreach ($deployer in $deployers) {
        $component = $deployer.Directory.Name
        foreach ($falseContext in @($false, $true)) {
            $caseName = if ($falseContext) { "false" } else { "missing" }
            $caseRoot = Join-Path $suiteRoot "$component-$caseName"
            $testHome = Join-Path $caseRoot "home"
            $mutationLog = Join-Path $caseRoot "mutations.log"
            $stdout = Join-Path $caseRoot "stdout.log"
            $stderr = Join-Path $caseRoot "stderr.log"
            New-Item -ItemType Directory -Path $testHome -Force | Out-Null
            [System.IO.File]::WriteAllText($mutationLog, "", $utf8NoBom)

            $arguments = @(
                "-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
                "-File", ('"{0}"' -f $harness),
                "-Deployer", ('"{0}"' -f $deployer.FullName),
                "-Component", ('"{0}"' -f $component),
                "-TestHome", ('"{0}"' -f $testHome),
                "-MutationLog", ('"{0}"' -f $mutationLog)
            )
            if ($falseContext) { $arguments += "-FalseContext" }

            $previousPreference = $ErrorActionPreference
            try {
                $ErrorActionPreference = "Continue"
                $process = Start-Process -FilePath $powerShellCommand.Source -ArgumentList ($arguments -join " ") -NoNewWindow -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru -Wait
                $exitCode = $process.ExitCode
            } finally {
                $ErrorActionPreference = $previousPreference
            }
            $stdoutText = [System.IO.File]::ReadAllText($stdout)
            $stderrText = [System.IO.File]::ReadAllText($stderr)
            $expected = "Error: direct invocation of $component\deploy.ps1 is unsupported. Run: & `"$(Join-Path $rootDir 'setup.ps1')`" $component"
            $expectedStderr = $expected + [Environment]::NewLine

            Assert-Equal 2 $exitCode "$component $caseName context returned the wrong status"
            Assert-Equal "" $stdoutText "$component $caseName context wrote to stdout"
            Assert-ExactString $expectedStderr $stderrText "$component $caseName context did not write exactly one expected stderr line"
            Assert-Equal "" ([System.IO.File]::ReadAllText($mutationLog)) "$component $caseName context reached a mutation tripwire"
            $homeEntries = @(Get-ChildItem -LiteralPath $testHome -Force -ErrorAction SilentlyContinue)
            Assert-Equal 0 $homeEntries.Count "$component $caseName context changed its temporary HOME"
        }
    }
} finally {
    Remove-Item -Path $suiteRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "Windows deployment entrypoint tests passed"
