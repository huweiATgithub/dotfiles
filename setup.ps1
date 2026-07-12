$ErrorActionPreference = "Stop"

# Discover available configs (directories containing deploy.ps1)
$available = Get-ChildItem -Path "$PSScriptRoot\*\deploy.ps1" | ForEach-Object {
    $_.Directory.Name
}
$coreTargets = @("core", "uv")
$powerShellCommand = Get-Command powershell -CommandType Application -ErrorAction Stop

function Test-DeployTarget($name) {
    if (-not (Test-Path "$PSScriptRoot\$name\deploy.ps1")) {
        Write-Error "Error: unknown config '$name'. Available: $($available -join ', ')"
        exit 1
    }
}

function Add-DeployTarget($name) {
    if ($targets -notcontains $name) {
        $script:targets += $name
    }
}

foreach ($name in $coreTargets) {
    Test-DeployTarget $name
}

# Use args if provided, otherwise deploy all
if ($args.Count -gt 0) {
    $selected = $args
    foreach ($name in $selected) {
        Test-DeployTarget $name
    }
} else {
    $selected = $available
}

$targets = @()
foreach ($name in $coreTargets) {
    Add-DeployTarget $name
}
foreach ($name in $selected) {
    Add-DeployTarget $name
}

foreach ($name in $targets) {
    Write-Host "Deploying $name"
    $deployer = "$PSScriptRoot\$name\deploy.ps1"
    & $powerShellCommand.Source -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $deployer -DotfilesSetupChild
    $deployExitCode = $LASTEXITCODE
    if ($deployExitCode -ne 0) {
        throw "Deployment failed for $name with exit code $deployExitCode"
    }
    if ($name -eq "core") {
        . "$PSScriptRoot\core\env.ps1"
    }
}
