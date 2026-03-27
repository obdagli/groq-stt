$ErrorActionPreference = 'Stop'

$ScriptVersion = '0.3.0'
$Model = 'whisper-large-v3'
$CommandName = 'groq-stt'
$DefaultConfigFile = Join-Path $env:APPDATA 'groq-stt\config.env'
$ConfigFile = if ($env:GROQ_STT_CONFIG_FILE) { $env:GROQ_STT_CONFIG_FILE } else { $DefaultConfigFile }
$StateDir = Join-Path $env:LOCALAPPDATA 'groq-stt\state'
$LogFile = Join-Path $StateDir 'groq-stt.log'
$PidFile = Join-Path $StateDir 'recording.pid'
$StartFile = Join-Path $StateDir 'recording.started'
$RawAudioFile = Join-Path $StateDir 'recording.raw'
$WaveAudioFile = Join-Path $StateDir 'recording.wav'

function Ensure-StateDir {
    New-Item -ItemType Directory -Force -Path $StateDir | Out-Null
}

function Get-LanguageMode {
    if ($env:GROQ_STT_LANGUAGE) { return $env:GROQ_STT_LANGUAGE }
    return 'auto'
}

function Write-Log {
    param([string]$Message)

    Ensure-StateDir
    Add-Content -Path $LogFile -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') | $Message"
}

function Get-ConfigValues {
    $values = @{}

    if (Test-Path $ConfigFile) {
        Get-Content $ConfigFile | ForEach-Object {
            if ($_ -match '^\s*#' -or $_ -notmatch '=') {
                return
            }

            $parts = $_.Split('=', 2)
            $values[$parts[0]] = $parts[1]
        }
    }

    return $values
}

function Resolve-ApiKey {
    if ($env:GROQ_API_KEY) {
        return $env:GROQ_API_KEY
    }

    $config = Get-ConfigValues
    if ($config.ContainsKey('GROQ_API_KEY') -and $config['GROQ_API_KEY']) {
        return $config['GROQ_API_KEY']
    }

    throw 'Set GROQ_API_KEY or run groq-stt --setup'
}

function Save-ApiKey {
    param([string]$ApiKey)

    $configDir = Split-Path -Parent $ConfigFile
    New-Item -ItemType Directory -Force -Path $configDir | Out-Null
    Set-Content -Path $ConfigFile -Value "GROQ_API_KEY=$ApiKey" -Encoding utf8
}

function Protect-ConfigFile {
    if (Test-Path $ConfigFile) {
        & icacls $ConfigFile /inheritance:r /grant:r "$env:USERNAME:(R,W)" | Out-Null
    }
}

function Setup-ApiKey {
    $secure = Read-Host -AsSecureString 'Enter your Groq API key (gsk_...)'
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)

    try {
        $apiKey = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    }
    finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }

    if ([string]::IsNullOrWhiteSpace($apiKey)) {
        throw 'No API key entered. Nothing changed.'
    }

    Save-ApiKey -ApiKey $apiKey
    Protect-ConfigFile
    Write-Output "Saved GROQ_API_KEY to $ConfigFile"
}

function Get-ClipboardMethod {
    if (Get-Command Set-Clipboard -ErrorAction SilentlyContinue) {
        return 'Set-Clipboard'
    }

    if (Get-Command clip.exe -ErrorAction SilentlyContinue) {
        return 'clip.exe'
    }

    return $null
}

function Copy-Transcript {
    param([string]$Text)

    if (Get-Command Set-Clipboard -ErrorAction SilentlyContinue) {
        Set-Clipboard -Value $Text
        return $true
    }

    if (Get-Command clip.exe -ErrorAction SilentlyContinue) {
        $Text | clip.exe
        return $true
    }

    return $false
}

function Test-Command {
    param([string]$Name)
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Get-RecordSource {
    if ($env:GROQ_STT_SOURCE) {
        if ($env:GROQ_STT_SOURCE -like 'audio=*') {
            return $env:GROQ_STT_SOURCE
        }

        return "audio=$($env:GROQ_STT_SOURCE)"
    }

    return 'audio=default'
}

function Build-LanguageArgs {
    $mode = Get-LanguageMode
    if ($mode -and $mode -notin @('auto', 'AUTO', 'detect', 'DETECT')) {
        return @('-F', "language=$mode")
    }

    return @()
}

function Invoke-PreflightCheck {
    Ensure-StateDir

    if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) {
        throw 'Windows support requires PowerShell on Windows.'
    }

    if (-not (Test-Command 'ffmpeg')) {
        throw 'Missing required command: ffmpeg'
    }

    $apiKey = Resolve-ApiKey
    $clipboard = Get-ClipboardMethod
    $source = Get-RecordSource
    $clipboardStatus = if ($clipboard) { $clipboard } else { 'missing' }

    Write-Output 'Dependencies: OK'
    Write-Output 'API key: configured'
    Write-Output 'Platform: windows'
    Write-Output "Config file: $ConfigFile"
    Write-Output "Model: $Model"
    Write-Output "Language mode: $(Get-LanguageMode)"
    Write-Output "Clipboard: $clipboardStatus"
    Write-Output "Recording source: $source"
    Write-Output 'Auto-typing: unsupported in Windows MVP'
}

