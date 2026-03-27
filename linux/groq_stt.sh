#!/usr/bin/env bash

# Configuration
GROQ_API_KEY="${GROQ_API_KEY:-}"
MODEL="whisper-large-v3"
LANGUAGE_MODE="${GROQ_STT_LANGUAGE:-auto}"
BLUETOOTH_MODE="${GROQ_STT_BLUETOOTH_MODE:-auto}"
LOG_RESPONSE_BODY="${GROQ_STT_LOG_RESPONSE:-0}"
AUDIO_FILE="/tmp/groq_stt.wav"
PID_FILE="/tmp/groq_stt.pid"
TIMER_PID_FILE="/tmp/groq_stt_timer.pid"
START_TS_FILE="/tmp/groq_stt_started_at"
NOTIFICATION_ID_FILE="/tmp/groq_stt_notification.id"
BLUETOOTH_PROFILE_STATE_FILE="${GROQ_STT_BLUETOOTH_PROFILE_STATE_FILE:-/tmp/groq_stt_bluetooth_profile.state}"
LOG_FILE="/tmp/groq_stt.log"
NOTIFICATION_TAG="groq-stt-recording"
CONFIG_FILE="${GROQ_STT_CONFIG_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/groq-stt/config.env}"
SCRIPT_VERSION="0.3.0"
CONFIG_LOADED=0
CONFIG_LOADED_FILE=""
COMMAND_NAME="${GROQ_STT_COMMAND_NAME:-$(basename "$0")}"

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

clipboard_command_name() {
    if command -v wl-copy >/dev/null 2>&1; then
        printf 'wl-copy\n'
        return 0
    fi

    if command -v xclip >/dev/null 2>&1; then
        printf 'xclip\n'
        return 0
    fi

    if command -v xsel >/dev/null 2>&1; then
        printf 'xsel\n'
        return 0
    fi

    if command -v pbcopy >/dev/null 2>&1; then
        printf 'pbcopy\n'
        return 0
    fi

    return 1
}

typing_command_name() {
    if command -v wtype >/dev/null 2>&1; then
        printf 'wtype\n'
        return 0
    fi

    if command -v xdotool >/dev/null 2>&1; then
        printf 'xdotool\n'
        return 0
    fi

    return 1
}

notifications_available() {
    command -v notify-send >/dev/null 2>&1
}

build_transcription_language_args() {
    case "$LANGUAGE_MODE" in
        ""|auto|detect|AUTO|DETECT)
            return 0
            ;;
        *)
            printf '%s\n' "-F"
            printf '%s\n' "language=$LANGUAGE_MODE"
            ;;
    esac
}

load_config_file() {
    local config_file=""

    config_file=$(current_config_file)

    if [ "$CONFIG_LOADED" -eq 1 ] && [ "$CONFIG_LOADED_FILE" = "$config_file" ]; then
        return 0
    fi

    if [ -r "$config_file" ]; then
        # shellcheck source=/dev/null
        . "$config_file"
    fi

    CONFIG_LOADED=1
    CONFIG_LOADED_FILE="$config_file"
}

current_config_file() {
    printf '%s\n' "${GROQ_STT_CONFIG_FILE:-$CONFIG_FILE}"
}

resolve_api_key() {
    local resolved=""

    if [ -n "${GROQ_API_KEY:-}" ]; then
        printf '%s\n' "$GROQ_API_KEY"
        return 0
    fi

    load_config_file
    resolved="${GROQ_API_KEY:-}"

    if [ -n "$resolved" ]; then
        printf '%s\n' "$resolved"
        return 0
    fi

    return 1
}

save_api_key_to_config() {
    local api_key="$1"
    local config_file=""
    local config_dir=""

    config_file=$(current_config_file)
    config_dir=$(dirname "$config_file")
    mkdir -p "$config_dir"

    (
        umask 077
        cat > "$config_file" <<EOF
GROQ_API_KEY=$api_key
EOF
    )

    chmod 600 "$config_file"

    CONFIG_LOADED=0
    CONFIG_LOADED_FILE=""
}

