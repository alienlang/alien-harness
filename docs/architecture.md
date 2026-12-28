# alien-harness Architecture

## At a Glance

- **100% Pure Alien (`.aln`):** five source modules under `src/` plus live
  subprocess E2E verification under `tests/`, compiled with
  `--acr --strict-types -O2` to a single `1.7 MB` static ELF64 binary.
- **Strict capability isolation:** `src/alien_harness/schema.aln` and
  `src/alien_harness/rpc_wire.aln` compile under `--strict-types --caps none`
  (zero I/O, filesystem, or actor side effects).
- **Crash-safe embedded persistence:** a single-writer stateful `Store` actor
  owns one AlienDB `DurableTier2Sync` (`fdatasync` WAL + `flock` + `E -> E+1`
  checkpoints) with race-free atomic initialization, parent-dir `fsync` on
  open, fail-closed fence checks, bounded history retention, secondary
  indices, and O(N) `fts-build` BM25 index reconstruction on reopen.

## Module Layout

- `src/alien_harness/schema.aln` (`--caps none`):
  - Six AlienDB relational schemas (`workers`, `tasks`, `mailbox`, `locks`,
    `blackboard`, `events`), persisted `kind_tag` (`actor` | `subproc`),
    idempotent `ensure-missing-tables`, and typed row codecs.
  - Deduplicated pair-keyed `(provider, model)` failover ladder supporting
    multiple models per provider, persisted AIMD streak parsing, and reserved
    lock namespace guards (`aimd:*`, `provider:*`).
  - Deterministic exact rolling sliding-window restart-budget evaluator
    (`eval-restart-budget`) handling `permanent`, `transient`, and `temporary`
    policies and exponential backoff (`20 ms` to `30,000 ms`).
- `src/alien_harness/rpc_wire.aln` (`--caps none`):
  - RFC 8259 JSONL command parser (`parse-rpc-cmd`, including distinct
    `steer` and `follow_up` queued responses) and streaming `!strbuf`
    response/event encoders built on Alien's `lib/json.aln`.
  - Configurable `WireConfig` (`lanes-widget-key`, `activity-widget-key`,
    `call-protocol`, `source-name`) injected via CLI flags.
  - Strict printable 7-bit ASCII sanitizer (`sanitize-lane-text`, bytes
    `32..126`) preventing control-byte injection and UTF-8 mid-sequence splits.
- `src/alien_harness/store.aln` (`--acr`):
  - Race-free DB initialization: strips trailing slashes, opens existing DBs
    with parent-dir `fd-fsync-dir` (so no process acknowledges WAL writes
    before directory durability), creates fresh DBs in a private staging
    directory published atomically via `sys-rename-noreplace` (verified on
    integer return `0`) + parent-dir `fd-fsync-dir` (or OS-kernel `fd-flock`
    on `.init.lock` for pre-existing directories with automatic crash
    release), then runs `ensure-missing-tables`.
  - Fail-closed `diskdb-fenced-p` check on every write and explicit
    `disk-db-ckpt-failed-p` check on `ReqCheckpoint` (never misreporting an
    already-committed WAL transaction after a background auto-checkpoint).
  - Bounded history retention (`MAX-EVENTS = 2000`, `MAX-DONE-TASKS = 2000`,
    `MAX-NOTES = 10000` with periodic O(N) `fts-build` compaction,
    `MAX-RETAINED-LOCKS = 2000` pruning deduplicated released locks in O(1)
    and sweeping all expired user locks in one pass once per
    `max(256, N / 2)` grants above `MAX-RETAINED-LOCKS` (seeded from `N / 2`
    on hydrate, renewal, and every sweep so every scan visits O(W) rows,
    giving O(1) amortized scan work per grant across all workloads plus
    O(log N) once per deleted row) while persisting a global monotonic
    fencing epoch floor in `aimd:meta:lock-epoch`, and immediate deletion of
    acked/consumed mail).
    Active workers, queued/running tasks, pending mail, and active/provider
    locks stay live without silent eviction.
  - O(N) hydration (`index-mail-rev`, `fts-build`), O(1) worker/lock/event-tail
    lookups, exact user-chosen model preservation unless actively cooled down,
    fenced `ReqFinishTask` (status + worker + attempt), strict positive-epoch
    `ReqReleaseLock`, Store-level reserved lock rejection, atomic
    recipient-checked `ReqConsumeMail`, and `ReqReleaseWorkerTasks`.
