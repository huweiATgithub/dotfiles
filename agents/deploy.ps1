param([switch]$DotfilesSetupChild)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path $PSScriptRoot -Parent
$setupScript = Join-Path $repoRoot "setup.ps1"
if (-not $DotfilesSetupChild) {
    [Console]::Error.WriteLine("Error: direct invocation of agents\deploy.ps1 is unsupported. Run: & `"$setupScript`" agents")
    exit 2
}

$Source = "$PSScriptRoot\AGENTS.md"
$CodexGhRuleSource = "$PSScriptRoot\codex\rules\gh-cli.rules"

# Returns $true if the file's git blob hash exists as an object in the
# dotfiles repo, i.e. matches some version we have committed at any point.
function Test-HistoricalBlob {
    param([string]$Path)
    $blob = git hash-object $Path 2>$null
    if ($LASTEXITCODE -ne 0) { return $false }
    git -C $PSScriptRoot cat-file -e $blob 2>$null
    return ($LASTEXITCODE -eq 0)
}

function Deploy-File {
    param(
        [string]$SourcePath,
        [string]$TargetPath
    )

    $TargetDir = Split-Path -Parent $TargetPath
    if (-not (Test-Path $TargetDir)) {
        New-Item -ItemType Directory -Path $TargetDir | Out-Null
    }

    if (Test-Path $TargetPath) {
        $sourceHash = (Get-FileHash $SourcePath).Hash
        $targetHash = (Get-FileHash $TargetPath).Hash
        if ($sourceHash -eq $targetHash) {
            Write-Host "$TargetPath already up to date"
            return
        }
        if (Test-HistoricalBlob -Path $TargetPath) {
            Write-Host "Overwriting $TargetPath (matches an older committed version)"
        } else {
            Copy-Item -Path $TargetPath -Destination "$TargetPath.bak" -Force
            Write-Host "Backed up unknown content at $TargetPath to $TargetPath.bak"
        }
    }
    Copy-Item -Path $SourcePath -Destination $TargetPath -Force
    Write-Host "Deployed to $TargetPath"
}

# Codex reads its global guidelines from ~/.codex/AGENTS.md.
Deploy-File -SourcePath $Source -TargetPath "$HOME\.codex\AGENTS.md"

# Codex loads user command rules from ~/.codex/rules/ at startup.
Deploy-File -SourcePath $CodexGhRuleSource -TargetPath "$HOME\.codex\rules\gh-cli.rules"

# Claude Code reads ~/.claude/CLAUDE.md and supports @path imports,
# so point it at the canonical AGENTS.md instead of duplicating content.
$ClaudeStub = New-TemporaryFile
try {
    Set-Content -Path $ClaudeStub.FullName -Value "@~/.codex/AGENTS.md"
    Deploy-File -SourcePath $ClaudeStub.FullName -TargetPath "$HOME\.claude\CLAUDE.md"
} finally {
    Remove-Item -Path $ClaudeStub.FullName -ErrorAction SilentlyContinue
}
