# Architecture

`alien-harness` is `src/main.aln` plus 43 Pure-Alien (`.aln`) modules under
`src/alien_harness/`, with standalone test drivers under `tests/` and the
evaluation runner, fault proxy, scripted mock provider, and task corpus
under `tools/bench/`. The
boundaries below cover the load-bearing modules; session, worktree,
sandbox, multimodal, web-fetch, ACP, agentview, and self-test modules sit
beside them under the same rules.

## Module Boundaries

- `src/alien_harness/schema.aln` (`--caps none --strict-types`):
  - Ten AlienDB table definitions (`workers`, `tasks`, `mailbox`,
    `locks`, `blackboard`, `events`, `branch_revs`, `branch_meta`, table 9
    `control_state` for durable control-plane rows, and table 10
    `daemon_identity` outside branch snapshots), strict row codecs, typed
    `ExitReason` values with their journal codec, and the v0.9.x tags older
    journals still carry.
  - Configurable provider failover ladder parser with `(provider, model)`
    deduplication, reserved internal lock-namespace predicates (`aimd:*`,
    `provider:*`, `cp:merge:*`, `cp:width:*`), and persisted AIMD streak codecs.
- `src/alien_harness/control_plane.aln` and `control_rt.aln`:
  - Pure, deterministic transitions for worker width, fenced merge locks,
    retry backoff, restart budgets, provider AIMD rates, and boot
    reconstruction, checked with `--strict-types --caps none` so the state
    machines can't reach for IO. `control_rt.aln` is the runtime adapter
    that sends those requests to the store, waits out journaled cooldowns,
    and renders the Boot Survival Report.
- `src/alien_harness/rpc_wire.aln` (`--caps none --strict-types`):
  - Open Pi-compatible JSONL RPC parser and serializer covering `get_state`
    (including optional `sessionFile`), `get_commands` (28 built-in slash
    commands plus dynamic `"source":"skill"` entries), `switch_session`,
    `prompt`, `steer`, `follow_up`, `abort` (deferred until after
    `agent_settled`), `compact` (with `compaction_start`/`compaction_end`
    lifecycle frames), `set_model`, `set_thinking_level`, `get_entries`
    (with RFC 3339 / ISO 8601 UTC timestamps), `clear_queue`, and
    `extension_ui_response`.
  - Streaming assistant event frames (`thinking_start`/`thinking_delta`/
    `thinking_end` and `text_start`/`text_delta`/`text_end` on separate
    `contentIndex` blocks, structured JSON `args` and Pi `AgentToolResult`
    in `tool_execution_start`/`tool_execution_end`, and real input/output/
    cacheRead/cacheWrite token usage + exact micro-USD cost) plus configurable
    host extension frames (`lanes`, `activity`, `ask_user`, `report_status`,
    `send_message`).
- `src/alien_harness/memory_ext.aln` (`--caps none --strict-types`):
  - Deterministic 64-dimensional trigram + word-token dense embedding plus
    dynamic-dimension `HybridMem` (`hybrid-new-dim`, `hybrid-insert-with-vec`,
    `hybrid-search-vec-with`) over AlienDB's AVX2/NEON `db.vector/FlatVecIndex`
    (`VecDistCosine`) merged with BM25 via Reciprocal Rank Fusion (RRF,
    `k = 60`), alongside pure 60-bit FNV-1a (`fnv1a-64-hex`) and line-bounded
    source chunking (`chunk-code-text`) for incremental workspace indexing.
  - Copy-on-write session branch manager (`BranchSet`) over AlienDB's
    persistent `db.branch` (O(1) structural-sharing in-memory forks and
    O(log H) in-memory `branch-as-of` lookup; durable harness `/fork`,
    `/switch`, `/merge`, and `/rewind` serialize bounded `<= 256 KiB`
    UTF-8-safe snapshot chunks in one atomic WAL-fenced transaction with
    32-revision per-branch retention and causal LSN-ordered reopen). AlienDB
    branches isolate blackboard notes (including the workspace code index)
    while keeping tasks, locks, mailbox, and the active in-memory conversation
    transcript session-wide; `switch_session` with a `.jsonl` path loads a
    saved Pi conversation transcript.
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
    sweep). Table 9 transactions in `store_control.aln` run inside this
    same actor, which is what lets a commit-time expiry sweep fence a stale
    merge epoch atomically; the strict, versioned control-row codec in
    `store_codec.aln` fails closed on duplicate or malformed rows, while
    renewals stay in an in-memory liveness overlay so plain heartbeats don't
    grow the WAL.
