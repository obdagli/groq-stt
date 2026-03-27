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

    if ! grep -Fqx "$expected" "$path"; then
        printf 'FAIL: %s\nmissing line: %s\n' "$description" "$expected" >&2
        printf 'file contents:\n' >&2
        cat "$path" >&2
        exit 1
    fi
}

run_with_mock_pactl() {
    local scenario="$1"
    local function_call="$2"
    local temp_dir
    local mock_state
    local action_log
    local profile_state_file
    local log_file
    local output

    temp_dir=$(mktemp -d)
    mock_state="$temp_dir/mock_state"
    action_log="$temp_dir/actions.log"
    profile_state_file="$temp_dir/bluetooth_profile.state"
    log_file="$temp_dir/groq_stt.log"
    TEMP_DIRS+=("$temp_dir")
    : > "$action_log"
    : > "$profile_state_file"
    : > "$log_file"

    cat > "$mock_state" <<EOF
PROFILE=a2dp-sink
DEFAULT_SOURCE=bluez_output.7C:C0:6F:89:B7:83.monitor
EOF

    cat > "$temp_dir/pactl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

scenario="${MOCK_SCENARIO:?}"
mock_state="${MOCK_STATE:?}"
action_log="${MOCK_ACTION_LOG:?}"

read_state() {
    # shellcheck disable=SC1090
    source "$mock_state"
}

write_state() {
    cat > "$mock_state" <<STATE
PROFILE=$PROFILE
DEFAULT_SOURCE=$DEFAULT_SOURCE
STATE
}

print_cards() {
    read_state

    if [[ "$scenario" == "no-switch" ]]; then
        cat <<CARDS
Card #362
    Name: bluez_card.7C_C0_6F_89_B7_83
    Profiles:
        off: Off (sinks: 0, sources: 0, priority: 0, available: yes)
        a2dp-sink: High Fidelity Playback (A2DP Sink, codec AAC) (sinks: 1, sources: 0, priority: 132, available: yes)
    Active Profile: $PROFILE
CARDS
        return 0
    fi

    cat <<CARDS
Card #362
    Name: bluez_card.7C_C0_6F_89_B7_83
    Profiles:
        off: Off (sinks: 0, sources: 0, priority: 0, available: yes)
        a2dp-sink: High Fidelity Playback (A2DP Sink, codec AAC) (sinks: 1, sources: 0, priority: 132, available: yes)
        headset-head-unit: Headset Head Unit (HSP/HFP, codec CVSD) (sinks: 1, sources: 1, priority: 5, available: yes)
    Active Profile: $PROFILE
CARDS
}

print_sources_short() {
    read_state

    cat <<SOURCES
55	alsa_input.platform-avs_dmic.5.auto.stereo-fallback	PipeWire	s32le 2ch 48000Hz	SUSPENDED
366	bluez_input.7C:C0:6F:89:B7:83	PipeWire	float32le 1ch 48000Hz	SUSPENDED
369	bluez_output.7C:C0:6F:89:B7:83.monitor	PipeWire	float32le 2ch 48000Hz	SUSPENDED
SOURCES
}

case "$*" in
    "get-default-source")
        read_state
        printf '%s\n' "$DEFAULT_SOURCE"
        ;;
    "list cards")
        print_cards
        ;;
    "list sources short")
        print_sources_short
        ;;
    "set-card-profile bluez_card.7C_C0_6F_89_B7_83 headset-head-unit")
        read_state
        PROFILE=headset-head-unit
        printf '%s\n' "$*" >> "$action_log"
        write_state
        ;;
    "set-card-profile bluez_card.7C_C0_6F_89_B7_83 a2dp-sink")
        read_state
        PROFILE=a2dp-sink
        printf '%s\n' "$*" >> "$action_log"
        write_state
        ;;
    *)
        printf 'unexpected pactl args: %s\n' "$*" >&2
        exit 1
        ;;
