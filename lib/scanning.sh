#!/usr/bin/env bash
# ============================================================================
# lib/scanning.sh - Repository scanning and context building
# ============================================================================
# Extracted from main aiwb script during backend refactoring.
# Contains: build_repo_context, cmd_scanrepo, cmd_smartscan

# Build repository context automatically
build_repo_context() {
    local mode="${1:-selective}"
    local max_file_size=50000
    local context=""
    local file_count=0

    # Global array to track scanned files (for context persistence)
    declare -g -a SCANNED_FILES=()

    msg "Building $mode context for $(basename "$(pwd)")..."

    # Helper function to check if file is binary by extension
    is_binary_extension() {
        local file="$1"
        case "$file" in
            *.jpg|*.jpeg|*.png|*.gif|*.ico|*.svg|*.webp) return 0 ;;
            *.pdf|*.zip|*.tar|*.gz|*.bz2|*.xz|*.7z) return 0 ;;
            *.exe|*.dll|*.so|*.dylib|*.o|*.a) return 0 ;;
            *.mp4|*.mp3|*.avi|*.mov|*.wav) return 0 ;;
            *.woff|*.woff2|*.ttf|*.eot|*.otf) return 0 ;;
            *.class|*.jar|*.war|*.pyc|*.pyo) return 0 ;;
            *) return 1 ;;
        esac
    }

    if [[ "$mode" == "full" ]]; then
        # Full scan: all text files except in excluded dirs
        msg "Deep scan: reading all source files..."

        while IFS= read -r file; do
            if is_binary_extension "$file"; then
                continue
            fi

            local file_content
            file_content=$(head -c "$max_file_size" "$file" 2>/dev/null || true)
            if [[ -n "$file_content" ]]; then
                context+=$'\n'"--- FILE: $file ---"$'\n'
                context+="$file_content"$'\n'
                ((file_count++))
                SCANNED_FILES+=("$(realpath "$file" 2>/dev/null || echo "$file")")
            fi
        done < <(find . -type f \
            -not -path '*/.git/*' \
            -not -path '*/node_modules/*' \
            -not -path '*/dist/*' \
            -not -path '*/build/*' \
            -not -path '*/__pycache__/*' \
            -not -path '*/.next/*' \
            -not -path '*/vendor/*' \
            -not -path '*/target/*' \
            -not -path '*/.venv/*' \
            -not -path '*/venv/*' \
            2>/dev/null)

    else
        # Selective: key files only
        msg "Smart scan: reading key files..."

        # Config files
        for pattern in "package.json" "tsconfig.json" "vite.config.*" "*.config.js" "*.config.ts" "Cargo.toml" "go.mod" "requirements.txt" ".env.example"; do
            while IFS= read -r file; do
                local file_content
                file_content=$(head -c "$max_file_size" "$file" 2>/dev/null || true)
                if [[ -n "$file_content" ]]; then
                    context+=$'\n'"--- FILE: $file ---"$'\n'
                    context+="$file_content"$'\n'
                    ((file_count++))
                    SCANNED_FILES+=("$(realpath "$file" 2>/dev/null || echo "$file")")
                fi
            done < <(find . -maxdepth 2 -type f -name "$pattern" \
                -not -path '*/.git/*' \
                -not -path '*/node_modules/*' \
                2>/dev/null)
        done

        # Documentation
        for pattern in "README*" "CHANGELOG*" "LICENSE*"; do
            while IFS= read -r file; do
                local file_content
                file_content=$(head -c "$max_file_size" "$file" 2>/dev/null || true)
                if [[ -n "$file_content" ]]; then
                    context+=$'\n'"--- FILE: $file ---"$'\n'
                    context+="$file_content"$'\n'
                    ((file_count++))
                    SCANNED_FILES+=("$(realpath "$file" 2>/dev/null || echo "$file")")
                fi
            done < <(find . -maxdepth 2 -type f -name "$pattern" \
                -not -path '*/.git/*' \
                2>/dev/null)
        done

        # Main source files
        for pattern in "main.*" "index.*" "app.*" "App.*" "server.*" "__init__.py" "mod.rs"; do
            while IFS= read -r file; do
                if is_binary_extension "$file"; then
                    continue
                fi

                local file_content
                file_content=$(head -c "$max_file_size" "$file" 2>/dev/null || true)
                if [[ -n "$file_content" ]]; then
                    SCANNED_FILES+=("$(realpath "$file" 2>/dev/null || echo "$file")")
                    context+=$'\n'"--- FILE: $file ---"$'\n'
                    context+="$file_content"$'\n'
                    ((file_count++))
                fi
            done < <(find . -maxdepth 3 -type f -name "$pattern" \
                -not -path '*/.git/*' \
                -not -path '*/node_modules/*' \
                -not -path '*/dist/*' \
                2>/dev/null)
        done
    fi

    msg "Context built: $file_count files scanned"
    echo "$context"
}