- `src/alien_harness/fleet.aln` (`--acr`):
  - Supervision tree implementing `one-for-one`, `rest-for-one`, and
    `one-for-all` strategies with non-blocking timer-actor exponential backoff,
    rolling restart budget enforcement, interactive `ask_user` escalation,
    immediate AIMD fault persistence, order-preserving `set_model` rebinding,
    bounded streaming OS subprocess wrapper (`64 KiB` output cap, inherited
    descriptors closed before spawn, the child registered with its pid and
    start token before the supervisor sends GO, teardown from one process
    snapshot across parent, group, and session that refuses the whole kill
    when the start token shows a reused pid, and fail-closed boot
    reconciliation marking uncleanly killed subprocesses
    `stopping_unconfirmed`), and durable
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
    reaping and bounded temp-file capture, with kernel confinement layered
    on by `sandbox.aln` when `--sandbox` asks for it (Seatbelt on macOS,
    Landlock, seccomp, and namespaces on Linux), strict required
    JSON argument validation, and policy gating (`allow` / `ask` / `deny`)
    plus JSON schemas for all 13 built-in coding, subagent, and hybrid memory
    tools.
- `src/alien_harness/llm.aln` (`--acr`):
  - Native DNS-resolved (`acr-dns-resolve`) IPv4/IPv6 streaming HTTP/1.1 +
    verified TLS 1.3 (`acr-tls-connect-opts` with SNI + system CA verification
    and latest-state connection close on every exit path) + chunked/`Content-Length`
    SSE client speaking Anthropic Messages, OpenAI Responses, OpenAI Chat Completions (plus
    Groq/Ollama/vLLM with exact per-provider key/base isolation and endpoint-aware
    `max_tokens`/`max_completion_tokens`), and Google dialects with
    per-read idle deadlines + generous total ceilings, 50 ms cooperative abort
    checks, strict provider terminal-event + closed tool-block validation,
    typed stream-reset errors that stop being retryable once text, thinking,
    or a complete tool call reaches the host, AIMD failover skipping
    unconfigured providers, bounded same-model retry when no alternative is
    usable, between-turn and text-only `steer` draining, and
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
- `src/alien_harness/context.aln` (`--strict-types`):
  - Bounded FD-confined project context discovery (`AGENTS.md`, `CLAUDE.md`),
    typed `.alien-harness.sexp` workspace configuration loader, progressive-
    disclosure `SKILL.md` YAML-frontmatter catalog scanner (`.alien-harness/skills`,
    `.agents/skills`, `--skills-dir`) and on-demand body loader, XML skill
    catalog renderer, and system prompt composer.
- `src/alien_harness/tui.aln` (`--acr`):
  - Native interactive ANSI terminal UI (`--ui tui`) with streaming
    `TuiStreamEv` renderer actor, Markdown formatting, session-scoped
    ref-correlated `ApprovalActor` (`[y]es / [n]o / [a]lways` with colored
    inline unified diff previews), and turn usage/cache/cost/latency footers.
