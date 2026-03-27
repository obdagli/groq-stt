#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PROJECT_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
RUNTIME="$PROJECT_ROOT/windows/groq-stt.ps1"
INSTALLER="$PROJECT_ROOT/windows/install.ps1"
UNINSTALLER="$PROJECT_ROOT/windows/uninstall.ps1"

assert_exists() {
    local path="$1"

    if [[ ! -f "$path" ]]; then
        printf 'FAIL: expected %s to exist\n' "$path" >&2
        exit 1
    fi
}

assert_contains() {
    local path="$1"
    local expected="$2"

    if ! grep -Fq -- "$expected" "$path"; then
        printf 'FAIL: expected %s to contain %s\n' "$path" "$expected" >&2
        exit 1
    fi
}

assert_exists "$RUNTIME"
assert_exists "$INSTALLER"
assert_exists "$UNINSTALLER"

assert_contains "$RUNTIME" "--check"
assert_contains "$RUNTIME" "--setup"
assert_contains "$RUNTIME" "--version"
assert_contains "$RUNTIME" "https://api.groq.com/openai/v1/audio/transcriptions"
assert_contains "$RUNTIME" "Set-Clipboard"
assert_contains "$RUNTIME" "ffmpeg"
assert_contains "$RUNTIME" "whisper-large-v3"
assert_contains "$RUNTIME" "GROQ_STT_CONFIG_FILE"
assert_contains "$RUNTIME" "Get-CimInstance"
assert_contains "$RUNTIME" "Win32_Process"
assert_contains "$RUNTIME" "Read-Host -AsSecureString"
assert_contains "$RUNTIME" "icacls"
assert_contains "$RUNTIME" "wasapi"
assert_contains "$RUNTIME" "audio="

assert_contains "$INSTALLER" "winget"
assert_contains "$INSTALLER" "Read-Host -AsSecureString"
assert_contains "$INSTALLER" "icacls"
assert_contains "$INSTALLER" "scoop"
assert_contains "$INSTALLER" "choco"
assert_contains "$INSTALLER" "groq-stt.cmd"
assert_contains "$INSTALLER" "LOCALAPPDATA"
assert_contains "$INSTALLER" "APPDATA"

assert_contains "$UNINSTALLER" "PurgeConfig"

printf 'Windows PowerShell contract test passed.\n'
