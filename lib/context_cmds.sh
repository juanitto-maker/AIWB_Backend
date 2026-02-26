#!/usr/bin/env bash
# ============================================================================
# lib/context_cmds.sh - Context management commands
# ============================================================================
# Extracted from main aiwb script during backend refactoring.
# Contains: cmd_contextload, cmd_contextsave, cmd_contextshow,
#           cmd_contextclear, cmd_contextrefresh, cmd_contextremove,
#           cmd_context (interactive menu)

# Load saved context into current session
cmd_contextload() {
    local workspace
    workspace=$(get_workspace)

    if ! context_state_exists; then
        warn "No saved context found"
        echo ""
        info "Tip: Run /scanrepo or /smartscan to build context first"
        return 1
    fi

    # Check age and warn if stale
    context_state_check_age

    # Show what will be loaded
    echo ""
    context_state_show
    echo ""

    # Preflight cost estimation
    if ! preflight_estimate_cost "load"; then
        return 0
    fi

    # Load context files into MODE_UPLOADS
    context_state_load_into_mode

    # Show cost footer after loading
    local tokens
    tokens=$(context_state_estimate_tokens)
    if [[ $tokens -gt 0 ]]; then
        local provider model estimated_cost
        provider="$(config_get model_provider)"
        model="$(config_get model_name)"
        estimated_cost=$(calculate_cost "$provider" "$model" "$tokens" "$((tokens / 10))")

        echo ""
        echo "${DIM}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
        echo "${DIM}  Context loaded: ~${tokens} tokens${RESET}"
        echo "${DIM}  Estimated cost per use: ~\$${estimated_cost} USD${RESET}"
        echo "${DIM}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
    fi

    echo ""
    success "Context loaded. Use /make, /debug, or /tweak to use it."
}

