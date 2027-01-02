$ErrorActionPreference = 'Stop'

# Resolve project root (parent directory of tool/)
$projectRoot = Split-Path -Parent $PSScriptRoot
Push-Location $projectRoot
try {
    $pubspecPath = Join-Path $projectRoot 'pubspec.yaml'
    if (-not (Test-Path $pubspecPath)) {
        throw "pubspec.yaml not found at $pubspecPath"
    }

    $versionLine = Select-String -Path $pubspecPath -Pattern '^version:\s*([^\s#]+)' | Select-Object -First 1
    if (-not $versionLine) {
        throw "Could not parse version from pubspec.yaml"
    }
    $rawVersion = $versionLine.Matches[0].Groups[1].Value.Trim()
    $version = ($rawVersion -split '\+')[0]

    Write-Host "Building WinX v$version (Windows Release)..."
    flutter build windows --release
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build windows --release failed with exit code $LASTEXITCODE"
    }

    $releaseDir = Join-Path $projectRoot 'build\windows\x64\runner\Release'
    $exePath = Join-Path $releaseDir 'WinX.exe'
    if (-not (Test-Path $exePath)) {
        throw "Expected executable not found: $exePath"
    }

    $distDir = Join-Path $projectRoot 'dist'
    New-Item -ItemType Directory -Path $distDir -Force | Out-Null

    $zipName = "WinX-v$version-windows-x64.zip"
    $zipPath = Join-Path $distDir $zipName
    if (Test-Path $zipPath) {
        Remove-Item -Path $zipPath -Force
    }

    Write-Host "Compressing $releaseDir\* -> $zipPath"
    Compress-Archive -Path (Join-Path $releaseDir '*') -DestinationPath $zipPath -Force

    $item = Get-Item $zipPath
    $sizeMb = [Math]::Round($item.Length / 1MB, 2)
    $hash = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash

    Write-Host ""
    Write-Host "Package created successfully!"
    Write-Host "  Path  : $zipPath"
    Write-Host "  Size  : $sizeMb MB ($($item.Length) bytes)"
    Write-Host "  SHA256: $hash"
} finally {
    Pop-Location
}
