# groq-stt Linux operational notes

This file captures Linux-specific behavior for the separated Linux implementation in this repository.

## Repository Layout

- Linux runtime, installer, and docs live under `linux/`
- Windows runtime, installer, and docs live under `windows/`
- Linux tests live under `tests/linux/`

## Linux Runtime Behavior

- `linux/groq_stt.sh` is the Bash runtime.
- API key resolution order:
  1. `GROQ_API_KEY`
  2. `GROQ_STT_CONFIG_FILE`
  3. `${XDG_CONFIG_HOME:-$HOME/.config}/groq-stt/config.env`
- `--setup` saves `GROQ_API_KEY` into the Linux config file.
- `--check` reports platform support, API key status, clipboard helper availability, auto-typing availability, and notification availability.

## Bluetooth Microphone Behavior

If the default source is a Bluetooth playback monitor such as `bluez_output.*.monitor`, the Linux runtime tries to:

1. map it to the matching `bluez_input.*` source
2. switch the Bluetooth card profile to `headset-head-unit` when needed
3. record from the headset microphone
4. restore the previous Bluetooth profile after recording ends

If that path fails, it falls back to the first usable non-monitor source.

## Linux Install Shape

- Installer: `linux/install.sh`
- Uninstaller: `linux/uninstall.sh`
- Installed launcher: `~/.local/bin/groq-stt`
- Runtime payload: `~/.local/share/groq-stt`
- Config file: `~/.config/groq-stt/config.env`

## Platform Boundary

- Linux and Windows are intentionally implemented separately.
- Windows uses a PowerShell-native runtime under `windows/groq-stt.ps1`.
- macOS is still not implemented.

## Verified Locally

Run these from the repository root:

```bash
bash -n linux/groq_stt.sh
bash tests/linux/groq_stt_config_test.sh
bash tests/linux/groq_stt_resolve_record_source_test.sh
bash tests/linux/install_test.sh
bash tests/repo_layout_test.sh
```

## Next Likely Improvements

1. Add macOS support in its own platform directory.
2. Add automated Windows validation on a real Windows runner.
3. Add a release-oriented installer flow once the final repository URL is stable.
