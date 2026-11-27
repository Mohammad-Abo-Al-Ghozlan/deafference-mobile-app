# One-time setup on Windows (PowerShell), from the repository root:
#
#   powershell -ExecutionPolicy Bypass -File tool/setup.ps1
#
# Creates the Android and iOS projects if they are missing, applies the platform settings,
# then fixes, formats, analyzes and tests. Commit what it creates or changes.
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')

function Invoke-Step([string]$Name, [scriptblock]$Block) {
  Write-Host "==> $Name" -ForegroundColor Cyan
  & $Block
  if ($LASTEXITCODE -ne 0) { throw "$Name failed (exit $LASTEXITCODE)" }
}

if (-not (Test-Path 'android/app/build.gradle.kts') -and -not (Test-Path 'android/app/build.gradle')) {
  Invoke-Step 'flutter create (Android and iOS projects)' {
    flutter create --org com.deafference --project-name deafference_mobile --platforms android,ios .
  }
}
Invoke-Step 'Platform settings' { dart run tool/configure_platforms.dart }
Invoke-Step 'Dependencies' { flutter pub get }
Invoke-Step 'dart fix' { dart fix --apply }
Invoke-Step 'Format' { dart format lib test tool }
Invoke-Step 'Analyze' { flutter analyze }
Invoke-Step 'Tests' { flutter test }
Write-Host 'Setup done. Review git status, then commit.' -ForegroundColor Green
