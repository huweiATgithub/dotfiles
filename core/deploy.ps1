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

$jaqScript = Join-Path $PSScriptRoot "jaq.ps1"
. $jaqScript
. "$PSScriptRoot\uv.ps1"
. "$PSScriptRoot\pixi.ps1"

$dotfilesLocalBin = Join-Path $HOME ".local\bin"
New-Item -ItemType Directory -Path $dotfilesLocalBin -Force | Out-Null

[string]$provenJaq = Install-DotfilesJaq -LocalBin $dotfilesLocalBin
[string]$provenUv = Install-DotfilesUv -LocalBin $dotfilesLocalBin
[string]$provenPixi = Install-DotfilesPixi -LocalBin $dotfilesLocalBin

if ($EnvironmentTarget -eq "User") {
    $userPath = [System.Environment]::GetEnvironmentVariable("Path", "User")
    $refinedPath = Add-DotfilesLocalBinToPath -PathValue $userPath -LocalBin $dotfilesLocalBin
    [System.Environment]::SetEnvironmentVariable("Path", $refinedPath, "User")
}

. "$PSScriptRoot\env.ps1"
