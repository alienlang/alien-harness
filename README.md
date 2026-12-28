# alien-harness

A 100% Pure-Alien (`.aln`) supervised multi-agent coding harness backed by
embedded AlienDB (Tier-2 `fdatasync` WAL, live BM25 full-text search, SIMD
cosine vector recall, and copy-on-write snapshot branching), speaking the open
Pi-compatible JSONL RPC protocol with native multi-provider HTTPS/TLS 1.3 SSE
streaming, workspace-confined coding tools, MCP client support, and an
authenticated read-only live web inspector.

## At a Glance

- **~98x lower resident memory than Node.js Pi CLI:** `4.3 MB` VmRSS (`4,308 kB`)
  vs. `424 MB` for Node.js, in a single `4.2 MB` static native x86-64 ELF64
  binary with zero external runtime dependencies.
- **~33x faster startup:** `25.0 ms` fresh DB startup (`25.5 ms` WAL reopen) to
  first `get_state` JSONL response vs. `842 ms` for Node.js.
- **Native multi-provider streaming LLM loop:** Built-in HTTPS/TLS 1.3 + SSE
  streaming adapters for Anthropic Messages, OpenAI Chat Completions (and
  OpenAI-compatible Ollama/vLLM servers), and Google Gemini, with real-time
  `text_delta`/`thinking_delta`/`tool_execution_*` RPC events, `steer`
  injection between tool rounds, automatic history compaction, and live AIMD
  429 failover.
- **11 built-in tools + native MCP client:** Workspace-confined `read`
  (bounded `fd-pread`), `write` (atomic, mode-preserving, `0600` new), `edit`
  (overlap-safe exact unique atomic replace preserving permissions), `grep`,
  and `find` (`*` and `**` globs), plus `bash` (runs in workspace with
  scrubbed provider API keys, native `proc-spawn-pgrp` process-group timeout/grandchild
  reaping, and streaming byte budget; not an OS container/chroot), 5
  first-class subagent/memory tools (`spawn_subagent` with bash-policy gating
  on commands, `send_message`, `list_subagents`, `stop_subagent`,
  `recall_memory`), and stateful JSON-RPC 2.0 MCP client support over both
  bounded-deadline stdio pipes and stateful Streamable HTTP/SSE.
- **Crash-safe supervision & time-travel AlienDB:** `one-for-one`,
  `rest-for-one`, and `one-for-all` strategies, non-blocking timer-actor
  exponential backoff, rolling restart budget escalation, durable isolated
  `db.branch` session forks/switches/diffs/3-way-merges/rewinds persisted
  across restarts in AlienDB WAL, and Hybrid BM25 + 64-dim SIMD cosine vector
  RRF recall (`24 us/query` BM25, `414 us/op` Tier-2 WAL + FTS + vector
  commit, `1.26 ms/cycle` live crash recovery).
- **Zero-dependency live inspector (`--ui web` / `--web-port`):** Built-in
  read-only HTTP server (`web.server` + XSS-safe `web.html` SSR + JSON API)
  enforcing strict loopback `Host` validation, CSPRNG bearer token
  authentication (`--web-token` or auto-generated `X-Inspector-Token`), and
  RFC 3986 percent-decoding for inspecting workers, events, branches, and
  hybrid recall.

## Quick Start