print_help() {
    cat <<EOF
$COMMAND_NAME - push-to-talk speech-to-text with Groq

Usage:
  $COMMAND_NAME              Toggle recording/transcription
  $COMMAND_NAME --setup      Interactively save GROQ_API_KEY to a local config file
  $COMMAND_NAME --check      Verify dependencies and API key configuration
  $COMMAND_NAME --help       Show this help
  $COMMAND_NAME --version    Show script version

Configuration priority:
  1) GROQ_API_KEY environment variable
  2) Config file at GROQ_STT_CONFIG_FILE (default: $CONFIG_FILE)

Recommended:
  export GROQ_API_KEY="gsk_..."
EOF
}

setup_api_key() {
    local api_key=""

    if ! [ -t 0 ] || ! [ -t 1 ]; then
        printf 'Setup requires an interactive terminal.\n' >&2
        return 1
    fi

    printf 'Enter your Groq API key (gsk_...): ' >&2
    stty -echo
    read -r api_key
    stty echo
    printf '\n' >&2

    if [ -z "$api_key" ]; then
        printf 'No API key entered. Nothing changed.\n' >&2
        return 1
    fi

    save_api_key_to_config "$api_key"
    printf 'Saved GROQ_API_KEY to %s\n' "$(current_config_file)"
}

check_required_commands() {
    local cmd
    local missing=()

    for cmd in ffmpeg curl jq; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            missing+=("$cmd")
        fi
    done

    if [ "${#missing[@]}" -gt 0 ]; then
        printf 'Missing required command(s): %s\n' "${missing[*]}" >&2
        return 1
    fi

    return 0
}

check_platform_support() {
    local family=""

    family=$(platform_family)

    case "$family" in
        linux)
            return 0
            ;;
        macos)
            printf 'macOS support is not implemented yet. Linux is the supported platform in this release.\n' >&2
            return 1
            ;;
        windows)
            printf 'Windows support is not implemented yet. Use Linux for this release.\n' >&2
            return 1
            ;;
        *)
            printf 'Unsupported operating system.\n' >&2
            return 1
            ;;
    esac
}

run_preflight_check() {
    local key=""
    local clipboard_tool="missing"
    local typing_tool="disabled"
    local notify_tool="disabled"

    check_platform_support || return 1
    check_required_commands || return 1

    clipboard_tool=$(clipboard_command_name 2>/dev/null || printf 'missing')
    typing_tool=$(typing_command_name 2>/dev/null || printf 'disabled')
    if notifications_available; then
        notify_tool="notify-send"
    fi

    if key=$(resolve_api_key); then
        printf 'Dependencies: OK\n'
        printf 'API key: configured\n'
        printf 'Platform: %s\n' "$(platform_family)"
        printf 'Config file: %s\n' "$(current_config_file)"
        printf 'Model: %s\n' "$MODEL"
        printf 'Language mode: %s\n' "$LANGUAGE_MODE"
        printf 'Clipboard: %s\n' "$clipboard_tool"
        printf 'Auto-typing: %s\n' "$typing_tool"
        printf 'Notifications: %s\n' "$notify_tool"
        return 0
    fi

    printf 'Dependencies: OK\n'
    printf 'API key: missing\n' >&2
    printf 'Set GROQ_API_KEY or run: %s --setup\n' "$COMMAND_NAME" >&2
    return 1
}

ensure_api_key_configured() {
    if GROQ_API_KEY=$(resolve_api_key); then
        return 0
    fi

    notify_state "🔐 Missing API key" "Set GROQ_API_KEY or run: $COMMAND_NAME --setup" 6000
    log_event "status=config_error reason=missing_api_key"
    return 1
}

