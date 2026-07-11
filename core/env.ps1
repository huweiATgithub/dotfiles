function Add-DotfilesLocalBinToPath {
    param(
        [AllowEmptyString()][string]$PathValue,
        [Parameter(Mandatory = $true)][string]$LocalBin
    )

    $key = $LocalBin.Trim().TrimEnd([char[]]"\/")
    $entries = if ([string]::IsNullOrEmpty($PathValue)) { @() } else { @($PathValue -split ";") }
    foreach ($entry in $entries) {
        if ([string]::Equals($entry.Trim().TrimEnd([char[]]"\/"), $key, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $PathValue
        }
    }
    if ($entries.Count -eq 0) { return $LocalBin }
    return $LocalBin + ";" + $PathValue
}

$dotfilesLocalBin = Join-Path $HOME ".local\bin"
$env:Path = Add-DotfilesLocalBinToPath -PathValue $env:Path -LocalBin $dotfilesLocalBin
