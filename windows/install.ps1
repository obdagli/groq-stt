param(
    [switch]$SkipDeps,
    [switch]$SkipSetup,
    [string]$ApiKey
)

$ErrorActionPreference = 'Stop'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$InstallRoot = Join-Path $env:LOCALAPPDATA 'groq-stt'
$InstallBin = Join-Path $InstallRoot 'bin'
$ConfigDir = Join-Path $env:APPDATA 'groq-stt'
$ConfigFile = Join-Path $ConfigDir 'config.env'
$LauncherPath = Join-Path $InstallBin 'groq-stt.cmd'
$RuntimePath = Join-Path $InstallRoot 'groq-stt.ps1'
$ReadmePath = Join-Path $InstallRoot 'README.md'
$EnvExamplePath = Join-Path $InstallRoot 'groq-stt.env.example'

function Test-Command {
    param([string]$Name)
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Ensure-Ffmpeg {
    if (Test-Command 'ffmpeg') {
        return
    }

    if ($SkipDeps) {
        throw 'Missing required command: ffmpeg'
    }

    if (Test-Command 'winget') {
        winget install -e --id Gyan.FFmpeg
        return
    }

    if (Test-Command 'scoop') {
        scoop install ffmpeg
        return
    }

    if (Test-Command 'choco') {
        choco install ffmpeg -y
        return
    }

    throw 'Install ffmpeg manually, or use winget, scoop, or choco.'
}

function Protect-ConfigFile {
    if (Test-Path $ConfigFile) {
        & icacls $ConfigFile /inheritance:r /grant:r "$env:USERNAME:(R,W)" | Out-Null
    }
}

function Save-ApiKey {
    param([string]$Value)

    New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null
    Set-Content -Path $ConfigFile -Value "GROQ_API_KEY=$Value" -Encoding utf8
    Protect-ConfigFile
}

function Maybe-SetupApiKey {
    if ($ApiKey) {
        Save-ApiKey -Value $ApiKey
        return
    }

    if ($SkipSetup) {
        return
    }

    $entered = Read-Host -AsSecureString 'Enter your Groq API key now? Leave blank to skip'
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($entered)

    try {
        $apiKey = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    }
    finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }

    if (-not [string]::IsNullOrWhiteSpace($apiKey)) {
        Save-ApiKey -Value $apiKey
    }
}

function Ensure-UserPath {
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $parts = @()

    if ($userPath) {
        $parts = $userPath.Split(';', [System.StringSplitOptions]::RemoveEmptyEntries)
    }

    if ($parts -contains $InstallBin) {
        return
    }

    $newPath = if ($userPath) { "$userPath;$InstallBin" } else { $InstallBin }
    [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
}

Ensure-Ffmpeg
New-Item -ItemType Directory -Force -Path $InstallRoot, $InstallBin | Out-Null
Copy-Item -Force (Join-Path $ScriptDir 'groq-stt.ps1') $RuntimePath
Copy-Item -Force (Join-Path $ScriptDir 'README.md') $ReadmePath
Copy-Item -Force (Join-Path $ScriptDir 'groq-stt.env.example') $EnvExamplePath

@"
@echo off
powershell -ExecutionPolicy Bypass -File "%~dp0..\groq-stt.ps1" %*
"@ | Set-Content -Path $LauncherPath -Encoding ascii

Ensure-UserPath
Maybe-SetupApiKey

Write-Output "Installed groq-stt to $InstallRoot"
Write-Output "Launcher: $LauncherPath"
Write-Output "Config file: $ConfigFile"
Write-Output 'Reopen PowerShell if PATH or ffmpeg changed during install.'
