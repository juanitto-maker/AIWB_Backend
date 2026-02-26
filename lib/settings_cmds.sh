#!/usr/bin/env bash
# ============================================================================
# lib/settings_cmds.sh - Settings, utility, and status commands
# ============================================================================
# Extracted from main aiwb script during backend refactoring.
# Contains: cmd_keys, cmd_models, settings_preferences, settings_cost_tracking,
#           settings_security, test_all_keys, cmd_costreset, cmd_history,
#           cmd_costs, cmd_doctor, cmd_status_overview, cmd_swarm, cmd_repo

# Manage API keys
cmd_keys() {
    setup_keys_interactive
}

# Models menu
cmd_models() {
    while true; do
        local provider model
        provider="$(config_get model_provider)"
        model="$(config_get model_name)"

        local choice
        choice=$(ui_choose "Settings Menu" \
            "Provider: $provider" \
            "Model: $model" \
            "Preferences" \
            "Cost Tracking" \
            "Security" \
            "Back")

        case "$choice" in
            "Provider:"*)
                local new_provider
                new_provider=$(ui_choose "Select Provider" "gemini" "claude" "openai" "groq" "xai" "ollama")
                [[ -n "$new_provider" ]] && {
                    config_set model_provider "$new_provider"
                    config_set model_name "$(get_default_model "$new_provider")"
                    success "Provider set to: $new_provider"
                }
                ;;
            "Model:"*)
                provider="$(config_get model_provider)"
                local models available
                available=$(get_available_models "$provider")
                local new_model
                new_model=$(ui_choose "Select Model" $available)
                [[ -n "$new_model" ]] && {
                    config_set model_name "$new_model"
                    success "Model set to: $new_model"
                }
                ;;
            "Preferences")
                settings_preferences
                ;;
            "Cost Tracking")
                settings_cost_tracking
                ;;
            "Security")
                settings_security
                ;;
            "Back"|"")
                break
                ;;
        esac
    done

    save_session
}

# Preferences settings
settings_preferences() {
    while true; do
        local auto_estimate confirm_gen show_costs
        auto_estimate="$(config_get preferences.auto_estimate)"
        confirm_gen="$(config_get preferences.confirm_before_generate)"
        show_costs="$(config_get preferences.show_costs)"

        local choice
        choice=$(ui_choose "Preferences" \
            "Auto-estimate: $auto_estimate" \
            "Confirm before generate: $confirm_gen" \
            "Show costs: $show_costs" \
            "Back")

        case "$choice" in
            "Auto-estimate:"*)
                [[ "$auto_estimate" == "true" ]] && auto_estimate="false" || auto_estimate="true"
                config_set preferences.auto_estimate "$auto_estimate"
                ;;
            "Confirm before generate:"*)
                [[ "$confirm_gen" == "true" ]] && confirm_gen="false" || confirm_gen="true"
                config_set preferences.confirm_before_generate "$confirm_gen"
                ;;
            "Show costs:"*)
                [[ "$show_costs" == "true" ]] && show_costs="false" || show_costs="true"
                config_set preferences.show_costs "$show_costs"
                ;;
            "Back"|"")
                break
                ;;
        esac
    done
}

# Cost tracking settings
settings_cost_tracking() {
    ui_info_box "Cost tracking helps you monitor API spending." "info"
    echo ""

    local budget
    budget=$(ui_input "Monthly budget (USD, 0 for unlimited)" "$(config_get cost_tracking.monthly_budget)")

    if [[ "$budget" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
        config_set cost_tracking.monthly_budget "$budget"
        config_set cost_tracking.enabled "true"
        success "Budget set to \$$budget USD per month"
    fi
}

# Security settings
settings_security() {
    local choice
    choice=$(ui_choose "Security Settings" \
        "Run security audit" \
        "Encrypt API keys" \
        "Test API keys" \
        "Back")

    case "$choice" in
        "Run security audit")
            security_audit
            ;;
        "Encrypt API keys")
            encrypt_keys
            ;;
        "Test API keys")
            test_all_keys
            ;;
    esac
}

