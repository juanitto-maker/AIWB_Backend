# AIWB Quick Reference

A developer-facing map of where things live in the codebase. Use this to navigate quickly when debugging or adding features.

---

## Codebase Layout

```
aiwb                       — Main executable (~3,700 lines)
lib/
  api.sh                   — AI provider integrations (6 providers)
  modes.sh                 — /make, /tweak, /debug workflow engine
  github.sh                — GitHub/git operations
  security.sh              — API key management & encryption
  swarm.sh                 — Multi-agent swarm mode
  context_state.sh         — Persistent context state across sessions
  editor.sh                — Code editor integration
  chat_router.sh           — Intent detection & auto-routing
  ui.sh                    — Terminal UI (gum + plain fallback)
  error.sh                 — Error handling & diagnostics
  config.sh                — Configuration management
  common.sh                — Platform utilities, logging, JSON helpers
backend-poc.sh             — Headless backend entry point (JSON API + pipeline)
```

---

## Context & Uploads Handling

**Primary file:** `lib/modes.sh`

| Function | Location | Purpose |
|----------|----------|---------|
| `menu_uploads()` | modes.sh ~199 | Add files/directories/images interactively |
| `menu_file_browser()` | modes.sh ~244 | Filesystem browser for picking files |
| `menu_outputs_browser()` | modes.sh ~432 | Browse previously generated outputs |

**Global state:**
```bash
MODE_UPLOADS=()    # Array of context files/dirs (modes.sh ~18)
```

**Context embedding in prompt:**
```bash
# modes.sh ~645–668: builds === CONTEXT FILES === block
# - Individual files: full content
# - Directories: first 5 files, first 20 lines each
# - Images: separated for vision API
```

---

## Headless / Backend Mode

**Primary file:** `aiwb` (cmd_headless)

| Function | Location | Purpose |
|----------|----------|---------|
| `cmd_headless()` | aiwb ~3201 | Non-interactive pipeline runner |
| `_headless_copy_output()` | aiwb ~3182 | Copy output file to `--output` destination |

**Environment variable:** `AIWB_HEADLESS=1` — enables headless mode.

**Headless guards** (auto-resolve without blocking):
- `ui_input` → returns empty string
- `ui_confirm` → returns 0 (yes)
- `ui_choose` → returns first option
- `ui_pause` → no-op
- Cost confirmation → auto-confirm
- "What's next?" menu → skipped
- Verifier failure → non-fatal

**Timeout:**
- Default: 300s (`AIWB_HEADLESS_TIMEOUT` env var)
- Override: `--timeout <secs>` flag
- Exit code `124` on timeout; partial output still saved

See `docs/BACKEND_MODE.md` for full reference.

---

## Interrupt / Exit Handling

**Primary file:** `aiwb`

| Item | Location | Description |
|------|----------|-------------|
| `cleanup_on_interrupt()` | aiwb ~17 | SIGINT/TERM handler |
| `trap cleanup_on_interrupt INT TERM` | aiwb ~44 | Trap registration |

**Cleanup actions:**
- Kill background jobs and orphaned curl processes
- Remove `${TMPDIR:-/tmp}/aiwb_curl_*` temp files
- Exit code `130` (SIGINT convention)

---

## File Viewing / Display

**Primary file:** `lib/modes.sh`

| Function | Location | Purpose |
|----------|----------|---------|
| `menu_view_outputs()` | modes.sh ~540 | View generated outputs |

**Supporting locations:**
- `lib/ui.sh` ~250: `ui_info_box()` — boxed content display
- `lib/ui.sh` ~232: `ui_header()` — adaptive-width ruler header

---

## Menu Implementations

### /context menu
**File:** `aiwb` ~950 — `cmd_context()`

| Subcommand | Action |
|------------|--------|
| `add <path>` | Add file or directory to context |
| `list` | Show current context files |
| `remove <item>` | Remove from context |
| `clear` | Clear all context |

Also see `lib/context_state.sh` for persistent context across sessions.

### /models menu
**File:** `aiwb` ~1353 — `cmd_models()`

Options: provider, model, auto-estimate, confirm-before-generate, costs, budget, security.

### /make /tweak /debug modes
**File:** `lib/modes.sh` ~904 — `mode_loop()`

Workflow steps:
1. `prompt` — set text instructions
2. `instruct` — load from file
3. `model` — choose provider/model
4. `uploads` — add context files
5. `check` — configure verification AI
6. `status` — display current state
7. `run` — execute (shows cost estimate first)
8. View outputs

### /github menu
**File:** `lib/github.sh` — `cmd_github()`

Operations: status, sync, clone, add, commit, push, pull, fetch, branch management, issues, PRs, workflows, user info.

Notably: `github sync` — unified pull/push workflow (detects ahead/behind and handles all 4 sync scenarios).