resolve_record_source() {
    local source=""
    local bluetooth_source=""
    local switched_source=""

    if [ -n "${GROQ_STT_SOURCE:-}" ]; then
        printf '%s\n' "$GROQ_STT_SOURCE"
        return 0
    fi

    if command -v pactl >/dev/null 2>&1; then
        source=$(pactl get-default-source 2>/dev/null | tr -d '[:space:]')
    fi

    if source_is_usable "$source"; then
        printf '%s\n' "$source"
        return 0
    fi

    if command -v pactl >/dev/null 2>&1; then
        if bluetooth_source=$(bluetooth_source_from_monitor_source "$source"); then
            if switched_source=$(ensure_bluetooth_source_ready "$bluetooth_source"); then
                printf '%s\n' "$switched_source"
                return 0
            fi
        fi

        while IFS= read -r bluetooth_source; do
            if source_is_usable "$bluetooth_source"; then
                printf '%s\n' "$bluetooth_source"
                return 0
            fi
        done < <(pactl list sources short 2>/dev/null | awk '$2 !~ /\.monitor$/ { print $2 }')
    fi

    printf '%s\n' "${source:-default}"
}

source_is_usable() {
    local source="$1"

    [ -n "$source" ] || return 1
    [[ "$source" == *.monitor ]] && return 1

    if [[ "$source" == bluez_input.* ]]; then
        bluetooth_source_is_usable "$source"
        return $?
    fi

    return 0
}

bluetooth_source_from_monitor_source() {
    local source="$1"
    local bluetooth_source=""

    [[ "$source" == bluez_output.*.monitor ]] || return 1

    bluetooth_source="${source/#bluez_output./bluez_input.}"
    printf '%s\n' "${bluetooth_source%.monitor}"
}

bluetooth_source_to_card_name() {
    local source="$1"
    local address=""

    [[ "$source" == bluez_input.* ]] || return 1

    address="${source#bluez_input.}"
    printf 'bluez_card.%s\n' "${address//:/_}"
}

bluetooth_card_active_profile() {
    local card_name="$1"

    pactl list cards 2>/dev/null | awk -v target="$card_name" '
        $1 == "Name:" {
            in_card = ($2 == target)
            next
        }

        in_card && $1 == "Active" && $2 == "Profile:" {
            print $3
            exit
        }
    '
}

bluetooth_card_profile_source_count() {
    local card_name="$1"
    local profile_name="$2"

    pactl list cards 2>/dev/null | awk -v target="$card_name" -v profile="$profile_name" '
        $1 == "Name:" {
            in_card = ($2 == target)
            in_profiles = 0
            next
        }

        in_card && $1 == "Profiles:" {
            in_profiles = 1
            next
        }

        in_card && $1 == "Active" && $2 == "Profile:" {
            in_profiles = 0
        }

        in_card && in_profiles {
            current = $1
            sub(/:$/, "", current)

            if (current == profile && match($0, /sources: [0-9]+/)) {
                value = substr($0, RSTART + 9, RLENGTH - 9)
                print value
                exit
            }
        }
    '
}

bluetooth_card_has_headset_profile() {
    local card_name="$1"

    pactl list cards 2>/dev/null | awk -v target="$card_name" '
        $1 == "Name:" {
            in_card = ($2 == target)
            in_profiles = 0
            next
        }

        in_card && $1 == "Profiles:" {
            in_profiles = 1
            next
        }

        in_card && $1 == "Active" && $2 == "Profile:" {
            in_profiles = 0
        }

        in_card && in_profiles && $1 == "headset-head-unit:" && $0 ~ /available: yes/ {
            found = 1
            exit
        }

        END {
            exit(found ? 0 : 1)
        }
    '
}

bluetooth_source_exists() {
    local source="$1"

    pactl list sources short 2>/dev/null | awk -v target="$source" '
        $2 == target {
            found = 1
            exit
        }

        END {
            exit(found ? 0 : 1)
        }
    '
}

bluetooth_source_is_usable() {
    local source="$1"
    local card_name=""
    local active_profile=""
    local source_count=0

    card_name=$(bluetooth_source_to_card_name "$source") || return 1
    active_profile=$(bluetooth_card_active_profile "$card_name")
    [ -n "$active_profile" ] || return 1

    source_count=$(bluetooth_card_profile_source_count "$card_name" "$active_profile")
    [ "${source_count:-0}" -gt 0 ] || return 1

    bluetooth_source_exists "$source"
}

persist_bluetooth_profile() {
    local card_name="$1"
    local previous_profile="$2"

    if [ -n "$card_name" ] && [ -n "$previous_profile" ]; then
        printf '%s|%s\n' "$card_name" "$previous_profile" > "$BLUETOOTH_PROFILE_STATE_FILE"
    fi
}