# Test all configured API keys
test_all_keys() {
    msg "Testing configured API keys..."
    echo ""

    for provider in gemini claude openai groq xai; do
        if has_api_key "$provider"; then
            test_api_key "$provider"
        else
            debug "Skipping $provider (no key configured)"
        fi
    done

    echo ""
    success "Key testing complete"
}

# Reset cost counter
cmd_costreset() {
    local workspace logs_dir usage_log
    workspace="$(get_workspace)"
    logs_dir="$workspace/logs"
    usage_log="$logs_dir/usage.jsonl"

    # Get current total cost before resetting
    local current_cost
    current_cost=$(get_session_cost)

    if [[ ! -f "$usage_log" ]]; then
        info "No usage log found - cost is already $0.00"
        return 0
    fi

    # Show current cost
    echo ""
    warn "Current total cost: \$$current_cost"
    echo ""
    echo "This will:"
    echo "  • Delete the usage log file ($usage_log)"
    echo "  • Reset total cost to \$0.00"
    echo "  • Remove all cost history"
    echo ""

    if ! ui_confirm "Reset cost counter?" "no"; then
        msg "Cancelled"
        return 0
    fi

    # Backup the log before deleting (optional)
    local backup_file="$logs_dir/usage_backup_$(date +%Y%m%d_%H%M%S).jsonl"
    if ui_confirm "Create backup before resetting?" "yes"; then
        cp "$usage_log" "$backup_file"
        success "Backup created: $backup_file"
    fi

    # Remove the usage log
    rm -f "$usage_log"

    echo ""
    success "Cost counter reset to \$0.00"
    info "Previous cost was: \$$current_cost"
}