function Start-Recording {
    Ensure-StateDir

    if (Test-Path $PidFile) {
        throw 'Recording already in progress.'
    }

    Remove-Item -Force -ErrorAction SilentlyContinue $RawAudioFile, $WaveAudioFile

    $source = Get-RecordSource
    $arguments = @(
        '-y'
        '-nostdin'
        '-loglevel', 'error'
        '-f', 'wasapi'
        '-i', $source
        '-ac', '1'
        '-ar', '16000'
        '-f', 's16le'
        $RawAudioFile
    )

    $process = Start-Process -FilePath 'ffmpeg' -ArgumentList $arguments -PassThru -WindowStyle Hidden
    Set-Content -Path $PidFile -Value $process.Id -Encoding utf8
    Set-Content -Path $StartFile -Value ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) -Encoding utf8
    Write-Log "status=start source=$source language_mode=$(Get-LanguageMode)"
    Write-Output 'Recording started.'
}

function Stop-Recording {
    Ensure-StateDir

    if (-not (Test-Path $PidFile)) {
        throw 'Recording is not in progress.'
    }

    $pid = [int](Get-Content $PidFile)
    $process = Get-CimInstance Win32_Process -Filter "ProcessId = $pid" -ErrorAction SilentlyContinue
    if ($process -and $process.Name -match '^ffmpeg(\.exe)?$') {
        Stop-Process -Id $pid -Force
    }
    elseif ($process) {
        throw 'Recording state points to a different process. Delete the stale state file and try again.'
    }

    Remove-Item -Force -ErrorAction SilentlyContinue $PidFile

    if (-not (Test-Path $RawAudioFile)) {
        throw 'Recording file was not created.'
    }

    & ffmpeg -y -f s16le -ar 16000 -ac 1 -i $RawAudioFile $WaveAudioFile | Out-Null

    if (-not (Test-Path $WaveAudioFile)) {
        throw 'Could not finalize recording.'
    }

    $apiKey = Resolve-ApiKey
    $languageArgs = Build-LanguageArgs

    Add-Type -AssemblyName System.Net.Http
    $client = [System.Net.Http.HttpClient]::new()
    $client.DefaultRequestHeaders.Authorization = [System.Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer', $apiKey)

    $content = [System.Net.Http.MultipartFormDataContent]::new()
    $fileStream = [System.IO.File]::OpenRead($WaveAudioFile)
    $fileContent = [System.Net.Http.StreamContent]::new($fileStream)
    $fileContent.Headers.ContentType = [System.Net.Http.Headers.MediaTypeHeaderValue]::Parse('audio/wav')
    $content.Add($fileContent, 'file', [System.IO.Path]::GetFileName($WaveAudioFile))
    $content.Add([System.Net.Http.StringContent]::new($Model), 'model')
    $content.Add([System.Net.Http.StringContent]::new('json'), 'response_format')

    $languageMode = Get-LanguageMode
    if ($languageMode -and $languageMode -notin @('auto', 'AUTO', 'detect', 'DETECT')) {
        $content.Add([System.Net.Http.StringContent]::new($languageMode), 'language')
    }

    try {
        $response = $client.PostAsync('https://api.groq.com/openai/v1/audio/transcriptions', $content).GetAwaiter().GetResult()
        $body = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
    }
    finally {
        $fileStream.Dispose()
        $content.Dispose()
        $client.Dispose()
    }

    if (-not $response.IsSuccessStatusCode) {
        Write-Log "status=http http=$([int]$response.StatusCode) response=$body"
        throw "Transcription failed: $body"
    }

    $json = $body | ConvertFrom-Json
    $transcript = [string]$json.text

    if ([string]::IsNullOrWhiteSpace($transcript)) {
        throw 'Could not transcribe the audio.'
    }

    if (Copy-Transcript -Text $transcript) {
        Write-Output $transcript
        Write-Output 'Transcript copied to clipboard.'
    }
    else {
        Write-Output $transcript
        Write-Output 'Clipboard helper unavailable. Transcript printed to stdout.'
    }

    Write-Log "status=transcribed language_mode=$(Get-LanguageMode)"
    Remove-Item -Force -ErrorAction SilentlyContinue $RawAudioFile, $WaveAudioFile, $StartFile
}

function Show-Help {
    @"
$CommandName - push-to-talk speech-to-text with Groq on Windows

Usage:
  $CommandName              Toggle recording/transcription
  $CommandName --setup      Interactively save GROQ_API_KEY to a local config file
  $CommandName --check      Verify dependencies and API key configuration
  $CommandName --help       Show this help
  $CommandName --version    Show script version
"@ | Write-Output
}

$arg1 = if ($args.Count -gt 0) { $args[0] } else { '' }

switch ($arg1) {
    '--help' { Show-Help; exit 0 }
    '-h' { Show-Help; exit 0 }
    '--setup' { Setup-ApiKey; exit 0 }
    '--check' { Invoke-PreflightCheck; exit 0 }
    '--version' { Write-Output "groq-stt.ps1 $ScriptVersion"; exit 0 }
    '' {
        Resolve-ApiKey | Out-Null
        if (Test-Path $PidFile) {
            Stop-Recording
        }
        else {
            Start-Recording
        }
        exit 0
    }
    default {
        Write-Error "Unknown option: $arg1"
        exit 1
    }
}
