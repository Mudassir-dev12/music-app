param(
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

    $hasForbiddenCreds = (
        (-not [string]::IsNullOrWhiteSpace([string]$defines.LOCAL_EMAIL)) -or
        (-not [string]::IsNullOrWhiteSpace([string]$defines.LOCAL_PASSWORD)) -or
        (-not [string]::IsNullOrWhiteSpace([string]$defines.DEV_LOGIN_EMAIL)) -or
        (-not [string]::IsNullOrWhiteSpace([string]$defines.DEV_LOGIN_PASSWORD)) -or
        ($null -ne $defines.ALLOW_SILENT_LOGIN_IN_RELEASE)
    )
    if ($hasForbiddenCreds) {
        Write-Error "Refusing to build web release with embedded credentials (LOCAL_* / DEV_LOGIN_* / ALLOW_SILENT_LOGIN_IN_RELEASE) in $DartDefinesFile."
        exit 1
    }

    Write-Host "Building Flutter Web (release)..."
    flutter build web --release --dart-define-from-file="$DartDefinesFile"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    & (Join-Path $PSScriptRoot "check_no_embedded_credentials.ps1")
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Write-Host "Web release built in: $(Join-Path $ClientDir 'build\web')"
} finally {
    Pop-Location
}