# Show session history - interactive menu
cmd_history() {
    local workspace logs_dir
    workspace="$(get_workspace)"
    logs_dir="$workspace/logs"

    if [[ ! -d "$logs_dir" ]]; then
        info "No chat history found"
        return 0
    fi

    while true; do
        local log_count=$(ls -1 "$logs_dir"/chat_*.log 2>/dev/null | wc -l | tr -d ' ')

        local choice
        choice=$(ui_choose "Chat History ($log_count sessions)" \
            "View recent sessions" \
            "Search in history" \
            "Show statistics" \
            "Export all history" \
            "Clear old logs" \
            "Back")

        case "$choice" in
            "View recent sessions")
                if [[ $log_count -eq 0 ]]; then
                    warn "No chat sessions found"
                    continue
                fi

                local logs sessions
                logs=($(ls -t "$logs_dir"/chat_*.log 2>/dev/null))
                sessions=()

                for log in "${logs[@]}"; do
                    local basename=$(basename "$log")
                    local date_part=$(echo "$basename" | sed 's/chat_\(.*\)\.log/\1/')
                    local formatted_date=$(echo "$date_part" | sed 's/_/ /g' | sed 's/\([0-9]\{4\}\)\([0-9]\{2\}\)\([0-9]\{2\}\) \([0-9]\{2\}\)\([0-9]\{2\}\)\([0-9]\{2\}\)/\1-\2-\3 \4:\5:\6/')
                    local msg_count=$(grep -c "USER:" "$log" 2>/dev/null || echo 0)
                    sessions+=("$formatted_date ($msg_count messages)")
                done
                sessions+=("Back")

                local selected
                selected=$(ui_choose "Select Session" "${sessions[@]}")

                if [[ -n "$selected" ]] && [[ "$selected" != "Back" ]]; then
                    local idx=0
                    for i in "${!sessions[@]}"; do
                        if [[ "${sessions[$i]}" == "$selected" ]]; then
                            idx=$i
                            break
                        fi
                    done

                    if [[ $idx -lt ${#logs[@]} ]]; then
                        clear 2>/dev/null || true
                        ui_header "Chat Session: $selected"
                        echo ""
                        cat "${logs[$idx]}"
                        echo ""
                        ui_pause
                    fi
                fi
                ;;

            "Search in history")
                if [[ $log_count -eq 0 ]]; then
                    warn "No chat sessions to search"
                    continue
                fi

                local search_term
                search_term=$(ui_input "Search for:")
                if [[ -n "$search_term" ]]; then
                    echo ""
                    msg "Search results for: '$search_term'"
                    echo ""
                    grep -i -n --color=auto "$search_term" "$logs_dir"/chat_*.log 2>/dev/null || echo "No matches found"
                    echo ""
                    ui_pause
                fi
                ;;

            "Show statistics")
                if [[ $log_count -eq 0 ]]; then
                    warn "No chat sessions found"
                    continue
                fi

                clear 2>/dev/null || true
                ui_header "Chat History Statistics"
                echo ""

                local total_messages=$(grep -c "USER:" "$logs_dir"/chat_*.log 2>/dev/null || echo 0)
                local total_ai_responses=$(grep -c "AI:" "$logs_dir"/chat_*.log 2>/dev/null || echo 0)
                local oldest_log=$(ls -t "$logs_dir"/chat_*.log 2>/dev/null | tail -1)
                local newest_log=$(ls -t "$logs_dir"/chat_*.log 2>/dev/null | head -1)

                echo "Total sessions: $log_count"
                echo "Total user messages: $total_messages"
                echo "Total AI responses: $total_ai_responses"

                if [[ -n "$oldest_log" ]]; then
                    local oldest_date=$(basename "$oldest_log" | sed 's/chat_\(.*\)\.log/\1/' | sed 's/_/ /g')
                    echo "Oldest session: $oldest_date"
                fi

                if [[ -n "$newest_log" ]]; then
                    local newest_date=$(basename "$newest_log" | sed 's/chat_\(.*\)\.log/\1/' | sed 's/_/ /g')
                    echo "Latest session: $newest_date"
                fi

                local total_size=$(du -sh "$logs_dir" 2>/dev/null | cut -f1)
                echo "Total storage: $total_size"

                echo ""
                ui_pause
                ;;

            "Export all history")
                if [[ $log_count -eq 0 ]]; then
                    warn "No chat sessions to export"
                    continue
                fi

                local export_file
                export_file=$(ui_input "Export to file:" "$HOME/aiwb_history_export.txt")
                if [[ -n "$export_file" ]]; then
                    cat "$logs_dir"/chat_*.log > "$export_file" 2>/dev/null
                    success "History exported to: $export_file"
                fi
                ;;

            "Clear old logs")
                if [[ $log_count -eq 0 ]]; then
                    info "No logs to clear"
                    continue
                fi

                local days
                days=$(ui_input "Delete logs older than (days):" "30")
                if [[ -n "$days" ]] && [[ "$days" =~ ^[0-9]+$ ]]; then
                    if ui_confirm "Delete logs older than $days days?" "no"; then
                        local deleted=0
                        find "$logs_dir" -name "chat_*.log" -type f -mtime +$days -exec rm {} \; -exec echo {} \; | while read -r; do
                            ((deleted++))
                        done
                        success "Deleted old chat logs"
                    fi
                fi
                ;;

            "Back"|"")
                break
                ;;
        esac
    done
}

# Show cost breakdown
cmd_costs() {
    local workspace logs_dir usage_log
    workspace="$(get_workspace)"
    logs_dir="$workspace/logs"
    usage_log="$logs_dir/usage.jsonl"

    if [[ ! -f "$usage_log" ]]; then
        info "No usage data found"
        return 0
    fi

    ui_header "Cost Breakdown (Estimated)"

    echo "${DIM}Note: Costs are estimated based on token approximation and may differ from actual API costs.${RESET}"
    echo "${DIM}Check your API provider's dashboard for actual usage and billing.${RESET}"
    echo ""

    # Total costs
    local total
    total=$(jq -s 'map(.cost) | add' "$usage_log" 2>/dev/null || echo "0")
    total=$(printf "%.2f" "$total")
    echo "Total estimated: \$${total} USD"
    echo ""

    # By provider
    echo "By Provider:"
    jq -s 'group_by(.provider) | map({provider: .[0].provider, cost: (map(.cost) | add)}) | .[]' "$usage_log" 2>/dev/null | \
        jq -r '"\(.provider)\t$\(.cost | tonumber | . * 100 | round / 100)"' | column -t

    echo ""

    # By date
    echo "Recent activity:"
    jq -s 'sort_by(.timestamp) | reverse | limit(10; .[]) | "\(.timestamp | split("T")[0])\t\(.provider)\t$\(.cost | tonumber | . * 100 | round / 100)"' "$usage_log" 2>/dev/null | column -t
}

