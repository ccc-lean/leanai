# agent: A Claude Code / opencode-style Coding Agent

[English](README.md) | [繁體中文](README.tw.md)

A command-line coding assistant written in pure Lean. It talks to LLMs over OpenAI-compatible chat-completions APIs (HTTPS via the vendored `leanweb/` client, TLS by rustls) and lets the model use tools — running shell commands, reading and writing files, listing directories — to complete tasks in your repository.

## Providers (verified live)

| Provider | Environment variable | Endpoint | Default model |
|---|---|---|---|
| `nvidia` | `NVIDIA_API_KEY` | `https://integrate.api.nvidia.com/v1/chat/completions` | `z-ai/glm-5.3-flash` (reasoning model) |
| `minimax` | `MINIMAX_API_KEY` | `https://api.minimax.chat/v1/text/chatcompletion_v2` | `MiniMax-M3` |

Overrides: `--provider`, `--model`, `AGENT_PROVIDER`, `AGENT_MODEL`. The provider is auto-selected from whichever key is set when neither flag is given.

## Tools

| Tool | Arguments | Confirmation |
|---|---|---|
| `bash` | `{"command": "..."}` | required (`-y` / `AGENT_AUTO_APPROVE=1` to skip) |
| `read_file` | `{"path": "..."}` | not required (read-only) |
| `write_file` | `{"path": "...", "content": "..."}` | required |
| `list_dir` | `{"path": "."}` | not required |

The model requests a tool by emitting a fenced block in its reply:

````
```agent-tool
{"name": "bash", "args": {"command": "ls -la"}}
```
````

The agent executes it, feeds the result back, and repeats (up to 10 turns) until the model produces a final answer without a tool call. Tool output is truncated before being sent back.

## Usage

```bash
# from the repository root (TLS backend needed once: sh leanweb/tls/build.sh)
lake build agent

lake exe agent                        # interactive REPL (/help /reset /exit)
lake exe agent "列出 model/agent/ 目錄裡有哪些檔案"   # one-shot mode (tools still available)
lake exe agent --provider minimax -y "..."
```

## Programmatic API

All front ends (REPL, one-shot, JSON Lines) go through one API in `Agent/Api.lean`.

**From Lean** (`import Agent`):

```lean
let p ← Agent.resolveProvider none none
let r ← Agent.run {
  prompt := "列出 model/agent/ 目錄",
  provider := p,
  approve := Agent.approveAll,          -- default denies bash / write_file
  onEvent := fun _ => pure () }         -- progress events, optional
IO.println r.text
-- multi-turn: pass r.history as the next Request.history
```

**From any language** (JSON Lines over stdin/stdout):

```bash
printf '%s\n' '{"prompt":"列出 model/agent/ 目錄","auto":true}' | lake exe agent --jsonl
```

Each request is one JSON object on one line: `prompt` (required), optional `provider`, `model`, `auto` (default `false`: tools that need confirmation are denied, since there is no interactive prompt), and `history` (from a previous response, for multi-turn). Each response is one line: `{"ok": true, "text", "history", "tools"}` or `{"ok": false, "error"}`. `--provider`/`--model`/`-y` given on the command line act as defaults.

## Tests

```bash
# from the repository root
lake env lean --run model/agent/tests/Check.lean   # offline: providers, request/response parsing, tool-call parsing, tools
```

Live API calls are exercised manually with your own keys (`lake exe agent "..."`); CI only runs the offline suite plus a `--help` smoke test.

## Limitations

- One tool call per turn; no parallel tool calls, no streaming output.
- The full conversation history is sent on every request (no context compaction).
- Model behavior depends on the provider's prompt-following; the `agent-tool` protocol is plain text, so a misbehaving model may need a stronger model or a retry.
