param(
    [switch]$AllowSilentLogin,
    [string]$DartDefinesFile = "dart_defines.json"
)

$ErrorActionPreference = "Stop"

$ClientDir = Resolve-Path (Join-Path $PSScriptRoot "..")
Push-Location $ClientDir
try {
    if (-not (Test-Path $DartDefinesFile)) {
        Write-Error "Missing $DartDefinesFile in $ClientDir. Copy dart_defines.example.json and set production API_URL."
        exit 1
    }

    $defines = Get-Content $DartDefinesFile -Raw | ConvertFrom-Json
    $apiUrl = [string]$defines.API_URL
    if ([string]::IsNullOrWhiteSpace($apiUrl)) {
        Write-Error "API_URL is missing in $DartDefinesFile."
        exit 1
    }
    if ($apiUrl -match '^https?://(127\.0\.0\.1|localhost|0\.0\.0\.0)(:\d+)?(/|$)') {
        Write-Error "API_URL in $DartDefinesFile points to a loopback address ($apiUrl). Release builds must use the production server URL."
        exit 1
    }

    $hasSilentCreds = (-not [string]::IsNullOrWhiteSpace([string]$defines.LOCAL_EMAIL)) -or (-not [string]::IsNullOrWhiteSpace([string]$defines.LOCAL_PASSWORD))
    if ($hasSilentCreds) {
        Write-Warning "LOCAL_EMAIL / LOCAL_PASSWORD are set in $DartDefinesFile. Web release builds bake --dart-define values into the public JS bundle!"
        if (-not $AllowSilentLogin) {
            Write-Error "Refusing to build web release with silent-login credentials. Remove LOCAL_EMAIL/LOCAL_PASSWORD or pass -AllowSilentLogin."
            exit 1
        }
    }

    Write-Host "Building Flutter Web (release)..."
    flutter build web --release --dart-define-from-file="$DartDefinesFile"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Write-Host "Web release built in: $(Join-Path $ClientDir 'build\web')"
} finally {
    Pop-Location
}
