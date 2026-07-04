# Reliable Backend Launcher - runs pre-compiled binaries directly
# Make sure to run 'cargo build' first from the backend/ folder

$backendDir = Join-Path $PSScriptRoot "backend"
$targetDir  = Join-Path $backendDir "target\debug"

Write-Host "Checking for compiled binaries in $targetDir..." -ForegroundColor Cyan

# List of services to launch
$services = @(
    @{ Name = "Feed Handler";     Bin = "feed_handler.exe";    Color = "Yellow" },
    @{ Name = "Matching Engine";  Bin = "matching_engine.exe"; Color = "Green"  },
    @{ Name = "Risk Engine";      Bin = "risk_engine.exe";     Color = "Red"    },
    @{ Name = "Gateway API";      Bin = "gateway.exe";         Color = "Cyan"   }
)

foreach ($svc in $services) {
    $exePath = Join-Path $targetDir $svc.Bin

    if (-not (Test-Path $exePath)) {
        Write-Warning "Binary not found: $exePath  -- Run 'cargo build' first inside the backend/ folder."
        continue
    }

    Write-Host "Starting $($svc.Name)..." -ForegroundColor $svc.Color

    # Use -EncodedCommand to avoid escaping issues and ensure RUST_LOG is set
    $scriptBlock = @"
`$env:RUST_LOG = 'info'
`$host.ui.RawUI.WindowTitle = '$($svc.Name)'
Set-Location '$backendDir'
Write-Host '--- $($svc.Name.ToUpper()) ---' -ForegroundColor $($svc.Color)
& '$exePath'
Write-Host 'Service stopped. Press Enter to close...' -ForegroundColor Red
Read-Host
"@
    $bytes = [System.Text.Encoding]::Unicode.GetBytes($scriptBlock)
    $encoded = [Convert]::ToBase64String($bytes)

    Start-Process powershell -ArgumentList "-NoProfile", "-EncodedCommand", $encoded
}

Write-Host ""
Write-Host "All backend services launched in separate windows." -ForegroundColor Green
Write-Host "Logs will appear in each window. Gateway starts on port 8080." -ForegroundColor Yellow