# Scan repository - full deep scan
cmd_scanrepo() {
    ui_header "Full Repository Scan"

    # Always enable repo mode for current directory
    detect_repo

    echo "Folder: ${AIWB_REPO_NAME}"
    echo "Path: ${AIWB_REPO_PATH}"
    if [[ -n "$AIWB_REPO_REMOTE" ]]; then
        echo "Git: ${AIWB_REPO_BRANCH} (${AIWB_REPO_REMOTE})"
    else
        echo "Type: Local directory (not a git repository)"
    fi
    echo ""

    # Run security audit for git repositories
    if [[ -n "$AIWB_REPO_REMOTE" ]]; then
        if type validate_gitignore &>/dev/null; then
            validate_gitignore
            echo ""
        fi
        if type audit_git_exposure &>/dev/null; then
            audit_git_exposure
            echo ""
        fi
    fi

    echo "This will scan ALL source files in this folder."
    echo ""

    if ! ui_confirm "Proceed with full scan?" "yes"; then
        msg "Cancelled"
        return 0
    fi

    # Build full context
    local context
    context=$(build_repo_context "full")

    # Preflight cost estimation
    if ! preflight_estimate_cost "scan" "$context"; then
        return 0
    fi

    if [[ -z "$context" ]]; then
        warn "No files found to scan"
        return 1
    fi

    # Create analysis prompt
    local prompt="Analyze this repository and provide a comprehensive overview:

Repository: ${AIWB_REPO_NAME}
Branch: ${AIWB_REPO_BRANCH}

$context

Please provide:
1. Project type and purpose
2. Technology stack and dependencies
3. Architecture and key components
4. Main features and functionality
5. Code quality observations
6. Suggestions for improvements"

    # Get provider and model
    local provider model
    provider="$(config_get model_provider)"
    model="$(config_get model_name)"

    echo ""
    msg "Analyzing with $provider ($model)..."
    echo ""

    # Call API
    local analysis
    analysis=$(call_api "$prompt" "$provider" "$model")

    # Display results
    echo ""
    ui_header "Repository Analysis"
    echo "$analysis"
    echo ""

    # Save analysis
    local workspace output_dir
    workspace="$(get_workspace)"
    output_dir="$workspace/outputs"
    ensure_dir "$output_dir"

    local analysis_file="$output_dir/repo_analysis_$(date +%Y%m%d_%H%M%S).md"
    echo "$analysis" > "$analysis_file"

    success "Analysis saved to: $analysis_file"

    # Track usage
    track_usage "$provider" "$model" "$prompt" "$analysis"

    # Save to context state (if context_state functions are available)
    if type context_state_save_scan &>/dev/null; then
        local scan_file_count
        scan_file_count=$(echo "$context" | grep -c "^--- FILE:" || echo "0")
        context_state_save_scan "full" "$analysis_file" "$scan_file_count"

        if type context_state_add_file &>/dev/null && [[ ${#SCANNED_FILES[@]} -gt 0 ]]; then
            for scanned_file in "${SCANNED_FILES[@]}"; do
                context_state_add_file "$scanned_file" "scan" 2>/dev/null || true
            done

            if type context_state_load_into_mode &>/dev/null; then
                echo ""
                context_state_load_into_mode
            else
                msg "Context saved: ${#SCANNED_FILES[@]} source files + analysis (run /contextload to reload)"
            fi
        else
            msg "Context saved for future use (run /contextshow to view)"
        fi
    fi
}

# Smart scan - selective key files only
cmd_smartscan() {
    ui_header "Smart Repository Scan"

    # Always enable repo mode for current directory (works for ANY folder)
    detect_repo

    echo "Folder: ${AIWB_REPO_NAME}"
    echo "Path: ${AIWB_REPO_PATH}"
    if [[ -n "$AIWB_REPO_REMOTE" ]]; then
        echo "Git: ${AIWB_REPO_BRANCH} (${AIWB_REPO_REMOTE})"
    else
        echo "Type: Local directory (not a git repository)"
    fi
    echo ""

    # Run security audit for git repositories
    if [[ -n "$AIWB_REPO_REMOTE" ]]; then
        if type validate_gitignore &>/dev/null; then
            validate_gitignore
            echo ""
        fi
        if type audit_git_exposure &>/dev/null; then
            audit_git_exposure
            echo ""
        fi
    fi

    echo "This will scan configuration files, documentation, and main entry points."
    echo ""

    # Build selective context
    local context
    context=$(build_repo_context "selective")

    if [[ -z "$context" ]]; then
        warn "No key files found to scan"
        return 1
    fi

    # Preflight cost estimation
    if ! preflight_estimate_cost "smartscan" "$context"; then
        return 0
    fi

    # Create analysis prompt
    local prompt="Provide a quick overview of this folder based on key files:

Folder: ${AIWB_REPO_NAME}
${AIWB_REPO_BRANCH:+Branch: $AIWB_REPO_BRANCH}

$context

Please summarize:
1. Project type and main purpose
2. Key technologies used
3. Main dependencies
4. Entry points and structure"

    # Get provider and model
    local provider model
    provider="$(config_get model_provider)"
    model="$(config_get model_name)"

    echo ""
    msg "Analyzing with $provider ($model)..."
    echo ""

    # Call API
    local analysis
    analysis=$(call_api "$prompt" "$provider" "$model")

    # Display results
    echo ""
    ui_header "Quick Analysis"
    echo "$analysis"
    echo ""

    # Save analysis
    local workspace output_dir
    workspace="$(get_workspace)"
    output_dir="$workspace/outputs"
    ensure_dir "$output_dir"

    local analysis_file="$output_dir/smart_scan_$(date +%Y%m%d_%H%M%S).md"
    echo "$analysis" > "$analysis_file"

    success "Analysis saved to: $analysis_file"

    # Track usage
    track_usage "$provider" "$model" "$prompt" "$analysis"

    # Save to context state (if context_state functions are available)
    if type context_state_save_scan &>/dev/null; then
        local scan_file_count
        scan_file_count=$(echo "$context" | grep -c "^--- FILE:" || echo "0")
        context_state_save_scan "selective" "$analysis_file" "$scan_file_count"

        if type context_state_add_file &>/dev/null && [[ ${#SCANNED_FILES[@]} -gt 0 ]]; then
            for scanned_file in "${SCANNED_FILES[@]}"; do
                context_state_add_file "$scanned_file" "scan" 2>/dev/null || true
            done

            if type context_state_load_into_mode &>/dev/null; then
                echo ""
                context_state_load_into_mode
            else
                msg "Context saved: ${#SCANNED_FILES[@]} source files + analysis (run /contextload to reload)"
            fi
        else
            msg "Context saved for future use (run /contextshow to view)"
        fi
    fi
}