restore_bluetooth_profile() {
    local card_name=""
    local previous_profile=""

    if [ ! -s "$BLUETOOTH_PROFILE_STATE_FILE" ]; then
        return 0
    fi

    IFS='|' read -r card_name previous_profile < "$BLUETOOTH_PROFILE_STATE_FILE"
    rm -f "$BLUETOOTH_PROFILE_STATE_FILE"

    if [ -n "$card_name" ] && [ -n "$previous_profile" ]; then
        pactl set-card-profile "$card_name" "$previous_profile" >/dev/null 2>&1 || true
        log_event "status=bluetooth-restore card=$card_name to=$previous_profile"
    fi
}

ensure_bluetooth_source_ready() {
    local source="$1"
    local card_name=""
    local active_profile=""
    local tries=0

    if bluetooth_source_is_usable "$source"; then
        printf '%s\n' "$source"
        return 0
    fi

    if [ "$BLUETOOTH_MODE" = "off" ]; then
        return 1
    fi

    card_name=$(bluetooth_source_to_card_name "$source") || return 1
    active_profile=$(bluetooth_card_active_profile "$card_name")
    [ -n "$active_profile" ] || return 1

    bluetooth_card_has_headset_profile "$card_name" || return 1

    if [ "$active_profile" != "headset-head-unit" ]; then
        pactl set-card-profile "$card_name" headset-head-unit >/dev/null 2>&1 || return 1
        persist_bluetooth_profile "$card_name" "$active_profile"
        log_event "status=bluetooth-switch card=$card_name from=$active_profile to=headset-head-unit"
    fi

    while [ "$tries" -lt 30 ]; do
        if bluetooth_source_is_usable "$source"; then
            printf '%s\n' "$source"
            return 0
        fi
        sleep 0.1
        tries=$((tries + 1))
    done

    restore_bluetooth_profile
    return 1
}

notify_state() {
    local summary="$1"
    local body="$2"
    local timeout="${3:-0}"
    local notif_id=""
    local notify_args=(
        -a "Groq STT"
        -t "$timeout"
        -p
        -h "string:x-canonical-private-synchronous:$NOTIFICATION_TAG"
        "$summary"
        "$body"
    )

    if ! notifications_available; then
        printf '%s: %s\n' "$summary" "$body" >&2
        return 0
    fi

    if [ -s "$NOTIFICATION_ID_FILE" ]; then
        notif_id=$(cat "$NOTIFICATION_ID_FILE" 2>/dev/null)
        if [ -n "$notif_id" ]; then
            notify_args=(-r "$notif_id" "${notify_args[@]}")
        fi
    fi

    notif_id=$(notify-send "${notify_args[@]}" 2>/dev/null | tr -d '[:space:]')
    if [ -n "$notif_id" ]; then
        printf '%s\n' "$notif_id" > "$NOTIFICATION_ID_FILE"
    fi
}

log_event() {
    printf '%s | %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >> "$LOG_FILE"
}

format_mmss() {
    local total_seconds="${1:-0}"
    printf '%02d:%02d' "$((total_seconds / 60))" "$((total_seconds % 60))"
}

recording_seconds() {
    local now start_ts

    now=$(date +%s)
    start_ts=$(cat "$START_TS_FILE" 2>/dev/null)

    if [[ "$start_ts" =~ ^[0-9]+$ ]] && [ "$start_ts" -le "$now" ]; then
        echo $((now - start_ts))
    else
        echo 0
    fi
}

clear_notification_state() {
    rm -f "$NOTIFICATION_ID_FILE"
}

clear_runtime_state() {
    rm -f "$PID_FILE" "$TIMER_PID_FILE" "$START_TS_FILE"
}

copy_to_clipboard() {
    local text="$1"

    if command -v wl-copy >/dev/null 2>&1; then
        printf '%s' "$text" | wl-copy
        return 0
    fi

    if command -v xclip >/dev/null 2>&1; then
        printf '%s' "$text" | xclip -selection clipboard
        return 0
    fi

    if command -v xsel >/dev/null 2>&1; then
        printf '%s' "$text" | xsel --clipboard --input
        return 0
    fi

    if command -v pbcopy >/dev/null 2>&1; then
        printf '%s' "$text" | pbcopy
        return 0
    fi

    return 1
}

