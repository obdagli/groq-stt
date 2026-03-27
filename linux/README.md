# groq-stt for Linux

Push-to-talk speech-to-text for Groq Whisper models on Linux.

`groq-stt` records from your microphone, sends the audio to Groq's `audio/transcriptions` API, then copies the transcript to your clipboard and optionally types it into the focused window.

## Current Support

- Linux: supported
- PipeWire/PulseAudio mic capture: supported
- Bluetooth headset auto-switching with `pactl`: supported
- Wayland clipboard: supported with `wl-copy`
- X11 clipboard: supported with `xclip` or `xsel`
- Auto-typing: supported with `wtype` or `xdotool`
- Windows: implemented separately in [`../windows`](../windows/README.md)
- macOS: not implemented yet

## One-Command Install

From a clone of this repo:

```bash
git clone <your-repo-url> && cd groq-stt && ./linux/install.sh
```

If you already have a Groq API key and want a fully non-interactive install:

```bash
git clone <your-repo-url> && cd groq-stt && GROQ_API_KEY=gsk_... ./linux/install.sh
```

The installer:

- installs runtime dependencies on supported Linux package managers
- installs the command as `~/.local/bin/groq-stt`
- stores runtime files in `~/.local/share/groq-stt`
- optionally saves your API key to `~/.config/groq-stt/config.env`

## Usage

Start recording:

```bash
groq-stt
```

Stop recording and transcribe:

```bash
groq-stt
```

Check setup:

```bash
groq-stt --check
```

Save or update the API key later:

```bash
groq-stt --setup
```

## Configuration

Configuration priority:

1. `GROQ_API_KEY` environment variable
2. `GROQ_STT_CONFIG_FILE`
3. default config file at `${XDG_CONFIG_HOME:-$HOME/.config}/groq-stt/config.env`

Example config:

```bash
cp linux/groq_stt.env.example ~/.config/groq-stt/config.env
chmod 600 ~/.config/groq-stt/config.env
```

Useful variables:

- `GROQ_API_KEY`: required unless saved in the config file
- `GROQ_STT_LANGUAGE`: `auto`, `en`, `tr`, or another Groq-supported language code
- `GROQ_STT_SOURCE`: manually force a Pulse/PipeWire input source
- `GROQ_STT_BLUETOOTH_MODE`: `auto` or `off`
- `GROQ_STT_LOG_RESPONSE`: `1` only when debugging API failures

## Bluetooth Microphone Behavior

If your current default source is a Bluetooth output monitor such as AirPods playback, `groq-stt` tries to:

1. find the matching `bluez_input.*` microphone source
2. switch the Bluetooth card to `headset-head-unit` when necessary
3. record from the headset mic
4. restore the previous Bluetooth profile when recording stops

If that Bluetooth capture path is not usable, it falls back to the first non-monitor source it can find, usually the built-in laptop mic.

Set `GROQ_STT_BLUETOOTH_MODE=off` if you want to disable the automatic profile switch entirely.

## Dependencies

Core runtime dependencies:

- `bash`
- `ffmpeg`
- `curl`
- `jq`

Recommended Linux helpers:

- `pactl` for Bluetooth source/profile handling
- `wl-copy`, `xclip`, or `xsel` for clipboard integration
- `notify-send` for desktop notifications
- `wtype` or `xdotool` for auto-typing

## Example Keybind

Hyprland:

```ini
bind = $mainMod, ccedilla, exec, ~/.local/bin/groq-stt
```

## Development

Run checks locally from the repository root:

```bash
bash -n linux/groq_stt.sh
bash tests/linux/groq_stt_config_test.sh
bash tests/linux/groq_stt_resolve_record_source_test.sh
bash tests/linux/install_test.sh
bash tests/repo_layout_test.sh
```

## Troubleshooting

- `groq-stt --check` shows whether the platform, API key, clipboard, and typing helpers are ready.
- If Bluetooth recording fails, inspect `pactl get-default-source` and `pactl list cards`.
- If transcription succeeds but nothing gets pasted, verify you have a supported clipboard helper installed.
- If auto-typing does not happen, the transcript should still be copied to the clipboard.

More Linux operational notes live in [groq_stt.md](./groq_stt.md).

## License

MIT. See [../LICENSE](../LICENSE).
