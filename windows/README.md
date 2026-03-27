# groq-stt for Windows

Push-to-talk speech-to-text for Groq Whisper models on Windows.

The Windows implementation is PowerShell-native and separate from the Linux Bash implementation.

## Current Support

- Windows: supported with a dedicated PowerShell runtime
- Microphone capture: supported through `ffmpeg` using Windows audio input
- Groq transcription upload: supported
- Clipboard copy: supported with `Set-Clipboard` or `clip.exe`
- `--check`: supported
- `--setup`: supported
- Auto-typing: not implemented in the Windows MVP
- macOS: not implemented

## Install

From a clone of this repo:

```powershell
powershell -ExecutionPolicy Bypass -File .\windows\install.ps1
```

Non-interactive install with an API key:

```powershell
powershell -ExecutionPolicy Bypass -File .\windows\install.ps1 -ApiKey gsk_...
```

The installer:

- installs runtime files into `%LOCALAPPDATA%\groq-stt`
- installs a `groq-stt.cmd` launcher into `%LOCALAPPDATA%\groq-stt\bin`
- adds that bin directory to the user `PATH` if needed
- attempts to install `ffmpeg` with `winget`, `scoop`, or `choco` if it is missing
- optionally saves your API key into `%APPDATA%\groq-stt\config.env`

If the installer just added `ffmpeg` or updated `PATH`, reopen PowerShell before the first run.

## Usage

Start recording:

```powershell
groq-stt
```

Stop recording and transcribe:

```powershell
groq-stt
```

Check setup:

```powershell
groq-stt --check
```

Save or update the API key later:

```powershell
groq-stt --setup
```

## Configuration

Configuration priority:

1. `GROQ_API_KEY` environment variable
2. `GROQ_STT_CONFIG_FILE`
3. default config file at `%APPDATA%\groq-stt\config.env`

Example config file contents:

```powershell
GROQ_API_KEY=gsk_replace_me
# GROQ_STT_LANGUAGE=auto
# GROQ_STT_SOURCE=audio=Microphone (USB Audio Device)
# GROQ_STT_LOG_RESPONSE=0
```

Useful variables:

- `GROQ_API_KEY`: required unless saved in the config file
- `GROQ_STT_LANGUAGE`: `auto`, `en`, `tr`, or another Groq-supported language code
- `GROQ_STT_SOURCE`: manually force an ffmpeg input source such as `audio=Microphone (USB Audio Device)`
- `GROQ_STT_LOG_RESPONSE`: `1` only when debugging API failures
- `GROQ_STT_CONFIG_FILE`: custom config file path

## Dependencies

Required:

- PowerShell
- `ffmpeg`

Built in to Windows PowerShell or standard Windows environments:

- `Set-Clipboard` or `clip.exe` for clipboard copy
- .NET HTTP APIs for the Groq upload

## Development Notes

The Windows runtime is designed to be used on Windows directly. This Linux development environment can generate the files and validate the repository layout, but real runtime validation should be done on a Windows machine.

Recommended Windows-side checks after install:

```powershell
groq-stt --check
groq-stt --setup
groq-stt
```

## License

MIT. See [../LICENSE](../LICENSE).
