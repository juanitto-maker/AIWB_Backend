# AIWB Backend Mode

**The why, what, and how of the AIWB_Backend refactoring.**

---

## Why This Refactoring Happened

The original AIworkbench was designed as an **interactive CLI tool**. Every function assumed a human at the keyboard: menus waited for user input, cost-confirmation dialogs blocked execution, the "what's next?" flow after generation required a keypress. This made AIWB completely unusable from:

- **Automation scripts** that want AI-generated output without a terminal
- **Bot platforms** (like Clide) that invoke tools programmatically via skill files
- **CI/CD pipelines** that need to run the Generator-Verifier loop unattended
- **Mobile bots** on Termux where the process is spawned by a task manager, not a shell

The `AIWB_Backend` fork surgically removes these interactive assumptions while **preserving full backward compatibility** for interactive users. The same `aiwb` binary works both ways — the headless path is activated only when `AIWB_HEADLESS=1` or the `aiwb headless` command is used.

---

## What Changed

### 1. `aiwb headless` — New Subcommand

A new top-level command that runs the full Generator-Verifier pipeline non-interactively:

```bash
aiwb headless \
  --mode <make|tweak|debug> \
  --prompt "text instructions"     # OR --instruct <file.md>
  --model <provider:model-name>    # e.g. gemini:gemini-2.5-flash
  --verifier <provider:model>      # optional verification AI
  --check-instruct <file.md>       # optional verifier instructions
  --context <file-or-dir>          # optional context to include
  --output <result.md>             # where to write the output
  --timeout <seconds>              # default: 300
```

All flags are optional except `--mode` and one of `--prompt`/`--instruct`.

**Exit codes:**
- `0` — success
- `1` — error (mode failed, missing args, API failure)
- `124` — timed out (watchdog killed the pipeline)
- `130` — interrupted (Ctrl+C / SIGTERM)

### 2. `AIWB_HEADLESS` Guards Throughout the Codebase

When `AIWB_HEADLESS=1`, all interactive UI functions auto-resolve instead of blocking:

| Function | Interactive behaviour | Headless behaviour |
|----------|-----------------------|--------------------|
| `ui_input` | Shows a prompt, waits for input | Returns empty string |
| `ui_confirm` | Shows yes/no dialog | Returns `0` (yes) |
| `ui_choose` | Shows a selection menu | Returns first option |
| `ui_pause` | "Press Enter to continue" | No-op |
| Cost confirmation dialog | Blocks until user confirms | Auto-confirms |
| "What's next?" menu (post-run) | Interactive menu | Skipped entirely |
| Verifier failure dialog | Blocks | Non-fatal, generator output still saved |

The flag is cleared at startup unless the invocation is literally `aiwb headless`, preventing leaked environment variables from silently disabling the TUI for interactive sessions.

### 3. `backend-poc.sh` — Dual-Mode Entry Point

A thin wrapper around AIWB that exposes two interfaces for external consumers:

**Mode 1 — Simple JSON API call:**
```bash
./backend-poc.sh '{"prompt":"Write a hello-world in Rust","provider":"gemini","model":"2.5-flash"}'
# → {"result":"...","provider":"gemini","model":"2.5-flash","status":"ok"}
```

No pipeline, no Generator-Verifier, no TUI. Pure input → output with JSON wrapping. Useful for quick integrations that only need single-turn AI calls.

**Mode 2 — Full pipeline:**
```bash
./backend-poc.sh --pipeline \
  --mode make \
  --instruct task.md \
  --model gemini:gemini-2.5-flash \
  --output result.md
```

This delegates to `aiwb headless` with `AIWB_HEADLESS=1`, running the full Generator-Verifier loop.

### 4. Termux / Android Safety Fixes

Several hardcoded assumptions broke on Android (Termux) where `/tmp` is read-only and the working directory can vanish when the app is backgrounded:

| Problem | Fix |
|---------|-----|
| `mktemp /tmp/aiwb_XXXX` fails on Android | New `aiwb_mktemp` helper respects `$TMPDIR` |
| `pwd` throws when CWD was deleted | `safe_cwd()` — falls back to `$HOME` or `/` |
| `cd` failure after bot spawn | CWD check at startup: `if ! pwd; then cd "$HOME"` |
| Cleanup `rm -f /tmp/aiwb_*` misses Termux temp files | Changed to `"${TMPDIR:-/tmp}"/aiwb_*` everywhere |

All 12 library files were updated to use `aiwb_mktemp` instead of bare `mktemp`.

### 5. Watchdog Timer

Headless runs can hang indefinitely if an API call stalls. The watchdog prevents this:

```
aiwb headless --timeout 120 ...
```

- A background process sleeps for `timeout` seconds, then sends `SIGUSR1` to the parent.
- The parent's `USR1` trap saves whatever output has been generated so far, then exits with code `124`.
- The watchdog is cancelled immediately if the pipeline finishes normally.
- Default timeout: `300` seconds (configurable via `AIWB_HEADLESS_TIMEOUT` env var).

### 6. UI Improvements (Interactive Mode)

While refactoring for headless, two interactive-mode improvements were made:

