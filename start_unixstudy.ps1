
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$backend = Join-Path $root "backend"
$frontend = Join-Path $root "frontend"

$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$device = "SDE0220113002027"
$healthUrl = "http://127.0.0.1:8000/health"

Write-Host "`n===== UniXStudy Startup =====" -ForegroundColor Cyan

# 1. Check project files
if (!(Test-Path $backend) -or !(Test-Path $frontend)) {
    throw "Backend or frontend folder not found."
}

if (!(Test-Path $adb)) {
    throw "ADB not found: $adb"
}

# 2. Check Android device
Write-Host "`n[1/4] Checking Android phone..." -ForegroundColor Yellow

$deviceState = & $adb -s $device get-state 2>&1

if ($LASTEXITCODE -ne 0 -or $deviceState -notcontains "device") {
    throw "Android phone not connected or USB debugging not authorized."
}

Write-Host "Android phone connected!" -ForegroundColor Green

# 3. Check or start Backend
Write-Host "`n[2/4] Checking FastAPI Backend..." -ForegroundColor Yellow

function Test-Backend {
    try {
        $response = Invoke-RestMethod $healthUrl -TimeoutSec 2
        return $response.status -eq "ok"
    }
    catch {
        return $false
    }
}

if (!(Test-Backend)) {
    $python = Join-Path $backend ".venv\Scripts\python.exe"

    if (!(Test-Path $python)) {
        throw "Backend Python virtual environment not found."
    }

    Start-Process powershell.exe `
        -WorkingDirectory $backend `
        -ArgumentList @(
            "-NoExit",
            "-NoProfile",
            "-Command",
            "& '$python' -m uvicorn app.main:app --reload"
        )

    $ready = $false

    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Seconds 1

        if (Test-Backend) {
            $ready = $true
            break
        }
    }

    if (!$ready) {
        throw "Backend did not become ready. Check Backend window."
    }
}

Write-Host "Backend ready!" -ForegroundColor Green

# 4. Connect phone to Backend
Write-Host "`n[3/4] Setting up ADB Reverse..." -ForegroundColor Yellow

& $adb -s $device reverse tcp:8000 tcp:8000

if ($LASTEXITCODE -ne 0) {
    throw "ADB Reverse failed."
}

$reverseList = & $adb -s $device reverse --list

if (-not ($reverseList -match "tcp:8000 tcp:8000")) {
    throw "ADB Reverse verification failed."
}

Write-Host "ADB Reverse connected!" -ForegroundColor Green

# 5. Run Flutter
Write-Host "`n[4/4] Launching UniXStudy..." -ForegroundColor Yellow

Set-Location $frontend

flutter run -d $device
