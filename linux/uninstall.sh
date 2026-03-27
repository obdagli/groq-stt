#!/usr/bin/env bash

set -euo pipefail

COMMAND_NAME="${GROQ_STT_COMMAND_NAME:-groq-stt}"
INSTALL_BIN_DIR="${GROQ_STT_INSTALL_BIN_DIR:-$HOME/.local/bin}"
INSTALL_SHARE_DIR="${GROQ_STT_INSTALL_SHARE_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/groq-stt}"

print_help() {
    cat <<EOF
uninstall.sh - remove groq-stt from the current user profile

Usage:
  ./uninstall.sh
  ./uninstall.sh --help
EOF
}

main() {
    case "${1:-}" in
        "" )
            ;;
        --help|-h)
            print_help
            exit 0
            ;;
        *)
            printf 'Unknown option: %s\n' "$1" >&2
            print_help >&2
            exit 1
            ;;
    esac

    rm -f "$INSTALL_BIN_DIR/$COMMAND_NAME"
    rm -rf "$INSTALL_SHARE_DIR"

    printf 'Removed %s from %s and %s\n' "$COMMAND_NAME" "$INSTALL_BIN_DIR" "$INSTALL_SHARE_DIR"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