- `src/alien_harness/inspector.aln` (`--acr`):
  - Zero-dependency embedded HTTP inspector (`web.server` + `web.types` +
    XSS-proof `web.html` SafeHtml SSR + `web.sse`) with a live `EventBus`
    actor pushing real-time SSE updates on `GET /api/stream`, branch lineage
    DAG (`GET /api/dag`), row diff (`GET /api/diff`), turn latency/token/cost
    flamegraph metrics (`GET /api/metrics`), strict loopback `Host` validation
    (`403`), CSPRNG bearer/Basic authentication (`401`), and opt-in
    token-gated write controls (`--web-allow-write` enabling `POST
    /api/branch/fork`, `/api/branch/rewind`, `/api/turn/abort`,
    `/api/turn/steer`; fail-closed `403` when disabled).
- `src/main.aln`, `boot_ctl.aln`, `turn_ctl.aln`, and the self-test modules (`--acr`):
  - Concurrent stdin-reader + `TurnCtl` RPC coordinator and `--ui tui` REPL
    coordinator supporting turn-scoped live `steer`, automatic mid-turn
    `follow_up` execution, cooperative `abort` cancellation (deferring
    `response(abort)` until after `agent_settled`, killing active bash PGIDs,
    and aborting live TLS sockets via `acr-tls-abort!`), parallel read-only
    tool wave batching (`execute-tool-batch`), in-process CoW branch subagents
    (`fleet-run-branch-subagent` with 3-way merge or fault rollback),
    incremental workspace code indexing (`/index`), Anthropic prompt caching,
    OpenAI Responses `/v1/responses`, exact micro-USD cost ledger (`/cost`),
    and, across the `selftest_*.aln` modules, 47 suites (`T1`..`T47`) that
    `make test` runs at the default GC size and again under a 64 KiB GC. The
    same target also runs control-runtime regressions, RPC end-to-end,
    recorded-frame conformance over 12 fixtures in two wire configurations,
    Gate 3 fault injection, Gate 4 interruption, resume, and quarantine
    repair, six deterministic evaluation tasks through a scripted fault
    proxy on a lone model, and the fault task again through the
    in-repository mock provider. No live baseline comparison is part of that
    evidence yet.

- `src/alien_harness/daemon.aln` and `daemon_aimd.aln` (`--acr`):
  - Persistent multi-session daemon with its own control-plane store for
    provider rates and workspace merge locks. Startup binds first, then
    restores sessions in identifier order and reconciles the daemon store
    before each session store, so a crash between those commits finishes
    idempotently on the next start. A deleted workspace, corrupt journal, or
    session without metadata quarantines that one session instead of failing
    the whole daemon. The manager keeps the identity its journal proved,
    including the workspace where there is one, and the same actor handles
    inspect, repair, and delete so a repaired session can't race the list it
    joins. Repair reuses startup restore with an optional named workspace,
    persists fresh metadata only after reconciliation succeeds, and never
    creates a vanished session directory or edits corrupt rows.

- `tools/bench/`:
  - The task corpus owns each fixture, verifier, fault rule, and scripted
    solution once. The fault proxy injects throttles and resets while auditing
    the model every request sent, and `mock_provider.aln` replays those same
    corpus steps statelessly from the conversation a client sends. That is
    what lets one runner compare harnesses without a live provider, and why
    its summary labels mock evidence separately and omits performance ratios.

## Design Docs

- [v0.10.0-design.md](v0.10.0-design.md): The `v0.10.0` design for a pure
  journal-backed control plane, typed exit reasons, Boot Survival Report,
  recorded-frame RPC conformance suite, evaluation harness, and acceptance
  gates. The control plane and deterministic gates shipped in `v0.10.0`; the
  live paired comparison the design asked for hasn't run, which
  [v0.10.0-release.md](v0.10.0-release.md) records rather than glossing over.
- [v0.10.1-release.md](v0.10.1-release.md): The trust fixes that followed,
  covering safe lone-model reset recovery, quarantined session repair, the
  in-repository mock provider, and the stale claims this pass removed.

## Verification

```sh
make ALIEN_DIR=/path/to/alien install-hooks
make ALIEN_DIR=/path/to/alien check
make ALIEN_DIR=/path/to/alien test
make ALIEN_DIR=/path/to/alien bench
```