# System health check
cmd_doctor() {
    ui_header "System Health Check"

    # Check dependencies
    echo "Dependencies:"
    for cmd in bash jq curl git gum fzf age; do
        if have "$cmd"; then
            success "✓ $cmd installed"
        else
            warn "○ $cmd not installed (optional)" 2>/dev/null || echo "○ $cmd not installed (optional)"
        fi
    done

    echo ""

    # Check API keys
    echo "API Keys:"
    for provider in gemini claude openai groq xai; do
        if has_api_key "$provider"; then
            success "✓ $provider key configured"
        else
            info "○ $provider key not configured"
        fi
    done

    # Check GitHub token
    echo ""
    echo "GitHub Integration:"
    if has_github_token; then
        success "✓ GitHub token configured"
    else
        info "○ GitHub token not configured (run: aiwb github auth)"
    fi

    echo ""

    # Check workspace
    local workspace
    workspace="$(get_workspace)"
    echo "Workspace: $workspace"
    if [[ -d "$workspace" ]]; then
        success "✓ Workspace exists"
    else
        warn "Workspace not found"
    fi

    echo ""

    # Platform info
    echo "Platform:"
    echo "  OS: $(get_platform)"
    echo "  Arch: $(uname -m)"
    echo "  Shell: $SHELL"

    echo ""
    success "Health check complete"
}

