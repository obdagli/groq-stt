#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PROJECT_ROOT=$(cd "$SCRIPT_DIR/../.." && pwd)
TEMP_DIRS=()

cleanup() {
    local dir

    for dir in "${TEMP_DIRS[@]}"; do
        rm -rf "$dir"
    done
}

trap cleanup EXIT

assert_equals() {
    local expected="$1"
    local actual="$2"
    local description="$3"

    if [[ "$actual" != "$expected" ]]; then
        printf 'FAIL: %s\nexpected: %s\nactual:   %s\n' "$description" "$expected" "$actual" >&2
        exit 1
    fi
}

assert_file_contains() {
    local path="$1"
    local expected="$2"
    local description="$3"

    if ! grep -Fq "$expected" "$path"; then
        printf 'FAIL: %s\nmissing text: %s\n' "$description" "$expected" >&2
        printf 'file contents:\n' >&2
        cat "$path" >&2
        exit 1
    fi
}

test_detect_package_manager_prefers_apt_get() {
    local temp_dir actual

    temp_dir=$(mktemp -d)
    TEMP_DIRS+=("$temp_dir")

    printf '#!/usr/bin/env bash\nexit 0\n' > "$temp_dir/apt-get"
    printf '#!/usr/bin/env bash\nexit 0\n' > "$temp_dir/pacman"
    chmod +x "$temp_dir/apt-get" "$temp_dir/pacman"

    actual=$(
        PATH="$temp_dir:$PATH" \
        bash -c '
            set -euo pipefail
            source "'"$PROJECT_ROOT"'/linux/install.sh"
            detect_package_manager
        '
    )

    assert_equals "apt-get" "$actual" "detect_package_manager should prefer apt-get when both are present"
}

test_install_runtime_files_creates_launcher_and_payload() {
    local temp_dir bin_dir share_dir launcher_path payload_path

    temp_dir=$(mktemp -d)
    TEMP_DIRS+=("$temp_dir")
    bin_dir="$temp_dir/bin"
    share_dir="$temp_dir/share"
    launcher_path="$bin_dir/groq-stt"
    payload_path="$share_dir/groq_stt.sh"

    (
        set -euo pipefail
        source "$PROJECT_ROOT/linux/install.sh"
        INSTALL_BIN_DIR="$bin_dir"
        INSTALL_SHARE_DIR="$share_dir"
        install_runtime_files
    )

    [ -x "$launcher_path" ] || {
        printf 'FAIL: launcher should be executable\n' >&2
        exit 1
    }

    [ -x "$payload_path" ] || {
        printf 'FAIL: runtime payload should be executable\n' >&2
        exit 1
    }

    assert_file_contains "$launcher_path" 'exec "'"$share_dir"'/groq_stt.sh" "$@"' "launcher should dispatch to the installed runtime payload"
}

test_save_api_key_writes_secure_config() {
    local temp_dir config_file mode actual

    temp_dir=$(mktemp -d)
    TEMP_DIRS+=("$temp_dir")
    config_file="$temp_dir/config.env"

    (
        set -euo pipefail
        source "$PROJECT_ROOT/linux/install.sh"
        CONFIG_DIR="$temp_dir"
        CONFIG_FILE="$config_file"
        save_api_key "gsk_test_value"
    )

    mode=$(stat -c %a "$config_file")
    actual=$(awk -F= '$1 == "GROQ_API_KEY" { print $2; exit }' "$config_file")

    assert_equals "600" "$mode" "save_api_key should write mode 600"
    assert_equals "gsk_test_value" "$actual" "save_api_key should persist the provided key"
}

test_detect_package_manager_prefers_apt_get
test_install_runtime_files_creates_launcher_and_payload
test_save_api_key_writes_secure_config

printf 'All install tests passed.\n'
