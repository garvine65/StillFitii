# StillFiti App and Server Runner Script

# 1. Start the Node.js backend server in a separate window
Write-Host "Starting Sage AI Coach Server..." -ForegroundColor Green
Start-Process node -ArgumentList "server.js" -WorkingDirectory $PSScriptRoot

# 2. Reverse port 3001 for physical phone USB debugging
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
if (Test-Path $adb) {
    Write-Host "Configuring USB port forwarding (ADB reverse tcp:3001 tcp:3001)..." -ForegroundColor Cyan
    & $adb reverse tcp:3001 tcp:3001
}

# 3. Navigate to mobile and start the Flutter app
Write-Host "Launching Flutter Mobile App..." -ForegroundColor Green
$mobilePath = Join-Path $PSScriptRoot "mobile"
Set-Location $mobilePath
flutter run --device-user 0