# Overall status overview
cmd_status_overview() {
    ui_header "AIWB Status Overview"

    # Current configuration
    echo "Configuration:"
    echo "  Provider: $(config_get model_provider)"
    echo "  Model: $(config_get model_name)"
    echo "  Workspace: $(get_workspace)"
    echo ""

    # Mode states
    echo "Mode States:"
    echo "  Make - Model: ${MODE_MODEL_PROVIDER:-default} ${MODE_MODEL_NAME:-default}"
    echo "  Tweak - Model: ${MODE_MODEL_PROVIDER:-default} ${MODE_MODEL_NAME:-default}"
    echo "  Debug - Model: ${MODE_MODEL_PROVIDER:-default} ${MODE_MODEL_NAME:-default}"
    echo ""

    # Context
    echo "Global Context:"

    local context_summary=$(get_context_summary)
    echo "  Persistent: $context_summary"

    if [[ ${#MODE_UPLOADS[@]} -gt 0 ]]; then
        echo "  In-Memory:"
        for item in "${MODE_UPLOADS[@]}"; do
            echo "    - $item"
        done
    else
        echo "  In-Memory: (no files loaded)"
    fi
    echo ""

    # Costs
    local workspace logs_dir usage_log
    workspace="$(get_workspace)"
    logs_dir="$workspace/logs"
    usage_log="$logs_dir/usage.jsonl"

    if [[ -f "$usage_log" ]]; then
        echo "Estimated Costs (All Time):"
        echo "${DIM}  (Note: Estimates may differ from actual API costs)${RESET}"
        local total
        total=$(jq -s 'map(.cost) | add' "$usage_log" 2>/dev/null || echo "0")
        total=$(printf "%.2f" "$total")
        echo "  Total estimated: \$${total} USD"

        echo ""
        echo "  By Provider:"
        jq -s 'group_by(.provider) | map({provider: .[0].provider, cost: (map(.cost) | add)}) | .[]' "$usage_log" 2>/dev/null | \
            jq -r '"    \(.provider): $\(.cost | tonumber | . * 100 | round / 100)"'
    else
        echo "Costs:"
        echo "  No usage data yet"
    fi
    echo ""

    # Recent activity
    echo "Recent Activity:"
    if [[ -d "$workspace/outputs" ]]; then
        local recent
        recent=$(find "$workspace/outputs" -name "*.md" ! -name "*.feedback.md" -type f 2>/dev/null | sort -r | head -3)
        if [[ -n "$recent" ]]; then
            echo "$recent" | while read -r file; do
                local basename=$(basename "$file")
                local timestamp=$(stat -f%Sm -t "%Y-%m-%d %H:%M" "$file" 2>/dev/null || stat -c%y "$file" 2>/dev/null | cut -d'.' -f1)
                echo "  - $basename ($timestamp)"
            done
        else
            echo "  (no recent outputs)"
        fi
    else
        echo "  (no outputs yet)"
    fi
    echo ""
}

# Swarm mode command
cmd_swarm() {
    local action="${1:-menu}"

    case "$action" in
        menu|"")
            menu_swarm
            ;;
        status)
            ui_header "Swarm Mode Status"
            echo "Enabled: $SWARM_ENABLED"
            echo "Strategy: $SWARM_STRATEGY"
            echo "Workers: $SWARM_WORKERS"
            echo "Worker Provider: $SWARM_WORKER_PROVIDER"
            echo "Worker Model: $SWARM_WORKER_MODEL"
            echo "Aggregator Provider: $SWARM_AGGREGATOR_PROVIDER"
            echo "Aggregator Model: $SWARM_AGGREGATOR_MODEL"
            echo ""
            echo "Display: $(get_swarm_display)"
            ;;
        on|enable)
            if [[ "$SWARM_ENABLED" = "true" ]]; then
                info "Swarm mode is already enabled"
            else
                export SWARM_ENABLED="true"
                config_set "swarm.enabled" "true"
                success "Swarm mode ENABLED"
            fi
            ;;
        off|disable)
            if [[ "$SWARM_ENABLED" = "false" ]]; then
                info "Swarm mode is already disabled"
            else
                export SWARM_ENABLED="false"
                config_set "swarm.enabled" "false"
                msg "Swarm mode DISABLED"
            fi
            ;;
        toggle)
            swarm_toggle
            ;;
        *)
            warn "Unknown swarm action: $action"
            echo "Usage: /swarm [menu|status|on|off|toggle]"
            ;;
    esac
}

# Repo context command
cmd_repo() {
    local subcmd="${1:-status}"

    case "$subcmd" in
        status|"")
            if is_repo_mode; then
                ui_header "Repository Context"
                echo "Repository: ${AIWB_REPO_NAME}"
                echo "Path:       ${AIWB_REPO_PATH}"
                echo "Branch:     ${AIWB_REPO_BRANCH}"
                echo "Remote:     ${AIWB_REPO_REMOTE:-none}"
                echo ""
                if have git; then
                    echo "Status:"
                    git -C "$AIWB_REPO_PATH" status --short 2>/dev/null | head -10
                fi
            else
                info "No repository context active"
                echo ""
                echo "To enable repo mode:"
                echo "  1. Navigate to a git repository: cd /path/to/repo"
                echo "  2. Start AIWB: aiwb"
                echo ""
                echo "Or clone a repo: aiwb github clone owner/repo"
            fi
            ;;
        none|disable|off)
            AIWB_REPO_ENABLED=false
            AIWB_REPO_PATH=""
            AIWB_REPO_NAME=""
            success "Repository context disabled"
            ;;
        refresh|detect)
            detect_repo
            if is_repo_mode; then
                success "Detected repo: $AIWB_REPO_NAME ($AIWB_REPO_BRANCH)"
            else
                info "No git repository found in current directory"
            fi
            ;;
        *)
            echo "Usage: /repo [status|none|refresh]"
            echo ""
            echo "Commands:"
            echo "  status   Show current repo context (default)"
            echo "  none     Disable repo mode"
            echo "  refresh  Re-detect repository"
            ;;
    esac
}
