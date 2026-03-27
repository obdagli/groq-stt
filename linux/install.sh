#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
COMMAND_NAME="${GROQ_STT_COMMAND_NAME:-groq-stt}"
INSTALL_BIN_DIR="${GROQ_STT_INSTALL_BIN_DIR:-$HOME/.local/bin}"
INSTALL_SHARE_DIR="${GROQ_STT_INSTALL_SHARE_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/groq-stt}"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/groq-stt"
CONFIG_FILE="${GROQ_STT_CONFIG_FILE:-$CONFIG_DIR/config.env}"
INSTALLER_VERSION="0.3.0"

AUTO_INSTALL_DEPS=1
AUTO_CONFIGURE_KEY=1
API_KEY_INPUT="${GROQ_API_KEY:-}"

platform_family() {
    case "$(uname -s 2>/dev/null)" in
        Linux)
            printf 'linux\n'
            ;;
        Darwin)
            printf 'macos\n'
            ;;
        MINGW*|MSYS*|CYGWIN*)
            printf 'windows\n'
            ;;
        *)
            printf 'unknown\n'
            ;;
    esac
}

detect_package_manager() {
    local candidate

    for candidate in apt-get pacman; do
        if command -v "$candidate" >/dev/null 2>&1; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done

    return 1
}

linux_dependency_packages() {
    local manager="$1"

    case "$manager" in
        apt-get)
            printf '%s\n' "ffmpeg curl jq wl-clipboard libnotify-bin pulseaudio-utils xclip xdotool"
            ;;
        pacman)
            printf '%s\n' "ffmpeg curl jq wl-clipboard libnotify libpulse xclip xdotool"
            ;;
        *)
            return 1
            ;;
    esac
}

sudo_prefix() {
    if [ "$(id -u)" -eq 0 ]; then
        return 0
    fi

    if command -v sudo >/dev/null 2>&1; then
        printf 'sudo\n'
        return 0
    fi

    printf 'Root access is required to install dependencies automatically.\n' >&2
    return 1
}

install_linux_dependencies() {
    local manager="$1"
    local sudo_cmd=""
    local packages=""

    packages=$(linux_dependency_packages "$manager") || {
        printf 'Automatic dependency installation is not available for %s.\n' "$manager" >&2
        return 1
    }

    sudo_cmd=$(sudo_prefix) || return 1

    printf 'Installing Linux dependencies with %s...\n' "$manager"

    case "$manager" in
        apt-get)
            $sudo_cmd apt-get update
            # wtype is intentionally omitted here because it is not consistently available.
            $sudo_cmd apt-get install -y $packages
            ;;
        pacman)
            $sudo_cmd pacman -Sy --noconfirm --needed $packages
            ;;
    esac
}

install_runtime_files() {
    mkdir -p "$INSTALL_BIN_DIR" "$INSTALL_SHARE_DIR"

    cp "$SCRIPT_DIR/groq_stt.sh" "$INSTALL_SHARE_DIR/groq_stt.sh"
    cp "$SCRIPT_DIR/groq_stt.env.example" "$INSTALL_SHARE_DIR/groq_stt.env.example"
    cp "$SCRIPT_DIR/README.md" "$INSTALL_SHARE_DIR/README.md"
    cp "$SCRIPT_DIR/groq_stt.md" "$INSTALL_SHARE_DIR/groq_stt.md"
    chmod 755 "$INSTALL_SHARE_DIR/groq_stt.sh"

    cat > "$INSTALL_BIN_DIR/$COMMAND_NAME" <<EOF
#!/usr/bin/env bash
set -euo pipefail
export GROQ_STT_COMMAND_NAME="$COMMAND_NAME"
exec "$INSTALL_SHARE_DIR/groq_stt.sh" "\$@"
EOF
    chmod 755 "$INSTALL_BIN_DIR/$COMMAND_NAME"
}

ensure_path_hint() {
    case ":$PATH:" in
        *":$INSTALL_BIN_DIR:"*)
            return 0
            ;;
        *)
            printf 'Add %s to PATH if it is not already there.\n' "$INSTALL_BIN_DIR"
            ;;
    esac
}

