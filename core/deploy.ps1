param(
    [switch]$DotfilesSetupChild,
    [ValidateSet("User", "Process")]
    [string]$EnvironmentTarget = "User"
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path $PSScriptRoot -Parent
$setupScript = Join-Path $repoRoot "setup.ps1"
if (-not $DotfilesSetupChild) {
    [Console]::Error.WriteLine("Error: direct invocation of core\deploy.ps1 is unsupported. Run: & `"$setupScript`" core")
    exit 2
}

$dotfilesLocalBin = Join-Path $HOME ".local\bin"
New-Item -ItemType Directory -Path $dotfilesLocalBin -Force | Out-Null

. "$PSScriptRoot\env.ps1"

if ($EnvironmentTarget -eq "User") {
    $userPath = [System.Environment]::GetEnvironmentVariable("Path", "User")
    $refinedPath = Add-DotfilesLocalBinToPath -PathValue $userPath -LocalBin $dotfilesLocalBin
    [System.Environment]::SetEnvironmentVariable("Path", $refinedPath, "User")
}
