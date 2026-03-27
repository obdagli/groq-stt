#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PROJECT_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)

assert_exists() {
    local path="$1"

    if [[ ! -e "$PROJECT_ROOT/$path" ]]; then
        printf 'FAIL: expected %s to exist\n' "$path" >&2
        exit 1
    fi
}

assert_missing() {
    local path="$1"

    if [[ -e "$PROJECT_ROOT/$path" ]]; then
        printf 'FAIL: expected %s to be absent at repository root\n' "$path" >&2
        exit 1
    fi
}

assert_exists "README.md"
assert_exists "linux/README.md"
assert_exists "linux/groq_stt.sh"
assert_exists "linux/install.sh"
assert_exists "linux/uninstall.sh"
assert_exists "windows/README.md"
assert_exists "windows/groq-stt.ps1"
assert_exists "windows/install.ps1"
assert_exists "windows/uninstall.ps1"
assert_exists "tests/linux/groq_stt_config_test.sh"
assert_exists "tests/linux/groq_stt_resolve_record_source_test.sh"
assert_exists "tests/linux/install_test.sh"
assert_missing "groq_stt.sh"
assert_missing "install.sh"
assert_missing "uninstall.sh"

printf 'Repository layout test passed.\n'
