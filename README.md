# groq-stt

Push-to-talk speech-to-text for Groq Whisper models.

`groq-stt` records from your microphone, sends the audio to Groq's `audio/transcriptions` API, and returns a transcript where you are already working.

This repository ships **separate native implementations** for Linux and Windows instead of forcing one shell path across both platforms.

## Highlights

- push-to-talk workflow with a single command
- Groq Whisper transcription via `audio/transcriptions`
- native Linux and Windows entrypoints in one repo
- clipboard-first output on both platforms
- optional auto-typing on Linux
- Windows MVP with PowerShell-native install/runtime flow

## Platform support

| Platform | Status | Runtime | Clipboard | Auto-typing |
| --- | --- | --- | --- | --- |
| Linux | Supported | Bash | `wl-copy`, `xclip`, `xsel` | Supported |
| Windows | Supported (MVP) | PowerShell | `Set-Clipboard`, `clip.exe` | Not yet |
| macOS | Not implemented | — | — | — |

## Quick install

### Windows

```powershell
powershell -ExecutionPolicy Bypass -File .\windows\install.ps1
```

### Linux

```bash
./linux/install.sh
```

## Project structure

```text
linux/      Linux-only runtime, installer, docs, and env example
windows/    Windows-only runtime, installer, docs, and env example
tests/      Linux tests plus repository/Windows contract checks
```

## Platform guides

- [Linux guide](./linux/README.md)
- [Windows guide](./windows/README.md)

## Development checks

Run these from the repository root:

```bash
bash -n linux/groq_stt.sh
bash tests/linux/groq_stt_config_test.sh
bash tests/linux/groq_stt_resolve_record_source_test.sh
bash tests/linux/install_test.sh
bash tests/windows_powershell_test.sh
bash tests/repo_layout_test.sh
```

## Current caveat

The Windows scripts are implemented and repository-verified from Linux, but the runtime still needs real-world smoke testing on an actual Windows machine for microphone capture and end-to-end transcription.

## License

MIT. See [LICENSE](./LICENSE).
