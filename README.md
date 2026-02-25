# AIWB (AI Workbench)

> Tired of one-shot AI prompts that miss the mark? Stop wrestling with single models. **Start orchestrating them.**

AIWB is a command-line AI orchestration platform for developers who want to elevate their AI-driven workflows. Its signature **Generator-Verifier loop** turns a simple prompt into a sophisticated multi-stage collaboration between different AI models — and as of this refactor, it can also be driven **headlessly as a backend** by bots, CI pipelines, and automation tools.

<div align="center">

[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg?style=for-the-badge)](https://www.gnu.org/licenses/gpl-3.0)
[![Issues](https://img.shields.io/github/issues/juanitto-maker/AIworkbench?style=for-the-badge&color=brightgreen)](https://github.com/juanitto-maker/AIworkbench/issues)
[![Last Commit](https://img.shields.io/github/last-commit/juanitto-maker/AIworkbench?style=for-the-badge)](https://github.com/juanitto-maker/AIworkbench/commits/main)

</div>

---

## Why AIWB_Backend? (The Refactoring Story)

The original AIworkbench was an interactive CLI tool for developers in a terminal. It was excellent for that — but it was *only* that. Every piece of UI code assumed a live human at the keyboard, making it impossible for external systems to drive AIWB programmatically.

This fork (`AIWB_Backend`) breaks that assumption, transforming AIWB into a **reusable AI engine backend** that can serve:

- **Clide** — a bot/automation platform that orchestrates AI workflows via skills
- **CI/CD pipelines** — automated code generation, review, and debugging
- **Any script or service** — structured AI output without a terminal dependency

Key changes in this refactoring (see [docs/BACKEND_MODE.md](docs/BACKEND_MODE.md) for full details):

| Change | Why |
|--------|-----|
| `aiwb headless` command | Full Generator-Verifier pipeline with no interactive prompts |
| `AIWB_HEADLESS` guards in all UI functions | TUI auto-resolves without blocking in non-interactive environments |
| `backend-poc.sh` dual-mode entry point | JSON-in/JSON-out API call *and* full pipeline mode |
| `aiwb_mktemp` / `get_tmp_dir` utilities | Replaces hardcoded `/tmp` — broken on Android/Termux |
| `safe_cwd()` + startup CWD check | Survives spawning from bots where the working directory has vanished |
| `AIWB_HEADLESS_TIMEOUT` watchdog | Automatic timeout for unattended pipeline runs |

---

## The Core Concept: AI Collaboration

AIWB mimics a professional developer-reviewer team through its feedback loop:

```mermaid
graph TD
    subgraph AIWB Workflow
        A[User Prompt] --> B{Generator};
        B -- Drafts --> C[Code/Text Draft];
        C --> D{Verifier};
        D -- Critiques --> E[Feedback & Revisions];
        E --> F{AIWB Refines Prompt};
        F -- Instructs --> B;
    end
```

---

## Features at a Glance

| Feature | Description |
|:---|:---|
| **Generator-Verifier Loop** | Two-stage AI collaboration: one model generates, another critiques |
| **Mode-Based Workflows** | `/make`, `/tweak`, `/debug` — structured, multi-step AI workflows |
| **Headless / Backend Mode** | `aiwb headless` for bot/CI use with zero interactive dependencies |
| **JSON API Entry Point** | `backend-poc.sh` accepts JSON input, returns JSON output |
| **Multi-Provider Support** | Gemini, Claude, OpenAI, Groq, xAI/Grok, Ollama — switch on the fly |
| **Swarm Mode** | Multi-agent map-reduce processing for large codebases |
| **GitHub Integration** | Clone, commit, push, PR, issue management — all from the CLI |
| **Smart Context Management** | Upload files/dirs; persistent context state across sessions |
| **Chat-First Workflow** | Natural language intent detection — no slash commands required |
| **Cost Tracking** | Real-time token estimation and per-provider spending breakdown |
| **Secure Key Storage** | Optional `age`-encrypted API key storage |
| **Cross-Platform** | Linux, macOS, Android (Termux) — with graceful TUI fallbacks |

---

## Architecture Overview

```
aiwb  (main executable, ~3,700 lines)
├── lib/
│   ├── api.sh           — AI provider integrations (6 providers)
│   ├── modes.sh         — /make, /tweak, /debug workflows
│   ├── github.sh        — Full GitHub/git integration
│   ├── security.sh      — API key encryption & management
│   ├── swarm.sh         — Multi-agent swarm processing
│   ├── context_state.sh — Persistent context state across sessions
│   ├── editor.sh        — Code editor integration
│   ├── chat_router.sh   — Intent detection & auto-routing
│   ├── ui.sh            — Terminal UI (gum-powered with fallback)
│   ├── error.sh         — Error handling & diagnostics
│   ├── config.sh        — Configuration management
│   └── common.sh        — Cross-platform utilities & logging
├── backend-poc.sh        — Headless backend entry point
└── docs/                 — 40+ markdown documentation files
```

---

## Get Started in 3 Steps

### 1. Install AIWB

```bash
# One-line install (recommended)
curl -fsSL https://raw.githubusercontent.com/juanitto-maker/AIworkbench/main/install.sh | bash

# Manual install
git clone https://github.com/juanitto-maker/AIworkbench.git
cd AIworkbench && ./install.sh

# Termux (Android)
curl -fsSL https://raw.githubusercontent.com/juanitto-maker/AIworkbench/main/install-termux.sh | bash
```

### 2. Add to PATH

```bash
export PATH="$HOME/.local/bin:$PATH"
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc
```

### 3. Configure API Keys

```bash
aiwb           # Start interactive mode
> /keys        # Configure keys interactively

# Or from the command line
aiwb keys
```

---

## Quick Usage Examples

### Interactive Chat

```bash
aiwb                         # Start interactive mode
> /make                      # Generate code from scratch
> /quick Create a Python password generator
> /wizard                    # Guided beginner workflow
> /help                      # Show all commands
```

### Mode-Based Workflows

```bash
aiwb
> /make
make> prompt Create a REST API for user management
make> model          # Choose provider/model
make> uploads ./docs/ ./src/
make> check Focus on security and error handling
make> run            # Execute with cost estimate
```

### GitHub Integration

```bash
aiwb github status          # Git status with auto-fetch
aiwb github sync            # Unified pull/push workflow
aiwb github commit "msg"    # Commit changes
aiwb github push            # Push to remote
aiwb github pr create       # Create pull request
aiwb github issue create    # Create issue
```

### Headless / Backend Mode

For automation, CI pipelines, or bot integration:

```bash
# Full Generator-Verifier pipeline (no TUI)
aiwb headless \
  --mode make \
  --instruct prompt.md \
  --model gemini:gemini-2.5-flash \
  --verifier claude:claude-haiku-4-5-20251001 \
  --context ./src/ \
  --output result.md \
  --timeout 300

# JSON API — single call, JSON in → JSON out
./backend-poc.sh '{"prompt":"explain this code","provider":"gemini","model":"2.5-flash"}'
```

See [docs/BACKEND_MODE.md](docs/BACKEND_MODE.md) for the complete headless API reference.

### Configuration

```bash
aiwb keys        # Manage API keys
aiwb settings    # Configure provider/model preferences
aiwb costs       # View spending breakdown
aiwb doctor      # System health check
```

---

## Supported AI Providers

| Provider | Free Tier | Notable Models |
|----------|-----------|----------------|
| **Gemini** (Google) | Yes | gemini-2.5-flash, gemini-2.0-flash-lite, gemini-2.0-pro |
| **Claude** (Anthropic) | No | claude-haiku-4-5, claude-3.5-sonnet, claude-opus-4 |
| **OpenAI** | No | gpt-4o, gpt-4o-mini, o1, o3 |
| **Groq** | Yes | llama-3.3-70b, llama-4, mixtral-8x7b |
| **xAI/Grok** | Beta | grok-3, grok-2, grok-beta |
| **Ollama** | Local | Any locally installed model |

---

## Workspace Structure

```
~/.aiwb/
├── config.json              # Main configuration
├── .aiwb.env                # API keys (plaintext, chmod 600)
├── .keys.age                # Encrypted keys (optional, requires age)
├── .session                 # Session state
└── workspace/
    ├── outputs/             # Generated files (task_YYYYMMDD_HHMMSS.md)
    ├── logs/
    │   ├── chat_*.log       # Chat session logs
    │   └── usage.jsonl      # Cost tracking (JSONL)
    ├── tasks/               # Task prompt files
    ├── templates/           # Reusable prompt templates
    ├── projects/            # Project workspaces
    ├── history/             # Session history
    └── snapshots/           # Workspace snapshots
```

---

## Documentation

| Document | Description |
|----------|-------------|
| [QUICKSTART.md](QUICKSTART.md) | Get running in 5 minutes |
| [docs/BACKEND_MODE.md](docs/BACKEND_MODE.md) | Headless/backend mode — rationale, API, and integration guide |
| [docs/USAGE.md](docs/USAGE.md) | Full command and slash-command reference |
| [docs/WORKFLOW-GUIDE.md](docs/WORKFLOW-GUIDE.md) | Mode-based workflow guide |
| [docs/GITHUB_INTEGRATION.md](docs/GITHUB_INTEGRATION.md) | GitHub/git integration guide |
| [docs/SWARM_MODE_GUIDE.md](docs/SWARM_MODE_GUIDE.md) | Swarm mode documentation |
| [docs/CONTEXT_GUIDE.md](docs/CONTEXT_GUIDE.md) | Context management guide |
| [docs/ARCHITECTURE_ANALYSIS.md](docs/ARCHITECTURE_ANALYSIS.md) | Deep architecture analysis |
| [docs/CHANGELOG.md](docs/CHANGELOG.md) | Version history |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Future plans |

---

## For AI Assistants Working on This Codebase

Read `claude.md` before starting work. It describes the token-saving context-loading strategy:
- Focus on `/lib/**` and the main `aiwb` script for code changes
- Only read `/docs/**` when explicitly needed
- Prefer targeted file reads over bulk context loading

---

## Join the Crew & Support

This is an open-source project built by and for the community.

<a href="https://github.com/sponsors/juanitto-maker">
<img src="https://img.shields.io/static/v1?label=Sponsor&message=%E2%9D%A4&logo=GitHub&color=%23fe8e86" alt="Sponsor">
</a>
<a href="https://ko-fi.com/guardos">
<img src="https://img.shields.io/static/v1?label=Ko-fi&message=%E2%98%95&logo=ko-fi&color=%2329abe0" alt="Ko-fi">
</a>

---

This project is licensed under the **GPL-3.0 License** — see the [docs/LICENSE](docs/LICENSE) file for details.
