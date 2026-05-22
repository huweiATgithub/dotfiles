$ErrorActionPreference = "Stop"
$TargetDir = "$HOME\.codex"
$Target = "$TargetDir\AGENTS.md"
$Source = "$PSScriptRoot\AGENTS.md"

if (-not (Test-Path $TargetDir)) {
    New-Item -ItemType Directory -Path $TargetDir | Out-Null
}

if (Test-Path $Target) {
    $sourceHash = (Get-FileHash $Source).Hash
    $targetHash = (Get-FileHash $Target).Hash
    if ($sourceHash -eq $targetHash) {
        Write-Host "AGENTS.md already up to date at $Target"
    } else {
        Write-Warning "$Target differs from $Source. Skipping to preserve local changes."
        Write-Host "Run 'Compare-Object (Get-Content `"$Source`") (Get-Content `"$Target`")' to inspect, or remove $Target to redeploy."
    }
} else {
    Copy-Item -Path $Source -Destination $Target
    Write-Host "Deployed AGENTS.md to $Target"
}
