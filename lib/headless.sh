#!/usr/bin/env bash
# ============================================================================
# lib/headless.sh - Headless (non-interactive) mode for bot/CI use
# ============================================================================
# Extracted from main aiwb script during backend refactoring.
# Contains: cmd_headless, _headless_copy_output

# Helper: copy the latest output file to the --output destination.
# Called both on success and on failure/timeout so partial output is preserved.
_headless_copy_output() {
    local output="$1"
    [[ -z "$output" ]] && return 0

    local workspace output_dir latest
    workspace="$(get_workspace)"
    output_dir="$workspace/outputs"
    latest=$(find "$output_dir" -name "*.md" ! -name "*.feedback.md" -type f 2>/dev/null | sort -r | head -1)
    if [[ -n "$latest" ]]; then
        cp "$latest" "$output"
        msg "Output copied to: $output"
        return 0
    else
        err "headless: no output file found to copy"
        return 1
    fi
}

# Headless (non-interactive) command handler for bot/CI use
cmd_headless() {
    local mode="" prompt="" instruct="" model="" provider="" model_name=""
    local verifier="" check_instruct="" context="" output=""
    local timeout_secs="${AIWB_HEADLESS_TIMEOUT}"

    # Parse flags
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --mode)       mode="$2";          shift 2 ;;
            --prompt)     prompt="$2";        shift 2 ;;
            --instruct)   instruct="$2";      shift 2 ;;
            --model)      model="$2";         shift 2 ;;
            --provider)   provider="$2";      shift 2 ;;
            --model-name) model_name="$2";    shift 2 ;;
            --verifier)   verifier="$2";      shift 2 ;;
            --check-instruct) check_instruct="$2"; shift 2 ;;
            --context)    context="$2";       shift 2 ;;
            --output)     output="$2";        shift 2 ;;
            --timeout)    timeout_secs="$2";  shift 2 ;;
            *) err "Unknown headless flag: $1"; return 1 ;;
        esac
    done

    # Validate required args
    if [[ -z "$mode" ]]; then
        err "headless: --mode is required (make|tweak|debug)"
        return 1
    fi
    if [[ -z "$prompt" && -z "$instruct" ]]; then
        err "headless: --prompt or --instruct is required"
        return 1
    fi

    # Set MODE_* state variables
    export AIWB_HEADLESS=1

    MODE_CURRENT=""
    MODE_PROMPT=""
    MODE_INSTRUCT_FILE=""
    MODE_MODEL_PROVIDER=""
    MODE_MODEL_NAME=""
    MODE_UPLOADS=()
    MODE_CHECK_PROVIDER=""
    MODE_CHECK_MODEL=""
    MODE_CHECK_INSTRUCT=""

    [[ -n "$provider" ]]       && MODE_MODEL_PROVIDER="$provider"
    [[ -n "$model_name" ]]     && MODE_MODEL_NAME="$model_name"
    # --model is shorthand for provider/name in "provider:name" form
    if [[ -n "$model" && "$model" == *:* ]]; then
        MODE_MODEL_PROVIDER="${model%%:*}"
        MODE_MODEL_NAME="${model##*:}"
    elif [[ -n "$model" ]]; then
        MODE_MODEL_NAME="$model"
    fi

    if [[ -n "$prompt" ]]; then
        MODE_PROMPT="$prompt"
    elif [[ -n "$instruct" ]]; then
        if [[ ! -f "$instruct" ]]; then
            err "headless: instruct file not found: $instruct"
            return 1
        fi
        MODE_INSTRUCT_FILE="$instruct"
    fi

    [[ -n "$check_instruct" ]] && MODE_CHECK_INSTRUCT="$check_instruct"
    if [[ -n "$verifier" && "$verifier" == *:* ]]; then
        MODE_CHECK_PROVIDER="${verifier%%:*}"
        MODE_CHECK_MODEL="${verifier##*:}"
    fi

    # Add context file/dir to uploads if provided
    if [[ -n "$context" ]]; then
        if [[ -e "$context" ]]; then
            mode_add_file "$context"
        else
            err "headless: context path not found: $context"
            return 1
        fi
    fi

    # --- Start watchdog timer for headless timeout ---
    local _watchdog_pid=""
    if [[ -n "$timeout_secs" ]] && [[ "$timeout_secs" -gt 0 ]] 2>/dev/null; then
        debug "headless: pipeline timeout set to ${timeout_secs}s"
        (
            sleep "$timeout_secs" 2>/dev/null
            warn "headless: pipeline timed out after ${timeout_secs}s"
            kill -USR1 $$ 2>/dev/null || true
        ) &
        _watchdog_pid=$!
        trap '
            warn "headless: timed out — saving partial output"
            _headless_copy_output "'"$output"'" 2>/dev/null || true
            kill '"$_watchdog_pid"' 2>/dev/null || true
            exit 124
        ' USR1
    fi

    # Run
    init_mode "$mode"
    local run_exit=0
    mode_run || run_exit=$?

    # Cancel watchdog if still running
    if [[ -n "$_watchdog_pid" ]]; then
        kill "$_watchdog_pid" 2>/dev/null || true
        wait "$_watchdog_pid" 2>/dev/null || true
    fi

    # Copy output to --output path if requested.
    if [[ -n "$output" ]]; then
        if ! _headless_copy_output "$output"; then
            [[ $run_exit -eq 0 ]] && run_exit=1
        fi
    fi

    return $run_exit
}