type_transcript() {
    local text="$1"

    if command -v wtype >/dev/null 2>&1; then
        sleep 0.2
        wtype "$text"
        return 0
    fi

    if command -v xdotool >/dev/null 2>&1; then
        sleep 0.2
        xdotool type --clearmodifiers --delay 1 "$text"
        return 0
    fi

    return 1
}

cleanup_recording() {
    restore_bluetooth_profile
    clear_runtime_state
    clear_notification_state
    rm -f "$AUDIO_FILE"
}

await_recording_file() {
    local record_pid="$1"
    local tries=0
    local last_size=-1
    local stable_reads=0
    local size=0

    if [ -n "$record_pid" ] && kill -0 "$record_pid" 2>/dev/null; then
        kill -INT "$record_pid" 2>/dev/null || true
    fi

    while [ "$tries" -lt 50 ]; do
        if ! kill -0 "$record_pid" 2>/dev/null; then
            break
        fi
        sleep 0.1
        tries=$((tries + 1))
    done

    tries=0
    while [ "$tries" -lt 20 ]; do
        size=$(stat -c %s "$AUDIO_FILE" 2>/dev/null || echo 0)
        if [ "$size" -gt 44 ] && [ "$size" -eq "$last_size" ]; then
            stable_reads=$((stable_reads + 1))
            if [ "$stable_reads" -ge 2 ]; then
                break
            fi
        else
            stable_reads=0
        fi

        last_size="$size"
        sleep 0.1
        tries=$((tries + 1))
    done
}

start_timer() {
    local start_ts="$1"

    (
        local last_elapsed=-1
        local elapsed timer_body

        while [ -f "$PID_FILE" ]; do
            elapsed=$(( $(date +%s) - start_ts ))
            if [ "$elapsed" -ne "$last_elapsed" ]; then
                printf -v timer_body '%s' "$(format_mmss "$elapsed")"
                notify_state "🎤 Recording" "$timer_body" 0
                last_elapsed="$elapsed"
            fi
            sleep 0.2
        done
    ) &

    printf '%s\n' "$!" > "$TIMER_PID_FILE"
}

main() {
case "${1:-}" in
    --help|-h)
        print_help
        exit 0
        ;;
    --setup)
        setup_api_key
        exit $?
        ;;
    --check)
        run_preflight_check
        exit $?
        ;;
    --version)
        printf 'groq_stt.sh %s\n' "$SCRIPT_VERSION"
        exit 0
        ;;
    "")
        ;;
    *)
        printf 'Unknown option: %s\n\n' "$1" >&2
        print_help >&2
        exit 1
        ;;
esac

if ! check_platform_support; then
    exit 1
fi

if ! check_required_commands; then
    notify_state "❌ Missing dependency" "Install: ffmpeg curl jq" 6000
    log_event "status=config_error reason=missing_dependency"
    exit 1
fi

if ! ensure_api_key_configured; then
    exit 1
fi