# Save current context (MODE_UPLOADS) to state file
cmd_contextsave() {
    if [[ ${#MODE_UPLOADS[@]} -eq 0 ]]; then
        warn "No files in context to save"
        echo ""
        info "Tip: Use /context to add files, or run /scanrepo first"
        return 1
    fi

    # Save MODE_UPLOADS to context state
    context_state_save_from_mode

    # Show summary
    echo ""
    context_state_show
}

# Display current context state
cmd_contextshow() {
    if ! context_state_exists; then
        warn "No active context state"
        echo ""
        info "Tip: Run /scanrepo or add files with /context to create context"
        return 1
    fi

    context_state_show

    # Also check size
    echo ""
    context_state_check_size
}

# Clear all context and start fresh
cmd_contextclear() {
    if ! context_state_exists && [[ ${#MODE_UPLOADS[@]} -eq 0 ]] && [[ -z "$MODE_PROMPT" ]] && [[ -z "$MODE_INSTRUCT_FILE" ]]; then
        warn "No context to clear"
        return 0
    fi

    # Show what will be cleared
    warn "This will clear:"
    echo "   • All context files (persistent and in-memory)"
    echo "   • Conversation history"
    echo "   • Scan results"
    echo "   • Mode prompts and instructions"
    echo "   • Check/verify settings"

    # Show current context
    local total_items=0
    if [[ ${#MODE_UPLOADS[@]} -gt 0 ]]; then
        echo ""
        echo "   In-memory context ($([[ ${#MODE_UPLOADS[@]} -gt 0 ]] && echo ${#MODE_UPLOADS[@]} || echo 0) file(s)):"
        for item in "${MODE_UPLOADS[@]}"; do
            echo "     - $(basename "$item")"
            ((total_items++))
        done
    fi

    if context_state_exists; then
        local persistent_count=$(context_state_get "context_files | length" 2>/dev/null || echo "0")
        if [[ "$persistent_count" != "0" && "$persistent_count" != "null" ]]; then
            echo ""
            echo "   Persistent context ($persistent_count file(s))"
            ((total_items+=persistent_count))
        fi
    fi

    echo ""
    echo "   Total items to clear: $total_items"
    echo ""

    if ! ui_confirm "Clear all context?" "no"; then
        msg "Cancelled"
        return 0
    fi

    # Clear persistent context state
    if context_state_exists; then
        context_state_clear
    fi

    # Clear all MODE state variables using centralized function
    clear_all_mode_state

    success "All context cleared successfully"
    info "You can now start fresh or load new context"
}

# Re-scan repository and update context
cmd_contextrefresh() {
    echo "🔄 Refreshing context..."
    echo ""

    # Detect current scan type from context state
    local scan_type="full"

    if context_state_exists; then
        scan_type=$(context_state_get "last_scan.type")
        if [[ -z "$scan_type" || "$scan_type" == "null" ]]; then
            scan_type="full"
        fi
    fi

    echo "Previous scan type: $scan_type"
    echo ""

    # Prompt for scan type
    if $GUM_AVAILABLE; then
        scan_type=$(gum choose "full" "selective" --header "Choose scan type:")
    else
        echo "Choose scan type:"
        echo "  1) full     - Scan entire repository"
        echo "  2) selective - Scan key files only"
        read -p "Enter choice [1-2]: " -r choice
        case "$choice" in
            1) scan_type="full" ;;
            2) scan_type="selective" ;;
            *) scan_type="full" ;;
        esac
    fi

    # Clear old context first (completely)
    if context_state_exists; then
        context_state_clear
    fi
    clear_all_mode_state

    # Run appropriate scan
    if [[ "$scan_type" == "selective" ]]; then
        cmd_smartscan
    else
        cmd_scanrepo
    fi

    echo ""
    success "Context refreshed"
    context_state_show
}

# Remove specific file from context
cmd_contextremove() {
    if ! context_state_exists; then
        warn "No context to remove from"
        return 1
    fi

    # Get list of context files
    local files
    mapfile -t files < <(context_state_list_files)

    if [[ ${#files[@]} -eq 0 ]]; then
        warn "No files in context"
        return 1
    fi

    # Interactive selection
    local file_to_remove

    if $GUM_AVAILABLE; then
        file_to_remove=$(printf '%s\n' "${files[@]}" | gum filter --placeholder "Select file to remove")
    else
        echo "Files in context:"
        local i=1
        for file in "${files[@]}"; do
            echo "  $i) $file"
            ((i++))
        done
        echo ""
        read -p "Enter number to remove: " -r choice
        file_to_remove="${files[$((choice-1))]}"
    fi

    if [[ -z "$file_to_remove" ]]; then
        msg "Cancelled"
        return 0
    fi

    # Remove from context state
    context_state_remove_file "$file_to_remove"

    # Also remove from MODE_UPLOADS if present
    local new_uploads=()
    for file in "${MODE_UPLOADS[@]}"; do
        if [[ "$file" != "$file_to_remove" ]]; then
            new_uploads+=("$file")
        fi
    done
    MODE_UPLOADS=("${new_uploads[@]}")

    success "Removed: $file_to_remove"
}

# Context management - interactive menu
cmd_context() {
    while true; do
        local context_count=${#MODE_UPLOADS[@]}

        # Also check persistent context
        local persistent_count=0
        local has_scan=false
        if type context_state_exists &>/dev/null && context_state_exists; then
            persistent_count=$(context_state_get "context_files" 2>/dev/null | jq 'length' 2>/dev/null || echo 0)
            local scan_file
            scan_file=$(context_state_get "last_scan.output_file" 2>/dev/null)
            [[ -n "$scan_file" && -f "$scan_file" ]] && has_scan=true
        fi

        local total_context=$((context_count + persistent_count))
        local context_display="$context_count in-memory"
        if [[ $persistent_count -gt 0 ]] || [[ "$has_scan" == "true" ]]; then
            context_display="$context_count in-memory, $persistent_count saved"
            if [[ "$has_scan" == "true" ]]; then
                context_display="$context_display + scan"
            fi
        fi

        local choice
        choice=$(ui_choose "Context Manager ($context_display)" \
            "Add files/directories" \
            "List current context (in-memory)" \
            "Show persistent context (saved state)" \
            "Load persistent context into memory" \
            "Save in-memory context to persistent state" \
            "Remove from in-memory context" \
            "Clear all context" \
            "Back")

        case "$choice" in
            "Add files/directories")
                menu_uploads
                ;;
            "List current context (in-memory)")
                echo ""
                echo "In-Memory Context (MODE_UPLOADS):"
                echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
                if [[ ${#MODE_UPLOADS[@]} -gt 0 ]]; then
                    for item in "${MODE_UPLOADS[@]}"; do
                        if [[ -f "$item" ]]; then
                            local size=$(stat -f%z "$item" 2>/dev/null || stat -c%s "$item" 2>/dev/null || echo 0)
                            local size_kb=$((size / 1024))
                            if is_image_file "$item"; then
                                echo "  - [IMAGE] $item (${size_kb} KB)"
                            else
                                echo "  - [FILE] $item (${size_kb} KB)"
                            fi
                        elif [[ -d "$item" ]]; then
                            local count=$(find "$item" -type f 2>/dev/null | wc -l | tr -d ' ')
                            echo "  - [DIR] $item/ ($count files)"
                        fi
                    done
                    echo ""
                    echo "Total: ${#MODE_UPLOADS[@]} item(s) in memory"
                else
                    echo "  (no in-memory context files)"
                    echo ""
                    echo "To add context: /context > Add files/directories"
                    echo "   Or load from saved state: /context > Load persistent context"
                fi
                echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
                ui_pause
                ;;
            "Show persistent context (saved state)")
                echo ""
                if type context_state_show &>/dev/null; then
                    context_state_show
                else
                    warn "Context persistence not available"
                fi
                echo ""
                ui_pause
                ;;
            "Load persistent context into memory")
                if type context_state_load_into_mode &>/dev/null; then
                    echo ""
                    context_state_load_into_mode
                    echo ""
                    ui_pause
                else
                    warn "Context persistence not available"
                fi
                ;;
            "Save in-memory context to persistent state")
                if type context_state_save_from_mode &>/dev/null; then
                    echo ""
                    echo "Saving in-memory context to persistent state..."
                    context_state_save_from_mode
                    echo ""
                    ui_pause
                else
                    warn "Context persistence not available"
                fi
                ;;
            "Remove from in-memory context")
                if [[ ${#MODE_UPLOADS[@]} -eq 0 ]]; then
                    warn "No in-memory context files to remove"
                else
                    local items=()
                    for item in "${MODE_UPLOADS[@]}"; do
                        items+=("$item")
                    done
                    items+=("Back")

                    local to_remove
                    to_remove=$(ui_choose "Select file to remove" "${items[@]}")

                    if [[ -n "$to_remove" ]] && [[ "$to_remove" != "Back" ]]; then
                        local new_uploads=()
                        for upload in "${MODE_UPLOADS[@]}"; do
                            if [[ "$upload" != "$to_remove" ]]; then
                                new_uploads+=("$upload")
                            fi
                        done
                        MODE_UPLOADS=("${new_uploads[@]}")
                        success "Removed from in-memory context: $to_remove"
                    fi
                fi
                ;;
            "Clear all context")
                if [[ ${#MODE_UPLOADS[@]} -gt 0 ]] || [[ $persistent_count -gt 0 ]]; then
                    local choices=()
                    [[ ${#MODE_UPLOADS[@]} -gt 0 ]] && choices+=("Clear in-memory context only")
                    if type context_state_exists &>/dev/null && context_state_exists; then
                        choices+=("Clear persistent context only")
                        choices+=("Clear ALL (recommended)")
                    fi
                    choices+=("Cancel")

                    local clear_choice
                    clear_choice=$(ui_choose "What to clear?" "${choices[@]}")

                    case "$clear_choice" in
                        "Clear in-memory context only")
                            clear_all_mode_state
                            success "In-memory context and mode state cleared"
                            warn "Note: Persistent context still exists. Use 'Clear ALL' for complete clearing."
                            ;;
                        "Clear persistent context only")
                            if type context_state_clear &>/dev/null; then
                                context_state_clear
                            fi
                            warn "Note: In-memory context still loaded. Use 'Clear ALL' for complete clearing."
                            ;;
                        "Clear ALL (recommended)")
                            if type context_state_clear &>/dev/null && context_state_exists; then
                                context_state_clear
                            fi
                            clear_all_mode_state
                            success "All context cleared successfully (persistent + in-memory)"
                            info "You can now start fresh or load new context"
                            ;;
                    esac
                else
                    info "Context is already empty"
                fi
                ;;
            "Back"|"")
                break
                ;;
        esac
    done
}
