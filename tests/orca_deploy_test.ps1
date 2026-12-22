$ErrorActionPreference = "Stop"
$deployer = Join-Path (Split-Path $PSScriptRoot -Parent) "orca\deploy.ps1"
$originalHome = $HOME
$testHome = Join-Path ([System.IO.Path]::GetTempPath()) ("orca test " + [guid]::NewGuid())
$target = Join-Path $testHome ".orca\keybindings.json"

try {
    Set-Variable HOME -Value $testHome -Scope Global -Force
    & $deployer -DotfilesSetupChild
    $keys = [System.IO.File]::ReadAllText($target) | ConvertFrom-Json
    if ($keys.platforms.win32.'tab.rename'[0] -ne "Ctrl+Shift+Comma") { throw "Missing tab rename" }

    $keys.platforms.win32 | Add-Member -NotePropertyName "chat.find" -NotePropertyValue @("Ctrl+F")
    $keys | Add-Member -NotePropertyName "custom" -NotePropertyValue ([string][char]0x6c49)
    $keys.platforms.win32.'tab.rename' = @()
    [System.IO.File]::WriteAllText($target, ($keys | ConvertTo-Json -Depth 10))
    & $deployer -DotfilesSetupChild
    $content = [System.IO.File]::ReadAllText($target)
    $keys = $content | ConvertFrom-Json
    if ($keys.custom -ne [string][char]0x6c49 -or $keys.platforms.win32.'chat.find'[0] -ne "Ctrl+F" -or
        $keys.platforms.win32.'tab.rename'[0] -ne "Ctrl+Shift+Comma") { throw "Failed to merge settings" }

    & $deployer -DotfilesSetupChild
    if ($content -cne [System.IO.File]::ReadAllText($target)) { throw "Redeployment changed settings" }
    if (@(Get-ChildItem "$target.bak.*").Count -ne 1) { throw "Expected one backup" }

    [System.IO.File]::WriteAllText($target, "bad json")
    $failed = $false
    try { & $deployer -DotfilesSetupChild 2>$null } catch { $failed = $true }
    if (-not $failed -or [System.IO.File]::ReadAllText($target) -ne "bad json") { throw "Accepted invalid settings" }
    Write-Host "Windows Orca deployment tests passed"
} finally {
    Set-Variable HOME -Value $originalHome -Scope Global -Force
    if (Test-Path -LiteralPath $testHome) { Remove-Item -LiteralPath $testHome -Recurse -Force }
}