if [ -f "$PID_FILE" ]; then
    RECORD_PID=$(cat "$PID_FILE" 2>/dev/null)
    TIMER_PID=$(cat "$TIMER_PID_FILE" 2>/dev/null)
    DURATION_SECONDS=$(recording_seconds)

    rm -f "$PID_FILE" "$TIMER_PID_FILE"
    kill "$TIMER_PID" 2>/dev/null || true

    await_recording_file "$RECORD_PID"
    restore_bluetooth_profile

    AUDIO_SIZE=$(stat -c %s "$AUDIO_FILE" 2>/dev/null || echo 0)

    if [ "$AUDIO_SIZE" -le 44 ]; then
        log_event "status=empty duration=$(format_mmss "$DURATION_SECONDS") size=$AUDIO_SIZE"
        notify_state "⚠️ Recording too short" "No speech detected. Try again." 4500
        cleanup_recording
        exit 0
    fi

    notify_state "🟥 Recording stopped" "Transcribing audio..." 2500

    RESPONSE_FILE=$(mktemp /tmp/groq_stt_response.XXXXXX)
    CURL_ARGS=(
        -sS
        -o "$RESPONSE_FILE"
        -w "%{http_code}"
        -X POST "https://api.groq.com/openai/v1/audio/transcriptions"
        -H "Authorization: Bearer $GROQ_API_KEY"
        -H "Content-Type: multipart/form-data"
        -F "file=@$AUDIO_FILE"
        -F "model=$MODEL"
        -F "response_format=json"
    )

    while IFS= read -r arg; do
        CURL_ARGS+=("$arg")
    done < <(build_transcription_language_args)

    HTTP_CODE=$(curl "${CURL_ARGS[@]}")
    CURL_STATUS=$?
    RESPONSE=$(cat "$RESPONSE_FILE" 2>/dev/null)
    rm -f "$RESPONSE_FILE"

    if [ "$LOG_RESPONSE_BODY" = "1" ]; then
        log_event "status=http curl=$CURL_STATUS http=$HTTP_CODE duration=$(format_mmss "$DURATION_SECONDS") size=$AUDIO_SIZE language_mode=$LANGUAGE_MODE response=$RESPONSE"
    else
        log_event "status=http curl=$CURL_STATUS http=$HTTP_CODE duration=$(format_mmss "$DURATION_SECONDS") size=$AUDIO_SIZE language_mode=$LANGUAGE_MODE response_size=${#RESPONSE}"
    fi

    if [ "$CURL_STATUS" -ne 0 ]; then
        notify_state "🌐 Connection error" "Could not reach the Groq API." 5000
        cleanup_recording
        exit 0
    fi

    TRANSCRIPT=$(printf '%s' "$RESPONSE" | jq -r '.text // empty' 2>/dev/null)
    ERROR_MSG=$(printf '%s' "$RESPONSE" | jq -r '.error.message // empty' 2>/dev/null)

    if [ -n "$TRANSCRIPT" ] && [ -n "$(printf '%s' "$TRANSCRIPT" | tr -d '[:space:]')" ]; then
        COPY_STATUS=1
        TYPE_STATUS=1

        copy_to_clipboard "$TRANSCRIPT" || COPY_STATUS=$?
        type_transcript "$TRANSCRIPT" || TYPE_STATUS=$?

        if [ "$COPY_STATUS" -eq 0 ] && [ "$TYPE_STATUS" -eq 0 ]; then
            notify_state "✨ Transcript ready" "Copied to clipboard and typed." 3500
        elif [ "$COPY_STATUS" -eq 0 ]; then
            notify_state "✨ Transcript ready" "Copied to clipboard." 3500
        else
            printf '%s\n' "$TRANSCRIPT"
            notify_state "✨ Transcript ready" "Transcript printed to stdout." 3500
        fi
    else
        if [ -z "$ERROR_MSG" ]; then
            ERROR_MSG="Could not transcribe the audio. Check the log for details."
        fi
        notify_state "❌ Transcription failed" "$ERROR_MSG" 5000
    fi

    cleanup_recording
else
    START_TS=$(date +%s)
    RECORD_SOURCE=$(resolve_record_source)

    rm -f "$AUDIO_FILE"
    clear_notification_state
    printf '%s\n' "$START_TS" > "$START_TS_FILE"
    log_event "status=start source=$RECORD_SOURCE language_mode=$LANGUAGE_MODE"

    ffmpeg -y -nostdin -loglevel error -f pulse -i "$RECORD_SOURCE" -ac 1 -ar 16000 -c:a pcm_s16le "$AUDIO_FILE" >/dev/null 2>&1 &
    printf '%s\n' "$!" > "$PID_FILE"

    sleep 0.3
    if ! kill -0 "$(cat "$PID_FILE" 2>/dev/null)" 2>/dev/null; then
        log_event "status=start_failed source=$RECORD_SOURCE language_mode=$LANGUAGE_MODE"
        notify_state "❌ Recording failed" "Could not open audio input source." 5000
        cleanup_recording
        exit 0
    fi

    start_timer "$START_TS"
fi
}

main "$@"
