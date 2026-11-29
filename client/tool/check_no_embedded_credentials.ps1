$ErrorActionPreference = 'Stop'

$RootDir = Split-Path -Parent $PSScriptRoot
$LibDir = Join-Path $RootDir 'lib'
$WebJs = Join-Path $RootDir 'build\web\main.dart.js'

$Forbidden = @(
  'ALLOW_SILENT_LOGIN_IN_RELEASE',
  'LOCAL_EMAIL',
  'LOCAL_PASSWORD',
  'LOCAL_INVITE_CODE',
  'service_role'
)

$LibMatches = Get-ChildItem -Path $LibDir -Recurse -Filter '*.dart' |
  Select-String -Pattern $Forbidden -SimpleMatch
if ($LibMatches) {
  Write-Error "FAIL: Forbidden credential/flag identifier found in lib/: $($LibMatches[0].Path):$($LibMatches[0].LineNumber)"
  exit 1
}

if (Test-Path $WebJs) {
  $Content = Get-Content -Path $WebJs -Raw
  foreach ($Ident in $Forbidden) {
    if ($Content.Contains($Ident)) {
      Write-Error "FAIL: Forbidden identifier '$Ident' found in $WebJs"
      exit 1
    }
  }
  if ($env:DEV_LOGIN_EMAIL -and $Content.Contains($env:DEV_LOGIN_EMAIL)) {
    Write-Error "FAIL: DEV_LOGIN_EMAIL leaked into $WebJs"
    exit 1
  }
  if ($env:DEV_LOGIN_PASSWORD -and $Content.Contains($env:DEV_LOGIN_PASSWORD)) {
    Write-Error "FAIL: DEV_LOGIN_PASSWORD leaked into $WebJs"
    exit 1
  }
}

Write-Host 'PASS: No embedded credentials or silent-login flags found.'
