param([switch]$DotfilesSetupChild)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path $PSScriptRoot -Parent
$setupScript = Join-Path $repoRoot "setup.ps1"
if (-not $DotfilesSetupChild) {
    [Console]::Error.WriteLine("Error: direct invocation of orca\deploy.ps1 is unsupported. Run: & `"$setupScript`" orca")
    exit 2
}

$source = Join-Path $PSScriptRoot "keybindings.json"
$directory = Join-Path $HOME ".orca"
$target = Join-Path $directory "keybindings.json"
$stage = Join-Path $directory ([System.IO.Path]::GetRandomFileName())
$utf8 = New-Object System.Text.UTF8Encoding -ArgumentList $false
[System.IO.Directory]::CreateDirectory($directory) | Out-Null
try {
    $existing = Test-Path -LiteralPath $target -PathType Leaf
    $files = @()
    if ($existing) { $files = @($target) }
    $encoding = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = $utf8
        $merged = '{"version":1}' | & jaq -se --arg platform win32 --slurpfile source $source -f "$PSScriptRoot\merge.jq" @files
        if ($LASTEXITCODE -ne 0) { throw "Cannot merge $target" }
    } finally {
        [Console]::OutputEncoding = $encoding
    }
    $content = ($merged -join "`n") + "`n"
    if (-not $existing -or $content -cne [System.IO.File]::ReadAllText($target)) {
        [System.IO.File]::WriteAllText($stage, $content, $utf8)
        if ($existing) {
            [System.IO.File]::Replace($stage, $target, "$target.bak.$([guid]::NewGuid())")
        } else {
            [System.IO.File]::Move($stage, $target)
        }
    }
} finally {
    [System.IO.File]::Delete($stage)
}
Write-Host "Deployed to $target"
