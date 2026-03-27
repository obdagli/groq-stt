param(
    [switch]$PurgeConfig
)

$ErrorActionPreference = 'Stop'
$InstallRoot = Join-Path $env:LOCALAPPDATA 'groq-stt'
$InstallBin = Join-Path $InstallRoot 'bin'
$ConfigDir = Join-Path $env:APPDATA 'groq-stt'

if (Test-Path $InstallRoot) {
    Remove-Item -Recurse -Force $InstallRoot
}

$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if ($userPath) {
    $parts = $userPath.Split(';', [System.StringSplitOptions]::RemoveEmptyEntries) | Where-Object { $_ -ne $InstallBin }
    [Environment]::SetEnvironmentVariable('Path', ($parts -join ';'), 'User')
}

if ($PurgeConfig -and (Test-Path $ConfigDir)) {
    Remove-Item -Recurse -Force $ConfigDir
}

Write-Output "Removed groq-stt from $InstallRoot"
if ($PurgeConfig) {
    Write-Output "Removed config from $ConfigDir"
}
