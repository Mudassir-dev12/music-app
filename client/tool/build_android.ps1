param(
    [switch]$AppBundle,
    [switch]$AllowDebugSigning,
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
        Write-Error "Refusing to build Android release with embedded credentials (LOCAL_* / DEV_LOGIN_* / ALLOW_SILENT_LOGIN_IN_RELEASE) in $DartDefinesFile."
        exit 1
    }

    & (Join-Path $PSScriptRoot "check_no_embedded_credentials.ps1")
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    $keyProps = Join-Path $ClientDir "android\key.properties"
    if (-not (Test-Path $keyProps) -and -not $AllowDebugSigning) {
        Write-Error "Missing android/key.properties. Create it from docs/RELEASE.md or pass -AllowDebugSigning for local testing."
        exit 1
    }

    if ($AppBundle) {
        Write-Host "Building Android App Bundle (release)..."
        flutter build appbundle --release --dart-define-from-file="$DartDefinesFile"
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $aab = Join-Path $ClientDir "build\app\outputs\bundle\release\app-release.aab"
        if (Test-Path $aab) {
            $mb = [math]::Round((Get-Item $aab).Length / 1MB, 2)
            Write-Host "Built: $aab ($mb MB)"
        }
    } else {
        Write-Host "Building split-per-ABI Android APKs (release)..."
        flutter build apk --release --split-per-abi --dart-define-from-file="$DartDefinesFile"
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        Get-ChildItem (Join-Path $ClientDir "build\app\outputs\flutter-apk\*-release.apk") | ForEach-Object {
            $mb = [math]::Round($_.Length / 1MB, 2)
            Write-Host "Built: $($_.FullName) ($mb MB)"
        }
    }
} finally {
    Pop-Location
}
