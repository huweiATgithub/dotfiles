param(
    [ValidateSet("User", "Process")]
    [string]$EnvironmentTarget = "User"
)

$ErrorActionPreference = "Stop"

$dotfilesLocalBin = Join-Path $HOME ".local\bin"
New-Item -ItemType Directory -Path $dotfilesLocalBin -Force | Out-Null

. "$PSScriptRoot\env.ps1"

if ($EnvironmentTarget -eq "User") {
    $userPath = [System.Environment]::GetEnvironmentVariable("Path", "User")
    $refinedPath = Add-DotfilesLocalBinToPath -PathValue $userPath -LocalBin $dotfilesLocalBin
    [System.Environment]::SetEnvironmentVariable("Path", $refinedPath, "User")
}