- **`ui_logo`**: Replaces the plain `ui_header "AIWB Interactive Chat"` with an ASCII art logo on chat startup and `/clear`.
- **`ui_header`**: Now adapts to terminal width, drawing a ruler-style divider that fits the current window.

---

## Clide Integration

**Clide** is a bot/automation platform that uses YAML skill files to invoke tools. The `aiwb_manager` skill drives AIWB as a backend:

```yaml
# aiwb_manager.yaml skill (simplified)
- name: aiwb_generate
  command: |
    aiwb headless \
      --mode make \
      --instruct "$INSTRUCT_FILE" \
      --model gemini:gemini-2.5-flash \
      --output "$OUTPUT_FILE"
```

Because `aiwb headless` exits cleanly with a file output and a meaningful exit code, the skill can:
- Read the output file and post it back to the user
- Check the exit code to detect failures
- Set `--timeout` to bound execution time
- Pass `--verifier` to enable the Generator-Verifier loop on demand

---

## CI/CD Integration

Example GitHub Actions usage:

```yaml
- name: Generate boilerplate
  run: |
    aiwb headless \
      --mode make \
      --prompt "Create a Dockerfile for a Python 3.12 FastAPI app" \
      --model gemini:gemini-2.5-flash \
      --output Dockerfile \
      --timeout 120
  env:
    GEMINI_API_KEY: ${{ secrets.GEMINI_API_KEY }}
```

---

## Headless Mode Reference

### Full flag reference

```
aiwb headless [flags]

Required:
  --mode <make|tweak|debug>    Workflow mode to run

One of (required):
  --prompt <text>              Inline instruction text
  --instruct <file>            Path to instruction file (.md or .txt)

Optional:
  --model <provider:name>      e.g. gemini:gemini-2.5-flash
  --provider <name>            Provider only (gemini, claude, openai, groq, xai)
  --model-name <name>          Model name only
  --verifier <provider:name>   Verification AI (enables Generator-Verifier loop)
  --check-instruct <file>      Custom instructions for the verifier
  --context <path>             File or directory to include as context
  --output <file>              Destination for the generated output
  --timeout <seconds>          Pipeline timeout (default: 300)
```

### Environment variables

| Variable | Default | Description |
|----------|---------|-------------|
| `AIWB_HEADLESS` | `0` | Set to `1` to enable headless mode (set automatically by `aiwb headless`) |
| `AIWB_HEADLESS_TIMEOUT` | `300` | Default timeout in seconds (overridden by `--timeout`) |
| `GEMINI_API_KEY` | — | Google Gemini API key |
| `ANTHROPIC_API_KEY` | — | Anthropic Claude API key |
| `OPENAI_API_KEY` | — | OpenAI API key |
| `GROQ_API_KEY` | — | Groq API key |
| `XAI_API_KEY` | — | xAI/Grok API key |

### Output location

When `--output` is provided, the generated file is copied there after the pipeline completes. If the pipeline times out, the partial output (if any) is still copied before exiting.

Without `--output`, the result is saved to the standard workspace location:
```
~/.aiwb/workspace/outputs/task_YYYYMMDD_HHMMSS.md
```

---

## backward Compatibility

All existing interactive behaviour is unchanged. The headless path is activated only by:
1. Running `aiwb headless ...` explicitly
2. Setting `AIWB_HEADLESS=1` in the environment before invoking `aiwb`

Any `AIWB_HEADLESS=1` in the caller's environment is **cleared** at startup unless the first argument is `headless`. This prevents a bot's environment variable from accidentally disabling the TUI for users who source the script or run `aiwb` interactively in the same shell.

---

## Files Changed in This Refactoring

| File | Changes |
|------|---------|
| `aiwb` | Added `cmd_headless()`, `_headless_copy_output()`, headless dispatch, CWD safety check, `AIWB_HEADLESS` env guard, `ui_logo` call on startup |
| `backend-poc.sh` | Rewritten with dual-mode (JSON API + `--pipeline` mode) |
| `lib/ui.sh` | Added `AIWB_HEADLESS` guards to `ui_input`, `ui_confirm`, `ui_choose`, `ui_pause`; added `ui_logo` ASCII art; adaptive `ui_header` |
| `lib/modes.sh` | Added headless guards: skip cost confirmation, non-fatal verifier failure, skip "what's next?" menu |
| `lib/common.sh` | Added `aiwb_mktemp`, `get_tmp_dir`, `safe_cwd` |
| `lib/config.sh` | Added `AIWB_HEADLESS_TIMEOUT` config key |
| `lib/api.sh` | Replaced all `mktemp` calls with `aiwb_mktemp` |
| `lib/context_state.sh` | Replaced `/tmp` with `aiwb_mktemp` |
| `lib/editor.sh` | Replaced `/tmp` with `aiwb_mktemp` |
| `lib/github.sh` | Replaced `/tmp` with `aiwb_mktemp` |
| `lib/security.sh` | Replaced `/tmp` with `aiwb_mktemp` |
| `lib/swarm.sh` | Replaced `/tmp` with `aiwb_mktemp` |