### /swarm menu
**File:** `lib/swarm.sh` — `menu_swarm()`

| Setting | Default | Description |
|---------|---------|-------------|
| `SWARM_ENABLED` | false | On/off |
| `SWARM_STRATEGY` | auto | auto or manual |
| `SWARM_WORKERS` | 5 | Parallel worker count |
| `SWARM_WORKER_PROVIDER` | gemini | Worker model provider |
| `SWARM_AGGREGATOR_PROVIDER` | claude | Aggregator model provider |
| `SWARM_MIN_TOKENS` | 100 | Token threshold to activate |
| `SWARM_FORCE` | false | Force regardless of token count |

### /history menu
**File:** `aiwb` ~1497 — `cmd_history()`

Chat logs: `~/.aiwb/workspace/logs/chat_*.log`

### /costs menu
**File:** `aiwb` ~1525 — `cmd_costs()`

Shows total spent, per-provider breakdown, last 10 calls.
Source: `~/.aiwb/workspace/logs/usage.jsonl`

---

## Chat Intent Routing

**File:** `lib/chat_router.sh`

`detect_message_intent()` classifies natural language into:

| Intent | Example triggers | Action |
|--------|-----------------|--------|
| `scan` | "scan repo", "scan this" | Runs `/scanrepo` |
| `analyze` | "analyze this app", "review code" | AI analysis of codebase |
| `context` | "load context", "show context" | Context management |
| `swarm` | "enable swarm", "use swarm mode" | Swarm configuration |
| `status` | "show status", "check status" | Status display |
| `edit` | "implement", "add", "fix", "refactor" | Routes to `/tweak` mode |
| `generate` | "generate", "scaffold" | Routes to `/make` mode |
| `chat` | Questions, everything else | AI chat response |

---

## AI Output / API Streaming

**Primary file:** `aiwb`

| Function | Location | Purpose |
|----------|----------|---------|
| `handle_chat_message()` | aiwb ~534 | Main chat message handler |
| `copy_to_clipboard()` | aiwb ~491 | Post-response clipboard offer |

**Clipboard detection order:** `pbcopy` → `termux-clipboard-set` → `xclip` → `xsel` → `wl-copy`

---

## API & Provider Implementation

**File:** `lib/api.sh`

| Function | Location | Purpose |
|----------|----------|---------|
| `call_gemini()` | api.sh ~148 | Google Gemini API call |
| `call_claude()` | api.sh ~266 | Anthropic Claude API call |
| `call_openai()` | api.sh ~366 | OpenAI API call |
| `call_groq()` | api.sh ~486 | Groq API call |
| `call_xai()` | api.sh ~599 | xAI/Grok API call |
| `call_ollama()` | api.sh ~712 | Ollama local model call |
| `call_api()` | api.sh ~806 | Unified dispatcher |
| `estimate_tokens()` | api.sh ~127 | Token count estimate (chars/4) |
| `calculate_cost()` | api.sh ~935 | Cost calculation by provider |
| `display_api_error()` | api.sh ~12 | Detailed error display |
| `get_api_key()` | api.sh ~148 | Retrieve key for provider |
| `has_api_key()` | api.sh ~180 | Check if key exists |

**API endpoints:**

| Provider | Endpoint |
|----------|----------|
| Gemini | `https://generativelanguage.googleapis.com/v1beta/models` |
| Claude | `https://api.anthropic.com/v1/messages` |
| OpenAI | `https://api.openai.com/v1/chat/completions` |
| Groq | `https://api.groq.com/openai/v1/chat/completions` |
| xAI | `https://api.x.ai/v1/chat/completions` |
| Ollama | `http://localhost:11434/api/generate` |

**Timeouts:** 10s connect, 300s max request.

---

## Context State (Persistent)

**File:** `lib/context_state.sh`

Manages context that persists across sessions (loaded from `/scanrepo` or `/smartscan`).

| Function | Purpose |
|----------|---------|
| `context_state_exists()` | Check if saved context exists |
| `context_state_get()` | Read a field from context state |
| `context_state_list_files()` | List files in saved context |
| `context_state_load_into_mode()` | Load saved files into MODE_UPLOADS |
| `context_state_show()` | Display current context state |
| `context_state_estimate_tokens()` | Estimate tokens from saved context |

---

## Configuration & State Files

**Runtime location:** `~/.aiwb/`

| File | Purpose |
|------|---------|
| `config.json` | Provider, model, preferences (JSON) |
| `.aiwb.env` | API keys in bash `export` format (chmod 600) |
| `.keys.age` | Encrypted keys (optional, requires `age`) |
| `.session` | Current session state (JSON) |

**Workspace:** `~/.aiwb/workspace/`