save_api_key() {
    local api_key="$1"

    mkdir -p "$CONFIG_DIR"
    (
        umask 077
        cat > "$CONFIG_FILE" <<EOF
GROQ_API_KEY=$api_key
EOF
    )
    chmod 600 "$CONFIG_FILE"
}

maybe_collect_api_key() {
    local entered=""

    if [ -n "$API_KEY_INPUT" ]; then
        save_api_key "$API_KEY_INPUT"
        return 0
    fi

    if [ "$AUTO_CONFIGURE_KEY" -ne 1 ]; then
        return 0
    fi

    if ! [ -t 0 ] || ! [ -t 1 ]; then
        return 0
    fi

    printf 'Enter your Groq API key now? [Y/n] ' >&2
    read -r entered
    case "${entered:-Y}" in
        n|N)
            return 0
            ;;
    esac

    printf 'Groq API key (gsk_...): ' >&2
    stty -echo
    read -r entered
    stty echo
    printf '\n' >&2

    if [ -n "$entered" ]; then
        save_api_key "$entered"
    fi
}

print_manual_dependency_help() {
    cat <<'EOF'
Install these runtime dependencies manually before using groq-stt:
  - ffmpeg
  - curl
  - jq
  - a clipboard helper: wl-copy or xclip or xsel
  - a notifier: notify-send (optional but recommended)
  - pactl / PipeWire PulseAudio compatibility for mic source switching (recommended)
  - xdotool or wtype for auto-typing (optional)
EOF
}

print_help() {
    cat <<EOF
install.sh - install groq-stt for the current user

Usage:
  ./install.sh
  GROQ_API_KEY=gsk_... ./install.sh
  ./install.sh --skip-deps
  ./install.sh --skip-setup
  ./install.sh --api-key gsk_...
  ./install.sh --help

Options:
  --skip-deps      Do not auto-install system dependencies
  --skip-setup     Do not prompt for or save the API key
  --api-key VALUE  Save the provided Groq API key to the local config
  --version        Show installer version
EOF
}

main() {
    local family=""
    local manager=""

    while [ "$#" -gt 0 ]; do
        case "$1" in
            --skip-deps)
                AUTO_INSTALL_DEPS=0
                ;;
            --skip-setup)
                AUTO_CONFIGURE_KEY=0
                ;;
            --api-key)
                shift
                if [ "$#" -eq 0 ]; then
                    printf 'Missing value for --api-key\n' >&2
                    exit 1
                fi
                API_KEY_INPUT="$1"
                ;;
            --help|-h)
                print_help
                exit 0
                ;;
            --version)
                printf 'install.sh %s\n' "$INSTALLER_VERSION"
                exit 0
                ;;
            *)
                printf 'Unknown option: %s\n' "$1" >&2
                print_help >&2
                exit 1
                ;;
        esac
        shift
    done

    family=$(platform_family)
    case "$family" in
        linux)
            ;;
        macos)
            printf 'macOS runtime support is not implemented yet. This release supports Linux only.\n' >&2
            exit 1
            ;;
        windows)
            printf 'Windows runtime support is not implemented yet. This release supports Linux only.\n' >&2
            exit 1
            ;;
        *)
            printf 'Unsupported operating system.\n' >&2
            exit 1
            ;;
    esac

    if [ "$AUTO_INSTALL_DEPS" -eq 1 ]; then
        if manager=$(detect_package_manager); then
            install_linux_dependencies "$manager" || {
                print_manual_dependency_help
                exit 1
            }
        else
            print_manual_dependency_help
            exit 1
        fi
    fi

    install_runtime_files
    maybe_collect_api_key

    printf 'Installed %s to %s\n' "$COMMAND_NAME" "$INSTALL_BIN_DIR/$COMMAND_NAME"
    printf 'Runtime files: %s\n' "$INSTALL_SHARE_DIR"
    if [ -f "$CONFIG_FILE" ]; then
        printf 'Config file: %s\n' "$CONFIG_FILE"
    else
        printf 'Config file not created yet. Run %s --setup or set GROQ_API_KEY.\n' "$COMMAND_NAME"
    fi
    ensure_path_hint
    printf 'Run %s --check before first use.\n' "$COMMAND_NAME"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
