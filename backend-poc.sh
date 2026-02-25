#!/usr/bin/env bash
# ============================================================================
# AIWB Headless Backend Entry Point
# ============================================================================
# Provides two modes of operation for external consumers (bots, APIs, CI):
#
# 1. SIMPLE API CALL (JSON in → JSON out):
#    ./backend-poc.sh '{"prompt":"test","provider":"gemini","model":"2.5-flash"}'
#
# 2. FULL PIPELINE (headless make/tweak/debug with Generator-Verifier loop):
#    ./backend-poc.sh --pipeline --mode make --prompt "Build a REST API" \
#        --model gemini:gemini-2.5-flash --output /tmp/result.md
#
# For Clide integration, use mode 2 via the aiwb_manager skill or directly:
#    aiwb headless --mode make --instruct prompt.md --output result.md
# ============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# CWD safety (Termux/Android)
if ! pwd >/dev/null 2>&1; then
    cd "${HOME}" 2>/dev/null || cd / 2>/dev/null || true
fi

# ── Mode 2: Full pipeline via aiwb headless ──────────────────────────────────
if [[ "${1:-}" == "--pipeline" ]]; then
    shift
    export AIWB_HEADLESS=1
    exec "$SCRIPT_DIR/aiwb" headless "$@"
fi

# ── Mode 1: Simple JSON API call ─────────────────────────────────────────────
# Source core modules (no UI dependencies)
source "$SCRIPT_DIR/lib/common.sh"
source "$SCRIPT_DIR/lib/config.sh"
source "$SCRIPT_DIR/lib/error.sh"
source "$SCRIPT_DIR/lib/security.sh"
source "$SCRIPT_DIR/lib/api.sh"

# Parse JSON input
json_input="${1:-}"
if [[ -z "$json_input" ]]; then
    echo '{"error": "No input provided", "usage": "backend-poc.sh JSON | backend-poc.sh --pipeline [flags]"}' >&2
    exit 1
fi

# Extract parameters
prompt=$(echo "$json_input" | jq -r '.prompt // empty')
provider=$(echo "$json_input" | jq -r '.provider // "gemini"')
model=$(echo "$json_input" | jq -r '.model // "2.5-flash"')
max_tokens=$(echo "$json_input" | jq -r '.max_tokens // "16000"')
temperature=$(echo "$json_input" | jq -r '.temperature // "0.2"')

if [[ -z "$prompt" ]]; then
    echo '{"error": "Missing prompt"}' >&2
    exit 1
fi

# Load API keys
load_api_keys 2>/dev/null || true

# Call API (no UI!)
result=$(call_api "$prompt" "$provider" "$model" 2>&1)
exit_code=$?

# Return JSON response
if [[ $exit_code -eq 0 ]]; then
    jq -nc --arg result "$result" --arg provider "$provider" --arg model "$model" \
        '{result: $result, provider: $provider, model: $model, status: "ok"}'
else
    jq -nc --arg error "$result" --arg provider "$provider" --arg model "$model" \
        '{error: $error, provider: $provider, model: $model, status: "error"}' >&2
    exit 1
fi