- `src/alien_harness/fleet.aln` (`--acr`):
  - Unix-epoch millisecond timestamps (`init-clock-offset-ms` via
    `sys-wall-seconds` + monotonic delta) surviving host reboots.
  - Correlated actor RPC replies (`acr_ref/acr-make-ref`) on both `FleetSup`
    and `Emitter`, plus globally monotonic `fresh-ref` activity sequences.
  - Strict `active-pids` tracking preventing stop/exit races, stale fault-map
    entries, or `remote:*` worker-name hijacking.
  - `one-for-one`, `rest-for-one`, and `one-for-all` strategies killing only
    active siblings and releasing their leased tasks before spawning
    replacements, recording provider AIMD cooldowns immediately on crash
    (before budget evaluation or backoff scheduling), accurately marking
    per-sibling `stopped` vs `stopping_unconfirmed` states if any sibling stop
    times out, never reviving stopped/terminal siblings, preserving sibling
    rolling budgets, and scheduling non-blocking timer-actor exponential
    backoff so `FleetSup` stays responsive during long backoffs.
  - Restarted green-actor workers automatically drain durable mail and
    requeued tasks (`drain-queued-tasks`, yielding via `WkrWakeDrain` every
    32 tasks so backlogs of any size drain without starving control signals),
    committing `ReqFinishTask` before publishing searchable spill notes.
  - Bounded streaming OS subprocess wrapper (`64 KiB` retained output cap,
    throttled activity frames, guaranteed `proc-wait` reaping, `/usr/bin/env`
    `$ALIEN_PROVIDER`/`$ALIEN_MODEL` propagation). Terminating a wrapper actor
    via `exit-actor 'kill` terminates and reaps its direct `proc-spawn` child
    cleanly (use `exec` in wrapper scripts so grandchildren are not orphaned;
    full process-group kill requires upstream Alien runtime support) while
    capturing any cached or racing `SupChildFault`; if `DOWN` ever times out
    after 1 s, the worker transitions to `stopping_unconfirmed` (cleared
    automatically on late `DOWN`, re-checked on repeated `/stop` or shutdown).
    On boot after an unclean `SIGKILL`, previously running subprocesses are
    reconciled to `stopping_unconfirmed` (boot fails closed on reconciliation
    error, blocking blind duplicates until the operator runs `/reset <name>`).
  - Safe `extension_ui_response` handling: invalidates stale `ask_user`
    prompts on stop/start/reset, resets escalated workers, and deletes
    `remote:<peer-id>` outbox rows only on explicit positive delivery
    acknowledgments (`ok`, `sent`, `delivered`, `accepted`, `true`).
- `src/main.aln` (`--acr`):
  - CLI driver (`--mode rpc`, `--self-test`, `--bench`), automatic cleanup of
    ephemeral `--db` directories on clean EOF (exiting non-zero if shutdown
    fails), boot relaunch of recovered green actors, enqueue-first prompt
    dispatch during `builder-1` backoff, `set_model` rebinding via
    `fleet-rebind-model` preserving `builder-1`'s exact `WorkerSpec` and
    supervision order (leaving user subprocesses untouched), ISO 8601 UTC
    journal mirroring for `get_entries`, `steer`/`follow_up` queues drained
    automatically around each `prompt` turn with a single trailing
    `agent_settled` event, and 10 live test suites.

## Verification

```sh
make ALIEN_DIR=/path/to/alien install-hooks
make ALIEN_DIR=/path/to/alien check
make ALIEN_DIR=/path/to/alien test
make ALIEN_DIR=/path/to/alien bench
```