Requires an upstream [alienlang/alien](https://github.com/alienlang/alien)
checkout built at the commit pinned in `ALIEN_REV`.

```sh
# 1. Install immutable trusted git hooks
make ALIEN_DIR=/path/to/alien install-hooks

# 2. Build native binaries (strict-types pure checks + -O2 ACR ELF64)
make ALIEN_DIR=/path/to/alien build

# 3. Run full test suite (16/16 live self-tests on -O2 & 64 KiB GC + live RPC E2E)
make ALIEN_DIR=/path/to/alien test

# 4. Run microbenchmarks
make ALIEN_DIR=/path/to/alien bench
```

## Usage

### Offline Supervised RPC Mode (Default -- Zero Outbound Network Calls)

```sh
./build/alien-harness --mode rpc \
  --db /tmp/my-harness-db \
  --provider anthropic \
  --model claude-opus-4 \
  --failover-ladder "anthropic/claude-opus-4,openai/gpt-5,google/gemini-2.5-pro"
```

### Live Streaming LLM Coding Mode + Tools + MCP + Web Inspector

Live LLM inference is strictly opt-in (`--live-llm`, `--api-base`, or
`--api-key-env`) and fails closed when no API key is configured for the active
provider. File writes and shell execution are denied by default until
explicitly enabled (`--allow-write`, `--allow-bash`). `--web-port` validates
`1..65535` strictly and authenticates every endpoint with a CSPRNG bearer
token (`--web-token` or printed to stderr on startup):

```sh
ANTHROPIC_API_KEY=... ./build/alien-harness --mode rpc \
  --live-llm \
  --provider anthropic \
  --model claude-opus-4 \
  --workspace /path/to/project \
  --allow-write --allow-bash \
  --mcp-stdio "tools=/path/to/mcp-server" \
  --mcp-env CUSTOM_MCP_TOKEN \
  --mcp-timeout-ms 15000 \
  --web-port 8080
```

Additional MCP options:
- `--mcp-stdio "name=cmd arg..."` (repeatable): Connect a persistent stdio MCP
  server under the explicit `/usr/bin/env -i` allowlist.
- `--mcp-http "name=https://..."` (repeatable): Connect a Streamable HTTP/SSE
  MCP server (`2025-03-26`).
- `--mcp-env <KEY>` (repeatable): Pass the named host environment variable into
  every stdio MCP server (note: `--mcp-env` values are shared across all
  configured stdio MCP servers, and any variable matching `--api-key-env` is
  always excluded).
- `--mcp-timeout-ms <ms>` (default `15000`): Per-request timeout for MCP tool
  discovery and execution.

Local OpenAI-compatible servers (Ollama, vLLM, LiteLLM):

```sh
OLLAMA_API_KEY=local ./build/alien-harness --mode rpc \
  --api-base http://127.0.0.1:11434 \
  --provider ollama \
  --model qwen2.5-coder \
  --workspace /path/to/project
```

Note on child process isolation: file tools (`read`, `write`, `edit`, `grep`,
`find`) traverse the pinned workspace root directory descriptor strictly via
`openat(O_DIRECTORY|O_NOFOLLOW)` (failing closed at startup if the root cannot
be pinned) and refuse symlinks inside the workspace. Exact mode restoration for umask-masked bits runs `fd-fchmod` directly on the
open temp descriptor (never reopening a mutable pathname, immune to pathname
TOCTOU, restrictive umasks, and Linux Yama `ptrace_scope=1`), and `bash` verifies
`cd -P` landed on the exact pinned workspace `(dev, ino)` before executing any
command. `bash`, `spawn_subagent` with `command`, `/spawn` subprocesses, and
stdio MCP servers launch under an explicit `/usr/bin/env -i` environment
allowlist so no provider API keys (standard or custom `--api-key-env`) are
inherited. Because `bash` runs as a same-UID child without an OS
container/namespace, run inside a VM or container when untrusted commands must
not inspect same-UID `/proc` entries.

### Configurable Host Extension Keys

Every RPC host can bind its own widget and call-protocol identifiers without
patching the binary:

- `--lanes-widget-key <key>` (default `alien.harness.lanes.v1`)
- `--activity-widget-key <key>` (default `alien.harness.activity.v1`)
- `--call-protocol <proto>` (default `alien:call:v1`)
- `--source <name>` (default `alien-harness`)

### Interactive Slash Commands (via `prompt` RPC)

- `/fleet`: Show live supervised workers, provider health, locks, and WAL stats.
- `/spawn <name> [strategy] [cmd ...]`: Spawn a supervised green actor or
  streaming OS subprocess (`one-for-one`, `rest-for-one`, `one-for-all`).
- `/stop <name>`: Stop a supervised worker cleanly and release its leased tasks.
- `/reset <name>`: Reset an escalated worker or clear a post-reboot
  `stopping_unconfirmed` subprocess row.
- `/crash <name> [reason]`: Inject a fault into an actor worker (`provider_429`,
  `oom`, etc.) to test recovery and AIMD failover.
- `/msg <to> <topic> <body...>`: Post a durable local mailbox message or
  `remote:<peer>` outbox message.
- `/note <ns> <key> <text...>`: Save a durable blackboard note indexed live in
  BM25 FTS and the 64-dim SIMD cosine vector index.
- `/recall <query...>`: Run BM25 full-text recall over blackboard notes.
- `/recall-hybrid <query...>`: Run Hybrid BM25 + SIMD Cosine Vector RRF recall
  (catches morphological and fuzzy lexical variants alongside exact terms).
- `/lock acquire <name> <holder>` / `/lock release <name> <holder> <epoch>`:
  Acquire or release an atomic fenced AlienDB lock.
- `/checkpoint [branch]`: Trigger an AlienDB WAL checkpoint (`E -> E+1`) and
  commit an immutable snapshot revision onto the active branch (defaults to
  active branch; refuses to overwrite a non-active branch).
- `/fork <new-branch> [parent]`: Create an isolated, durable copy-on-write
  session branch (defaults `parent` to the active branch and auto-saves any
  dirty active notes in one atomic WAL transaction).
- `/switch <branch>`: Checkpoint the current branch and restore `<branch>`
  into the live blackboard and FTS/vector indexes.
- `/branches`: List all persisted copy-on-write session branches and their head LSNs.
- `/diff <branch-a> <branch-b>`: Show row-level inserted/updated/deleted counts.
- `/merge <base> <ours> <theirs> [target]`: Perform a 3-way row-level merge of
  `<ours>` and `<theirs>` via `<base>` onto `<target>` (default `<ours>`) and
  apply atomically to the live database.
- `/rewind <branch> <lsn>`: Restore `<branch>`'s historical blackboard snapshot
  as of `lsn` directly into the live database and indexes.
- `/mcp`: List connected MCP servers and discovered tool counts.

## Subprocess Lifecycle Semantics

- Killing a subprocess wrapper actor via `/stop` or orderly shutdown
  terminates and reaps its direct `proc-spawn` child process cleanly.
  Grandchildren spawned by wrapper shell scripts can survive unless those
  scripts use `exec` (full process-group kill requires upstream Alien runtime
  support). After an unclean parent `SIGKILL`, boot reconciliation marks
  previously running subprocesses `stopping_unconfirmed` (blocking duplicate
  starts until the operator explicitly clears the row with `/reset <name>`).
  `/crash` and actor task dispatch explicitly reject subprocess workers.

## Architecture

See [docs/architecture.md](docs/architecture.md) for module boundaries,
durability invariants, streaming wire codecs, and test coverage (`T1` through
`T16`).

## License

MIT. See [LICENSE](LICENSE).
