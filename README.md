# alien-harness

A 100% Pure-Alien (`.aln`) supervised multi-agent harness powered by Alien's
native green-actor runtime (ACR) and embedded AlienDB (Tier-2 `fdatasync` WAL
plus live BM25 full-text recall), speaking the open Pi-compatible JSONL RPC
protocol (`--mode rpc`).

## At a Glance

Unpinned local measurements on Linux x86-64 comparing the compiled native
`alien-harness` binary against a Node.js Pi RPC harness on `--mode rpc`:

- **~170x lower live resident memory (`VmRSS`):** `2.5 MB` in a single static
  `1.7 MB` ELF64 binary (zero libc) vs `424 MB` for a Node.js RPC runtime.
- **~45x faster steady-state RPC handshake (`~33x` on fresh WAL DB init):**
  `18.6 ms` reopen (`25.2 ms` fresh Tier-2 `fdatasync` DB creation with atomic
  publish and parent-dir `fsync`) vs `842 ms` for Node.js RPC startup.
- **Sub-1 ms live crash recovery (`~0.90 ms/cycle`):** genuine actor crash,
  exit trapping, AlienDB Tier-2 WAL persistence, linked respawn, and live RPC
  lane frame emission in one deterministic cycle (with non-blocking timer
  backoff when enabled).
- **Sub-30 us local BM25 recall (`~26 us/query`):** full-text search across
  shared multi-agent blackboard notes and bounded compaction spills via the
  single-writer AlienDB `Store` actor (`~363 us/op` durable WAL + FTS commit).

## Core Capabilities

- **Native Alien Actor Supervision (`src/alien_harness/fleet.aln`):**
  - Linked child lifecycles (`trap-exit` + atomic `spawn-link`) with
    `one-for-one`, `rest-for-one`, and `one-for-all` restart strategies.
  - Per-worker restart policies (`permanent`, `transient`, `temporary`) and
    sliding-window intensity budgets (`max_restarts` in `window_ms`) with
    exponential backoff and host escalation on budget trip.
  - Automatic AIMD provider cooldowns and cyclic multi-provider failover on
    `provider_429`, `provider_500`, and `safety_block` exits.
  - Supervises both pure-Alien green actor workers (`KindActor`) and live
    streaming OS subprocess workers (`KindSubproc` via `proc-spawn`,
    `proc-read-line`, and `proc-wait`).
- **Embedded AlienDB State Engine (`src/alien_harness/store.aln`, `schema.aln`):**
  - Single-writer stateful `Store` actor owning one `DurableTier2Sync`
    `DiskDb` handle (`fdatasync` WAL, `flock` fencing, `E -> E+1` checkpoints).
  - Six relational tables: `workers`, `tasks` (atomic SI lease claims with
    zero double-claims), `mailbox` (durable cross-agent inbox replayed on
    restart + `remote:<peer>` outbox), `locks` (monotonic fenced locks and
    AIMD cooldowns), `blackboard` (shared findings + compaction spills indexed
    live into `db.fts` BM25 and rebuilt on reopen), and `events` (audit log).
- **Open JSONL RPC & Configurable Host Extensions (`src/alien_harness/rpc_wire.aln`):**
  - Pure `--caps none --strict-types` RFC 8259 JSONL codec supporting
    `get_state`, `get_commands`, `prompt`, `set_model`, `set_thinking_level`,
    `compact`, `abort`, `clear_queue`, and `get_entries`.
  - Configurable widget and host-call keys (`--lanes-widget-key`,
    `--activity-widget-key`, `--call-protocol`, `--failover-ladder`) so any
    host client can bind `alien-harness` without forking.

## Quick Start

Pin or check out `alienlang/alien` at the commit recorded in `ALIEN_REV` and
build the Alien toolchain, then build and verify `alien-harness`:

```sh
make ALIEN_DIR=/path/to/alien install-hooks
make ALIEN_DIR=/path/to/alien build
make ALIEN_DIR=/path/to/alien test
make ALIEN_DIR=/path/to/alien bench
```

Run in interactive JSONL RPC mode:

```sh
./build/alien-harness \
  --mode rpc \
  --no-session \
  --db /tmp/my-fleet-db \
  --failover-ladder google/gemini-2.5-pro,anthropic/claude-sonnet-4
```

Customize host extension keys for any RPC host:

```sh
./build/alien-harness \
  --mode rpc \
  --lanes-widget-key my.host.lanes.v1 \
  --activity-widget-key my.host.activity.v1 \
  --call-protocol myhost:call:v1
```

## Built-In RPC Slash Commands

- `/fleet`: inspect live supervised workers, providers, restarts, AlienDB WAL
  epoch/LSN, and recent audit events.
- `/spawn <name> <one-for-one|rest-for-one|one-for-all> [argv...]`: start a
  supervised green actor (or streaming OS subprocess when `argv...` is given).
- `/stop <name>`: cleanly terminate a supervised worker (actor or OS subprocess)
  and release its leased tasks.
- `/reset <name>`: reset an escalated worker's rolling budget onto the next
  healthy provider, or clear a post-reboot `stopping_unconfirmed` row after
  confirming orphan cleanup.
- `/crash <name> <reason>`: inject a fault (`provider_429`, `oom`,
  `worker_crash`) to observe live recovery or failover.
- `/msg <actor|remote:<peer>> <topic> <body...>`: post durable cross-agent
  mail or emit a `send_message` host call to a remote peer.
- `/note <ns> <key> <content...>`: persist a blackboard entry to AlienDB WAL
  and index it live in BM25 FTS.
- `/recall <query...>`: run BM25 full-text search across blackboard notes and
  compaction spills.
- `/lock acquire|release <name> <holder> <epoch>`: acquire or release an
  atomic fenced lock (positive `<epoch>` required on release; reserved
  `aimd:*` and `provider:*` namespaces rejected at the Store layer).
- `/checkpoint`: trigger a crash-safe AlienDB epoch handover (`E -> E+1`).

Notes on current runtime semantics:
- `/spawn` defaults subprocesses to the `transient` policy (exiting `0`
  completes cleanly) and passes active failover `$ALIEN_PROVIDER` and
  `$ALIEN_MODEL` environment variables via `/usr/bin/env`. Output retention
  is capped at `64 KiB` per run (note: single-line reads use the runtime's
  `proc-read-line` buffer ceiling before retention clamping).
- Killing a subprocess wrapper actor via `/stop` or orderly shutdown
  terminates and reaps its direct `proc-spawn` child process cleanly.
  Grandchildren spawned by wrapper shell scripts can survive unless those
  scripts use `exec` (process-group kill requires upstream Alien runtime
  support). After an unclean parent `SIGKILL`, boot reconciliation marks
  previously running subprocesses `stopping_unconfirmed` (blocking duplicate
  starts until the operator explicitly clears the row with `/reset <name>`).
  `/crash` and actor task dispatch explicitly reject subprocess workers.
- Prompt turns execute synchronously on the RPC stdin loop. `steer` and
  `follow_up` park messages in the steering and follow-up queues (reflected
  in `get_state.pendingMessageCount`, preserved across `abort`, clearable
  via `clear_queue`) and execute automatically around the next `prompt` turn
  (steering before, follow-up after), emitting a single `agent_settled` event
  once all queued turns finish.

## Documentation

- [Architecture and Wire Protocol](docs/architecture.md)
- [Repository Agent Instructions](AGENTS.md)
