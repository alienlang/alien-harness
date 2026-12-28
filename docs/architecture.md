# Architecture

`alien-harness` is structured into ten Pure-Alien (`.aln`) modules under
`src/` plus a standalone live RPC end-to-end test in `tests/rpc_e2e_test.aln`.

## Module Boundaries

- `src/alien_harness/schema.aln` (`--caps none --strict-types`):
  - Eight AlienDB table definitions (`workers`, `tasks`, `mailbox`,
    `blackboard`, `locks`, `events`, `branch_revs`, `branch_meta`) and strict
    row codecs.
  - Configurable provider failover ladder parser with `(provider, model)`
    deduplication, reserved internal lock-namespace predicates (`aimd:*`,
    `provider:*`), and persisted AIMD streak codecs.
- `src/alien_harness/rpc_wire.aln` (`--caps none --strict-types`):
  - Open Pi-compatible JSONL RPC parser and serializer covering `get_state`,
    `get_commands` (18 slash commands), `prompt`, `steer`, `follow_up`,
    `abort`, `compact`, `set_model`, `set_thinking_level`, `get_entries`
    (with RFC 3339 / ISO 8601 UTC timestamps), `clear_queue`, and
    `extension_ui_response`.
  - Streaming assistant event frames (`thinking_start`/`thinking_delta`/
    `thinking_end` and `text_start`/`text_delta`/`text_end` on separate
    `contentIndex` blocks, structured JSON `args` and Pi `AgentToolResult`
    in `tool_execution_start`/`tool_execution_end`, and real token usage
    counts) plus configurable host extension frames (`lanes`, `activity`,
    `ask_user`, `report_status`, `send_message`).
- `src/alien_harness/memory_ext.aln` (`--caps none --strict-types`):
  - Deterministic 64-dimensional trigram + word-token dense embedding using
    Alien's SIMD `f32-vec-dot`/`f32-vec-scale` normalization, indexed into
    AlienDB's AVX2/NEON `db.vector/FlatVecIndex` (`VecDistCosine`) and merged
    with BM25 hits via Reciprocal Rank Fusion (RRF, `k = 60`).
  - Copy-on-write session branch manager (`BranchSet`) over AlienDB's
    persistent `db.branch` (O(1) structural-sharing in-memory forks and
    O(log H) in-memory `branch-as-of` lookup; durable harness `/fork`,
    `/switch`, `/merge`, and `/rewind` serialize bounded `<= 256 KiB`
    UTF-8-safe snapshot chunks in one atomic WAL-fenced transaction with
    32-revision per-branch retention and causal LSN-ordered reopen).
- `src/alien_harness/store.aln` (`--acr`):
  - Single-writer durable actor owning an embedded `DurableTier2Sync`
    (`fdatasync`) AlienDB `DiskDb` handle with race-free initialization
    (kernel `flock` on `.init.lock`, `RENAME_NOREPLACE` checked on integer
    `0`, parent-directory `fsync` across all open/create paths), fail-closed
    fencing checks, O(N) hydration (`fts-build` + linear SIMD vector rebuild),
    and bounded retention (`MAX-EVENTS = 2000`, `MAX-DONE-TASKS = 2000`,
    `MAX-NOTES = 10000` with FTS & vector compaction,
    `MAX-RETAINED-LOCKS = 2000` with deduplicated O(1) released-lock pruning,
    persisted monotonic epoch floor `aimd:meta:lock-epoch`, and O(1) amortized
    expired-lock sweeps seeded at `max(256, N / 2)` on hydrate, renewal, and
    sweep).
- `src/alien_harness/fleet.aln` (`--acr`):
  - Supervision tree implementing `one-for-one`, `rest-for-one`, and
    `one-for-all` strategies with non-blocking timer-actor exponential backoff,
    rolling restart budget enforcement, interactive `ask_user` escalation,
    immediate AIMD fault persistence, order-preserving `set_model` rebinding,
    bounded streaming OS subprocess wrapper (`64 KiB` output cap, direct-child
    termination/reaping on `exit-actor 'kill` -- use `exec` in wrapper scripts
    so grandchildren are not orphaned -- fail-closed boot reconciliation
    marking uncleanly killed subprocesses `stopping_unconfirmed`), and durable
    peer mailbox with explicit positive-ack outbox deletion.
