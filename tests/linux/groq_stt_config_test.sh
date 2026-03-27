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

assert_status_nonzero() {
    local status="$1"
    local description="$2"

    if [[ "$status" -eq 0 ]]; then
        printf 'FAIL: %s\n' "$description" >&2
        exit 1
    fi
}

test_resolve_api_key_prefers_environment_variable() {
    local temp_dir config_file actual

    temp_dir=$(mktemp -d)
    TEMP_DIRS+=("$temp_dir")
    config_file="$temp_dir/config.env"
    cat > "$config_file" <<'EOF'
GROQ_API_KEY=gsk_from_file
EOF

    actual=$(
        GROQ_API_KEY="gsk_from_env" \
        GROQ_STT_CONFIG_FILE="$config_file" \
        bash -c '
            set -euo pipefail
            source <(awk '"'"'
                NR == 1 { in_block=1 }
                /^main "\$@"$/ { exit }
                in_block { print }
            '"'"' "'"$PROJECT_ROOT"'/linux/groq_stt.sh")
            resolve_api_key
        '
    )

    assert_equals \
        "gsk_from_env" \
        "$actual" \
        "resolve_api_key should prefer GROQ_API_KEY from environment"
}

test_resolve_api_key_reads_config_file() {
    local temp_dir config_file actual

    temp_dir=$(mktemp -d)
    TEMP_DIRS+=("$temp_dir")
    config_file="$temp_dir/config.env"
    cat > "$config_file" <<'EOF'
GROQ_API_KEY=gsk_from_file
EOF

    actual=$(
        GROQ_STT_CONFIG_FILE="$config_file" \
        bash -c '
            set -euo pipefail
            source <(awk '"'"'
                NR == 1 { in_block=1 }
                /^main "\$@"$/ { exit }
                in_block { print }
            '"'"' "'"$PROJECT_ROOT"'/linux/groq_stt.sh")
            unset GROQ_API_KEY
            resolve_api_key
        '
    )

    assert_equals \
        "gsk_from_file" \
        "$actual" \
        "resolve_api_key should load GROQ_API_KEY from config file"
}

test_resolve_api_key_fails_when_missing() {
    local temp_dir config_file status=0

    temp_dir=$(mktemp -d)
    TEMP_DIRS+=("$temp_dir")
    config_file="$temp_dir/config.env"

    (
        set -euo pipefail
        source <(awk '
            NR == 1 { in_block=1 }
            /^main "\$@"$/ { exit }
            in_block { print }
        ' "$PROJECT_ROOT/linux/groq_stt.sh")
        unset GROQ_API_KEY
        GROQ_STT_CONFIG_FILE="$config_file"
        resolve_api_key >/dev/null
    ) || status=$?

    assert_status_nonzero \
        "$status" \
        "resolve_api_key should fail when no API key is available"
}

test_save_api_key_to_config_writes_secure_file() {
    local temp_dir config_file mode saved_key

    temp_dir=$(mktemp -d)
    TEMP_DIRS+=("$temp_dir")
    config_file="$temp_dir/custom.env"

    (
        set -euo pipefail
        source <(awk '
            NR == 1 { in_block=1 }
            /^main "\$@"$/ { exit }
            in_block { print }
        ' "$PROJECT_ROOT/linux/groq_stt.sh")
        GROQ_STT_CONFIG_FILE="$config_file"
        save_api_key_to_config "gsk_saved_value"
    )

    mode=$(stat -c %a "$config_file")
    saved_key=$(awk -F= '$1 == "GROQ_API_KEY" { print $2; exit }' "$config_file")

    assert_equals "600" "$mode" "save_api_key_to_config should write config with mode 600"
    assert_equals "gsk_saved_value" "$saved_key" "save_api_key_to_config should persist GROQ_API_KEY"
}

test_resolve_api_key_prefers_environment_variable
test_resolve_api_key_reads_config_file
test_resolve_api_key_fails_when_missing
test_save_api_key_to_config_writes_secure_file

printf 'All groq_stt config tests passed.\n'