| Path | Contents |
|------|----------|
| `outputs/` | Generated files (`task_YYYYMMDD_HHMMSS.md`) |
| `logs/chat_*.log` | Chat session logs (rotated) |
| `logs/usage.jsonl` | Cost tracking (JSONL) |
| `tasks/` | Task prompt files |
| `templates/` | Reusable workflow templates |
| `projects/` | Project workspaces |
| `history/` | Session history |
| `snapshots/` | Workspace snapshots |

---

## Key Global Variables

**`lib/modes.sh` ~13:**
```bash
MODE_CURRENT=""          # make | tweak | debug
MODE_PROMPT=""           # Text instructions
MODE_INSTRUCT_FILE=""    # Path to instruction file
MODE_MODEL_PROVIDER=""   # Provider (gemini, claude, etc.)
MODE_MODEL_NAME=""       # Specific model name
MODE_UPLOADS=()          # Array of context files/dirs
MODE_CHECK_PROVIDER=""   # Verification provider
MODE_CHECK_MODEL=""      # Verification model
MODE_CHECK_INSTRUCT=""   # Custom verification instructions
```

**`aiwb`:**
```bash
AIWB_IN_API_CALL=0       # True when inside an API call
AIWB_HEADLESS            # 1 = headless/non-interactive mode
AIWB_HEADLESS_TIMEOUT    # Pipeline timeout in seconds (default 300)
```

---

## Temp File Handling (Cross-Platform)

**File:** `lib/common.sh`

```bash
# Always use this instead of bare mktemp:
aiwb_mktemp [-t template] [-d]
# Respects $TMPDIR (needed for Termux where /tmp is read-only)

# Get the correct temp directory:
get_tmp_dir
# Returns $TMPDIR if set, otherwise /tmp

# Safe working directory access:
safe_cwd
# Returns current dir, falls back to $HOME or / if CWD vanished
```

---

## Error Codes

| Code | Meaning |
|------|---------|
| 0 | Success |
| 1 | General error |
| 2 | Command misuse |
| 3 | Missing dependency |
| 4 | Configuration error |
| 5 | API key error |
| 6 | API call failed |
| 7 | Network error |
| 8 | Authentication failed |
| 9 | Rate limit exceeded |
| 10 | File not found |
| 11 | Permission denied |
| 12 | Invalid input |
| 124 | Headless pipeline timeout |
| 130 | Interrupted (Ctrl+C / SIGINT) |

---

## Debug & Troubleshooting

```bash
# Enable debug output
AIWB_DEBUG=1 aiwb [command]

# View logs
ls ~/.aiwb/workspace/logs/
# chat_*.log     — conversation history
# usage.jsonl    — API usage & costs

# System health check
aiwb doctor
```

---

## Implementation Patterns

### Interrupt Handling
All API call sites should:
1. Check for exit code `130` from `call_api()`
2. Propagate `130` up the call stack
3. Avoid cleanup (handled by the global `cleanup_on_interrupt` trap)

### File Context Pattern
When embedding context in a prompt:
1. Read file with `cat "$file"` (or `head -20` for dirs)
2. Wrap in `=== CONTEXT FILES ===` block
3. Separate images for vision API
4. Estimate tokens before sending

### Menu Pattern
All interactive menus:
1. Use `ui_choose()` for selection (falls back to plain `read`)
2. Load state from global `MODE_*` variables
3. Update globals on changes
4. Return `0` on success, `130` on interrupt
5. Always include a "Back" option

### Headless Guard Pattern
For functions that block interactively:
```bash
my_interactive_function() {
    if [[ "${AIWB_HEADLESS:-0}" == "1" ]]; then
        # Provide a sensible non-interactive default
        return 0
    fi
    # ... normal interactive code ...
}
```

---

## File Locations Summary

| Feature | Primary File | Approx. Location |
|---------|-------------|-----------------|
| Context/Uploads | modes.sh | ~199, ~645 |
| Headless mode | aiwb | ~3182, ~3201 |
| Exit/cleanup | aiwb | ~17–44 |
| File viewing | modes.sh | ~540 |
| /context menu | aiwb | ~950 |
| /models menu | aiwb | ~1353 |
| /make mode | modes.sh | ~904 |
| /history menu | aiwb | ~1497 |
| /costs menu | aiwb | ~1525 |
| API calls | api.sh | ~148–855 |
| Instruct files | modes.sh | ~104 |
| External storage browse | modes.sh | ~213 |
| Error handling | error.sh | Full file |
| Config management | config.sh | Full file |
| Platform support | common.sh | Full file |
| UI components | ui.sh | Full file |
| Context state | context_state.sh | Full file |
| Chat routing | chat_router.sh | Full file |
| Editor integration | editor.sh | Full file |
| GitHub integration | github.sh | Full file |
| Swarm mode | swarm.sh | Full file |
| Security/keys | security.sh | Full file |