- `src/alien_harness/tools.aln` (`--strict-types`):
  - FD-confined coding toolset (`read`, `write`, `edit`, `bash`, `grep`, `find`)
    pinning the workspace directory FD and walking every segment strictly via
    `fd-openat` (`O_DIRECTORY|O_NOFOLLOW`), `fd-fstatat(NOFOLLOW)`,
    `fd-readdir`, and `fd-renameat2` (eliminating pathname TOCTOU races and
    refusing symlinks inside the workspace), streaming chunked `fd-pread` for
    `read`/`grep` past arbitrary file offsets, mode-preserving atomic writes
    and edits (`0600` for new files, overlap-safe unique check), polynomial
    O(P * S) DP `*`/`**` globs, `bash` execution under an explicit
    `/usr/bin/env -i` allowlist with native `proc-spawn-pgrp` / `proc-kill-pgrp` process-group timeout/abort
    reaping and bounded temp-file capture (not an OS kernel container/namespace;
    same-UID `/proc` isolation requires an outer container/VM), strict required
    JSON argument validation, and policy gating (`allow` / `ask` / `deny`)
    plus JSON schemas for all 11 built-in coding, subagent, and hybrid memory
    tools.
- `src/alien_harness/llm.aln` (`--acr`):
  - Native DNS-resolved (`acr-dns-resolve`) IPv4/IPv6 streaming HTTP/1.1 +
    verified TLS 1.3 (`acr-tls-connect-opts` with SNI + system CA verification
    and latest-state connection close on every exit path) + chunked/`Content-Length`
    SSE client speaking Anthropic Messages, OpenAI Chat Completions (plus
    Groq/Ollama/vLLM with exact per-provider key/base isolation and endpoint-aware
    `max_tokens`/`max_completion_tokens`), and Google Gemini dialects with
    per-read idle deadlines + generous total ceilings, 50 ms cooperative abort
    checks, strict provider terminal-event + closed tool-block validation,
    non-retryable mid-stream error protection, AIMD failover skipping
    unconfigured providers, between-turn and text-only `steer` draining, and
    turn-boundary-safe history compaction.
- `src/alien_harness/mcp.aln` (`--acr`):
  - Native JSON-RPC 2.0 MCP client and stateful `McpHub` actor supporting
    allowlist-env native `proc-spawn-pgrp` stdio servers (lock-held kernel
    `-pgid` reaping and automatic ACR forced-exit cleanup, opt-in `--mcp-env` passthrough shared across all stdio servers while
    excluding `--api-key-env`, configurable `--mcp-timeout-ms`, isolated
    per-call worker I/O, cancellable writes/reads with `notifications/cancelled`
    and automatic reconnect) and Streamable HTTP/SSE servers (`2025-03-26`,
    `Mcp-Session-Id`, `MCP-Protocol-Version`, `notifications/initialized`,
    bounded `notifications/cancelled` on abort, incremental multi-line SSE
    matching, strict 16-page `tools/list` pagination, and globally disambiguated
    `mcp__<server>__<tool>` hub aliases).
- `src/alien_harness/inspector.aln` (`--acr`):
  - Zero-dependency embedded HTTP inspector (`web.server` + `web.types` +
    XSS-proof `web.html` SafeHtml SSR) enforcing strictly read-only `GET`
    (`405`), loopback `Host` validation (`403` on DNS rebinding), header-only
    CSPRNG authentication (`Authorization: Bearer`, `Authorization: Basic`, or
    `X-Inspector-Token`, returning `401` + `WWW-Authenticate: Basic` on missing
    or query tokens with `Cache-Control: no-store`), full RFC 3986 `%HH`
    decoding (`400` on malformed escapes), and strict `mode` validation at `/`,
    `/api/health`, `/api/fleet`, `/api/events`, `/api/branches`, and
    `/api/search?q=...&mode=hybrid|bm25`.
- `src/main.aln` & `src/alien_harness/selftest_ext.aln` (`--acr`):
  - Concurrent stdin-reader + `TurnCtl` RPC coordinator supporting turn-scoped
    live `steer`, automatic mid-turn `follow_up` execution, cooperative `abort`
    cancellation (killing active bash PGIDs and emitting canonical Pi
    `stopReason:"aborted"` closing frames + partial history), ordered
    `thinking`+`text` blocks and real `toolResults` in lifecycle frames,
    fail-closed `--live-llm` and `--web-port` checks, bash-policy gating on
    `spawn_subagent` commands, exact provider-identity credential isolation on
    `set_model` and failover, and 16 live adversarial integration suites
    (`T1`..`T16`).

## Verification

```sh
make ALIEN_DIR=/path/to/alien install-hooks
make ALIEN_DIR=/path/to/alien check
make ALIEN_DIR=/path/to/alien test
make ALIEN_DIR=/path/to/alien bench
```