esac
EOF
    chmod +x "$temp_dir/pactl"

    output=$(
        PATH="$temp_dir:$PATH" \
        MOCK_SCENARIO="$scenario" \
        MOCK_STATE="$mock_state" \
        MOCK_ACTION_LOG="$action_log" \
        GROQ_STT_BLUETOOTH_PROFILE_STATE_FILE="$profile_state_file" \
        BLUETOOTH_PROFILE_STATE_FILE="$profile_state_file" \
        BLUETOOTH_MODE="auto" \
        LOG_FILE="$log_file" \
        bash -c '
            source <(awk '"'"'
                NR == 1 { in_block=1 }
                /^main "\$@"$/ { exit }
                in_block { print }
            '"'"' "'"$PROJECT_ROOT"'/linux/groq_stt.sh")
            '"$function_call"'
        '
    )

    printf '%s\n' "$output"
    printf 'ACTION_LOG=%s\n' "$action_log"
    printf 'PROFILE_STATE_FILE=%s\n' "$profile_state_file"
}

test_prefers_explicit_override() {
    local actual

    actual=$(
        GROQ_STT_SOURCE="manual-source" \
        BLUETOOTH_MODE="auto" \
        LOG_FILE="/tmp/groq_stt_test.log" \
        BLUETOOTH_PROFILE_STATE_FILE="/tmp/groq_stt_test.bluetooth" \
        bash -c '
            source <(awk '"'"'
                NR == 1 { in_block=1 }
                /^main "\$@"$/ { exit }
                in_block { print }
            '"'"' "'"$PROJECT_ROOT"'/linux/groq_stt.sh")
            resolve_record_source
        '
    )

    assert_equals \
        "manual-source" \
        "$actual" \
        "resolver should honor GROQ_STT_SOURCE before inspecting system defaults"
}

test_switches_bluetooth_profile_for_monitor_default() {
    local output actual action_log profile_state_file

    output=$(run_with_mock_pactl "switchable" "resolve_record_source")
    actual=$(printf '%s\n' "$output" | sed -n '1p')
    action_log=$(printf '%s\n' "$output" | awk -F= '/^ACTION_LOG=/{print $2}')
    profile_state_file=$(printf '%s\n' "$output" | awk -F= '/^PROFILE_STATE_FILE=/{print $2}')

    assert_equals \
        "bluez_input.7C:C0:6F:89:B7:83" \
        "$actual" \
        "resolver should switch the Bluetooth card to headset mode and use the AirPods source"
    assert_file_contains \
        "$action_log" \
        "set-card-profile bluez_card.7C_C0_6F_89_B7_83 headset-head-unit" \
        "resolver should request a headset profile switch before using the AirPods source"
    assert_file_contains \
        "$profile_state_file" \
        "bluez_card.7C_C0_6F_89_B7_83|a2dp-sink" \
        "resolver should persist the previous Bluetooth profile for restoration"
}

test_falls_back_when_bluetooth_switch_is_unavailable() {
    local output actual action_log

    output=$(run_with_mock_pactl "no-switch" "resolve_record_source")
    actual=$(printf '%s\n' "$output" | sed -n '1p')
    action_log=$(printf '%s\n' "$output" | awk -F= '/^ACTION_LOG=/{print $2}')

    assert_equals \
        "alsa_input.platform-avs_dmic.5.auto.stereo-fallback" \
        "$actual" \
        "resolver should fall back to the built-in mic when headset mode is unavailable"

    if [[ -s "$action_log" ]]; then
        printf 'FAIL: resolver should not attempt a profile switch when headset mode is unavailable\n' >&2
        cat "$action_log" >&2
        exit 1
    fi
}

test_restores_previous_bluetooth_profile() {
    local output action_log

    output=$(run_with_mock_pactl "switchable" $'resolve_record_source >/dev/null\nrestore_bluetooth_profile')
    action_log=$(printf '%s\n' "$output" | awk -F= '/^ACTION_LOG=/{print $2}')

    assert_file_contains \
        "$action_log" \
        "set-card-profile bluez_card.7C_C0_6F_89_B7_83 headset-head-unit" \
        "restore test should switch to headset mode first"
    assert_file_contains \
        "$action_log" \
        "set-card-profile bluez_card.7C_C0_6F_89_B7_83 a2dp-sink" \
        "restore_bluetooth_profile should restore the previous Bluetooth profile"
}

test_prefers_explicit_override
test_switches_bluetooth_profile_for_monitor_default
test_falls_back_when_bluetooth_switch_is_unavailable
test_restores_previous_bluetooth_profile

printf 'All resolve_record_source tests passed.\n'
