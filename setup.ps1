# Discover available configs (directories containing deploy.ps1)
$available = Get-ChildItem -Path "$PSScriptRoot\*\deploy.ps1" | ForEach-Object {
    $_.Directory.Name
}

# Use args if provided, otherwise deploy all
if ($args.Count -gt 0) {
    $targets = $args
    foreach ($name in $targets) {
        if (-not (Test-Path "$PSScriptRoot\$name\deploy.ps1")) {
            Write-Error "Error: unknown config '$name'. Available: $($available -join ', ')"
            exit 1
        }
    }
} else {
    $targets = $available
}

foreach ($name in $targets) {
    Write-Host "Deploying $name"
    & "$PSScriptRoot\$name\deploy.ps1"
}
