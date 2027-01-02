# alien-harness

A 100% Pure-Alien (`.aln`) supervised multi-agent coding harness backed by
embedded AlienDB (Tier-2 `fdatasync` WAL, live BM25 full-text search, SIMD
cosine vector recall, and copy-on-write snapshot branching), speaking the open
Pi-compatible JSONL RPC protocol alongside a native ANSI interactive TUI
(`--ui tui`), native multi-provider HTTPS/TLS 1.3 SSE streaming (including
Anthropic prompt caching and OpenAI Responses `/v1/responses`), parallel
read-only workspace coding tools, in-process copy-on-write branch subagents,
MCP client support, and a live SSE web inspector (`--ui web`).

## At a Glance

- **One native binary, and recovery you can act on (v0.10.1):**
  A lone model now recovers from a stream reset that carried no visible
  output, quarantined daemon sessions can be inspected, repaired at a named
  workspace, or deleted, and the scripted mock provider behind the paired
  comparison lives in this repository. The Linux x86-64 binary is about
  10 MB with zero external runtime dependencies. An older v0.6.0 measurement
  found roughly 41x fleet memory density and 14x cold start against a
  Node.js Pi CLI on one host (16 sessions at 85.3 MiB in total, 34 ms median
  single-session startup). That comparison hasn't been rerun on v0.10.1, so
  don't read it as a current result.
- **Native multi-provider streaming LLM loop + prompt caching + cost ledger:**
  Built-in HTTPS/TLS 1.3 + SSE streaming adapters for Anthropic Messages (with
  ephemeral `cache_control` breakpoints and cache-read/cache-write token
  accounting), OpenAI Chat Completions, OpenAI Responses API (`/v1/responses`
  with reasoning effort and tool loops), Ollama/vLLM, and Google, plus
  exact integer micro-USD session cost accounting (`/cost`), cooperative
  mid-stream TLS cancellation (`acr-tls-abort!`), `steer`/`follow_up`
  injection, history compaction, and AIMD failover with bounded same-model retry after throttles and safe stream resets.
- **Interactive ANSI TUI (`--ui tui`) + project context & skills:**
  Native streaming terminal UI with ANSI Markdown formatting, interactive
  `[y]es / [n]o / [a]lways` tool approval prompts (`--write-policy ask`,
  `--bash-policy ask`) displaying colored inline unified diffs, automatic
  discovery of `AGENTS.md`/`CLAUDE.md` and `.alien-harness.sexp` workspace
  defaults, and progressive-disclosure `SKILL.md` skills (`/skills`,
  `/skill:<name>`).
- **Parallel read-only tools + incremental workspace code index + MCP:**
  Workspace-confined `read`, `write`, `edit`, `grep`, `find`, and `bash`
  (native `proc-spawn-pgrp` process-group reaping and `fd-fchmod` mode
  preservation), bounded-wave parallel execution across consecutive read-only
  tool calls (`read`, `grep`, `find`, `recall_memory`, `list_subagents`),
  incremental FNV-1a workspace code indexing (`/index`) with optional dynamic
  dense HTTP embeddings (`--embed-url`, `--embed-model`), and stateful
  JSON-RPC 2.0 MCP client support over stdio and Streamable HTTP/SSE.
- **In-process copy-on-write branch subagents & time-travel AlienDB:**
  `one-for-one`, `rest-for-one`, and `one-for-all` supervision strategies,
  `/spawn-branch` (and `spawn_subagent` `mode:"branch"`) forking detached
  copy-on-write AlienDB branches per green-actor subagent with automatic 3-way
  merge on clean completion or atomic rollback/drop on fault/abort, plus
  Hybrid BM25 + SIMD cosine vector RRF recall.
- **Zero-Python native Typed Alien-S Linux sandbox (`alien-sandbox`):**
  On Linux (`x86_64` and `aarch64`), all Landlock LSM ABI v3-v6 ruleset/scope
  syscalls, inherited-FD `close_range` cleanup, and seccomp-BPF socket-family
  / `io_uring` / `pidfd_getfd` filters execute inside a `~20 KiB` freestanding
  static zero-libc, zero-C, zero-Python Typed Alien-S (`.als`) helper binary
  (`alien-sandbox`) packaged alongside `alien-harness`, with sanitized
  `unshare` setup diagnostics.
- **SSRF-guarded `web_fetch` tool (`--allow-web-fetch`, off by default):**
  Fail-closed HTTP/HTTPS fetcher enforcing strict URL parsing, full IPv4/IPv6
  private/loopback/link-local/metadata/ULA/CGNAT/NAT64/IPv4-mapped/octal/integer
  evasion CIDR denial across every resolved DNS record, DNS-pinned dialing
  (eliminating DNS rebinding TOCTOU), redirect re-validation (max 5 hops, no
  HTTPS-to-HTTP downgrade), bounded response size, cooperative abort, and
  `<script>`/`<style>`-stripped HTML-to-text extraction.
- **Multimodal raster image inputs (`read_image`, ACP `image: true`, RPC `images`):**
  Magic-byte validated PNG/JPEG/GIF/WebP attachments (5 MiB cap, SVG/HTML
  rejected fail-closed, FD-confined `O_NOFOLLOW` `read_image` tool) encoded
  natively across all four LLM dialects (Anthropic `base64`, OpenAI Chat
  `image_url`, OpenAI Responses `input_image`, and Google `inlineData`).
- **Isolated git worktree subagents & cross-restart durable ACP `session/load`:**
  `spawn_subagent` `mode: "worktree"` (and `/worktree create|diff|merge|remove|list`)
  runs parallel coding subagents in detached git worktrees under
  `.alien-worktrees/<id>` with symlink guards, private Linux mount-namespace
  binding when unprivileged user namespaces are available (falling back to
  verified-CWD execution under `--sandbox off`/`auto` on userns-restricted
  kernels such as Ubuntu 24.04 AppArmor, while `--sandbox strict` fails
  closed), and dry-run conflict checks plus FD-confined rollback preimage
  snapshots (up to 32 MiB combined untracked files + workspace preimage
  snapshot + lane-side postimage snapshot budget per lane merge; hard-linked
  targets with `nlink > 1` are refused fail-closed
  before mutation, as are type transitions that an empty tracked file would
  make unrollbackable in either direction, although ordinary empty added
  files stay allowed, and permission or I/O errors during snapshotting
  refuse the merge by path rather than looking like absence; every target
  preserves its owning uid/gid, while targets with extended POSIX ACLs also
  preserve and verify ACLs and special mode bits on rollback via
  `getfacl`/`setfacl`/`chgrp`/`chown` and refuse fail-closed before mutation
  when those tools are absent or ownership cannot be restored; in v0.9.0 a
  merge that touches a file owned by somebody else is refused, which earlier
  builds allowed, while editing your own file below a teammate's directory
  still works, although any deletion, rename, or type change below it is refused
  because the siblings keeping it alive could vanish before apply, and
  rollback removes ACL entries a recreated directory inherited but the
  original didn't have before it publishes anything there (successful
  merges apply through `git apply`, which replaces modified target files and
  can also remove and recreate a directory that was briefly empty, leaving
  that directory at default permissions with its ACL gone; rollback restores
  enclosing directory permissions before it publishes restored files when
  identity evidence attributes a directory to Git or to rollback itself,
  while files under a directory rollback couldn't verify stay in the private
  backup instead of being published, and the rollback reports incomplete;
  filesystems without rename flags use a direct directory creation whose
  descriptor identity carries a small race, and POSIX still has no unlink by descriptor, so
  directory pruning checks identity immediately before the unlink rather
  than claiming the path can't change in that last instant);
  symlink rollback fails closed
  preserving its backup on filesystems lacking atomic `RENAME_NOREPLACE`)
  before merging back, while `--mode acp`
  persists JSONL session journals under `--db` on POSIX hosts (with automatic
  oldest-turn rotation under the 2 MiB loader limit, exclusive sibling `flock`
  serialization across cooperating harness writers, and `RENAME_NOREPLACE` for
  initial creation where supported, falling back to flock-serialized
  absence-checked rename on filesystems without `RENAME_NOREPLACE`;
  non-locking external edits to a live journal file are outside POSIX
  `rename(2)` CAS serialization) so `session/load` replays
  the retained history across process restarts. On Windows (`win64`), durable
  session journals are currently disabled fail-closed until native OS locking
  and file identity are supported (pass `--no-session` for ephemeral sessions).
- **Durable control plane, boot survival reports, and deterministic recovery gates (v0.10.0, trust fixes in v0.10.1):**
  Worker width, merge locking, retry backoff, restart budgets, provider
  rates, and boot reconstruction run as pure transitions that the
  single-writer store actor journals transactionally in AlienDB, so leases
  and cooldowns survive a crash with their fencing intact. Startup rebuilds
  supervision in start order and prints a Boot Survival Report, an unclean
  subprocess stays `stopping_unconfirmed` until `/reset`, and the daemon
  restores its sessions while quarantining a deleted workspace, a corrupt
  journal, or a session old enough to carry no metadata instead of failing
  the whole start. Health, the session list, and `/v1/control-plane` name
  each quarantined session with its workspace where the journal proved one,
  and `daemon inspect`, `daemon repair <id> [workspace]`, and `daemon delete`
  give an operator the way out. Repair never edits a corrupt journal into
  shape. A lone model also recovers from a mid-stream reset when no text,
  thinking, or complete tool call reached the host, because reissuing that
  request can't replay a tool; visible output, cleanly framed truncation,
  and server errors stay final without an alternative. The gates behind this
  are deterministic: Gate 3 fault injection, Gate 4 interruption, resume,
  and quarantine repair, recorded-frame RPC conformance under default and
  overridden wire keys, a six-task scripted evaluation whose lone-model fault
  task needs no failover slot, and the same corpus against the
  in-repository Pure Alien mock provider. A paired scripted mock comparison
  against stock Pi and OpenCode ran for v0.10.0, while a live provider
  comparison still hasn't. [docs/v0.10.1-release.md](docs/v0.10.1-release.md)
  and [docs/v0.10.0-release.md](docs/v0.10.0-release.md) say exactly where
  the evidence stops.
- **Streaming `bash` output, background `/jobs`, parallel `/spawn-worktree`, fuzzy `/resume`, `/allow` rules & MCP resources/prompts (v0.9.0):**
  Live UTF-8-safe incremental stdout/stderr delta streaming during foreground
  `bash` (`tool_execution_update` / ACP `tool_call_update` with full post-EOF
  flush; automatically buffered when a `PostToolUse` hook matches `bash` so
  failed-hook withholding never leaks raw output), sandboxed background shell
  jobs (`/bg <cmd>` preserving raw whitespace without injecting `LD_PRELOAD`,
  enforcing `PreToolUse` bash hooks with turn-abort propagation and failing
  closed when `PostToolUse` hooks match `bash`, session-scoped per active
  session across RPC/TUI/ACP, native `setsid` on Linux, live `/jobs tail` streaming bytes
  flushed by the child via unbuffered Perl 32 MiB log capture or a bounded
  POSIX `head -c` fallback when Perl is absent; programs that block-buffer
  piped stdout use their own flush flag such as `python3 -u`, `req-id`-correlated
  replies, 32-running cap with automatic finished-history eviction, and
  identity-bound `/proc` + `ps` process-group (`-pgid`) teardown that keeps each
  group leader unreaped until all processes in that PGID exit; under the Linux
  PID-namespace sandbox the entire PID namespace is terminated, whereas with
  `--sandbox off` any grandchild that detaches into a new process group via
  `setsid`/`setpgid` is outside the job's PGID),
  concurrent worktree subagent lanes (`/spawn-worktree id1:task1 ; id2:task2`
  routed through full PreToolUse/PostToolUse hooks + cooperative abort/deadline
  cancellation, plus smallest-diff-first conflict-checked `/spawn-worktree merge`),
  fuzzy durable session search and workspace-verified direct load
  (`/resume [query|<id>]` scanning up to full 2 MiB journals sorted by mtime
  and persisting subsequent turns), session-ID-isolated `/allow` rules
  (`bash:`/`write:`/`edit:` with `/` path boundaries and metacharacter denial,
  strictly within startup CLI ceilings), live paginated `/mcp resources|resource|prompts|prompt [srv] <name> [json_args]`
  + idempotent-only bounded exponential-backoff HTTP retry + `/mcp oauth pkce`
  (RFC 7636 S256 authorize URL with exact loopback authority validation and
  server-bound, expiry-checked mode-0600 POSIX Bearer token loading via
  `ALIEN_MCP_OAUTH_TOKEN_FILE`, which must be stored outside the workspace and
  any `--sandbox-ro`/`--sandbox-rw` path grant, e.g.
  `~/.config/alien-harness/mcp-oauth.json`), structured compaction checkpoints
  in `/compact` and auto-compaction, and prompt-cache hit-rate telemetry
  (`cache_read / (uncached_in + cache_read + cache_write)`) in `/cost`.
- **Native Windows `x86_64` support (`alien-harness.exe`):**
  Portable `alien_harness.os_fd` platform layer compiles `alien-harness` with
  `--target win64 --acr` (zero C) and links a native Windows console binary
  (`alien-harness-windows-x86_64.zip`). Use `--no-session` on Win64 because
  writable session journals fail closed without OS file locking and file identity.
- **OS-native kernel `bash` and subprocess sandboxing (`--sandbox`):**
  Defense-in-depth fail-closed kernel confinement around `bash` and
  `spawn_subagent` / `/spawn` subprocess commands on both Linux (`bwrap` with
  `--new-session`, unprivileged `unshare` user/mount/pid/ipc/uts/net namespaces
  with private `/proc`, verified recursive read-only mounts, `pivot_root`, and
  mandatory `setpriv --no-new-privs --bounding-set=-all --inh-caps=-all`, plus
  Linux Landlock LSM ABI v3+ under `--sandbox auto` paired with inherited-FD
  sanitization, `LANDLOCK_SCOPE_SIGNAL` on ABI >= 6, and kernel seccomp-BPF
  network/`io_uring` denial under `--sandbox-net deny` for userns-restricted
  hosts such as Ubuntu 24.04; note Landlock lacks PID/mount namespaces and
  cannot restrict metadata syscalls like `chmod`/`setxattr` or cross-process
  signals below ABI v6, so install `bwrap` or enable unprivileged user
  namespaces for namespace-grade isolation, which `--sandbox strict` requires)
  and macOS (`sandbox-exec` deny-default Seatbelt SBPL v1 profiles
  under `--sandbox auto`). On Linux (`bwrap`/`unshare`, supported
  in both `auto` and `strict`), confines writes strictly to the kernel
  inode-pinned workspace `(dev, ino)` and mount-namespace-only scratch temp
  dirs, fails closed if any mounted deny target is absent or vanishes before
  masking, and denies IP + non-IP sockets (`AF_UNIX`, `AF_VSOCK`, `AF_NETLINK`,
  etc.) + `io_uring` egress by default (`--sandbox-net deny` via netns +
  seccomp-BPF socket-family allowlist). On macOS (`--sandbox auto`; `--sandbox
  strict` refuses because SBPL is pathname-based rather than kernel
  inode-pinned), checks workspace `(dev, ino)` at launch, restricts reads to
  standard macOS system roots (including `/System`, `/usr`, `/bin`, `/sbin`,
  `/Library`, `/opt`, and `/private/etc` for toolchain compatibility; `$HOME`
  is not broadly readable, though files under those system roots remain
  readable), denies credential reads/writes and self-unlinks of workspace and
  credential ancestors, and notes that external concurrent parent-directory
  renames are outside SBPL's pathname enforcement. Both platforms detach
  controlling terminals (`setsid`, no `/dev/tty`), enforce `--sandbox-ro`
  read-only overlays (including paths with spaces and non-truncating
  `O_CREAT|O_EXCL` file binds), and fail closed whenever a requested backend
  cannot enforce the policy.
- **Fail-closed declarative `PreToolUse` / `PostToolUse` lifecycle hooks:**
  Loads operator-trusted hooks (`~/.alien-harness/hooks.json` plus explicit
  `--hooks-file PATH`) and opt-in FD-confined repository hooks
  (`.agents/hooks.json` via `--trust-repo-hooks`). Rejects malformed schemas,
  unknown response keys, and duplicate JSON keys upfront, supports both flat
  decisions and Claude Code `hookSpecificOutput`, re-validates all operator
  rules against the final immutable arguments whenever any rule rewrites tool
  input, delivers stdin via a private mode-`0600` file under the hard deadline,
  executes under a fixed system `PATH` and clean-env process group (`PGID`
  cleanup on timeout/abort) with verified completion sentinels, withholds raw
  tool output whenever a fail-closed `PostToolUse` hook fails, and treats exit
  code `2` as an unconditional deny.
- **Persistent multi-session daemon, `--ui agentview` split TUI, and `--mode acp`:**
  Run `alien-harness daemon start` for an exclusively bound (`bind(2)` without
  `SO_REUSEPORT`, plus `fd-flock`) persistent loopback daemon with an
  ancestor-verified mode-`0600` UID-verified discovery file
  (`~/.alien-harness/daemon.json`), mode-`0700` per-session AlienDB directories
  and FD-pinned `ToolPolicy` instances, constant-time bearer authentication,
  CSRF protection, draining turn cancellation (`PGID` kill on abort/delete/stop
  without prematurely closing active stores/FDs), non-blocking serialized CoW
  branch operations, `approval_id`-correlated approvals, policy-enforced
  hooked/sandboxed `/exec` turns, provider-scoped live LLM turns with compacted
  multi-turn conversation history when `--live-llm` or `--api-base` is
  configured (failing explicitly when disabled), a shared warm MCP server pool,
  a renewable-lease global AIMD `cwnd` coordinator, and reactive long-poll SSE
  snapshots (`GET /v1/stream?since=<seq>&wait_ms=<ms>`). Triage live sessions
  from any terminal with `alien-harness --ui agentview` (`Pinned / Needs You /
  Working / Unread / Idle` buckets, correlated approvals with `I` full preview +
  inline diffs, CoW branch ops, UTF-8-safe ESC/C0/C1 sanitization), or plug
  directly into ACP-capable IDEs (Zed, JetBrains, Neovim) via `alien-harness
  --mode acp` (strict JSON-RPC 2.0 with streaming 512 KiB input cap, isolated
  per-session mode/policy/history/consent on `session/new` and `session/load`,
  startup policy ceiling, generation-fenced `session/request_permission`).
- **Live SSE web inspector (`--ui web` / `--web-port`):**
  Built-in HTTP server (`web.server` + XSS-proof `web.html` SafeHtml SSR +
  `web.sse` live `GET /api/stream`) with branch DAG (`/api/dag`), row diff
  (`/api/diff`), turn latency/token/cost flamegraph (`/api/metrics`), strict
  loopback `Host` validation, CSPRNG bearer authentication, and opt-in
  token-gated write controls (`--web-allow-write`, disabled by default).

## Quick Start

Install prebuilt release binaries (Linux x86-64/ARM64 and macOS Apple
Silicon via Homebrew, plus a Windows x86-64 zip on GitHub Releases):

```sh
brew install alienlang/tap/alien-harness
alien-harness --version
```

Or build from source with an upstream
[alienlang/alien](https://github.com/alienlang/alien) checkout at `ALIEN_REV`:

```sh
# 1. Install immutable trusted git hooks
make ALIEN_DIR=/path/to/alien install-hooks

# 2. Build native binaries (strict-types pure checks + -O2 ACR ELF64)
make ALIEN_DIR=/path/to/alien build

# 3. Run the full suite (47 self-tests at both GC sizes, control runtime, RPC E2E,
#    recorded-frame conformance, Gate 3/4, deterministic and scripted mock eval)
make ALIEN_DIR=/path/to/alien test

# 4. Run microbenchmarks
make ALIEN_DIR=/path/to/alien bench
```

## Usage

### Interactive Terminal UI (`--ui tui`)

```sh
ANTHROPIC_API_KEY=... ./build/alien-harness --ui tui \
  --live-llm \
  --provider anthropic \
  --model "$MODEL" \
  --workspace /path/to/project \
  --write-policy ask \
  --bash-policy ask
```

OpenAI Responses API (`/v1/responses`) + dense embeddings (HTTPS-only for remote
endpoints, isolated via `--embed-api-key-env` / `ALIEN_EMBED_API_KEY`) + live
SSE web inspector with opt-in CSRF-protected Bearer write controls:

```sh
OPENAI_API_KEY=... ./build/alien-harness --ui tui \
  --live-llm \
  --provider openai \
  --model "$MODEL" \
  --api-dialect openai-responses \
  --embed-url https://api.openai.com/v1/embeddings \
  --embed-model "$EMBED_MODEL" \
  --web-port 8080 --web-allow-write
```

Note on `.alien-harness.sexp` trust boundaries: untrusted workspace config can
set non-security defaults (`model`, `prompt-cache`, `embed-model`, and
workspace-confined relative `skills-dirs`) and may tighten tool policies
(`allow` -> `ask` -> `deny`), but can never escalate `write-policy` or
`bash-policy`, override `provider`/`api-dialect`, or redirect `embed-url`.

### OS-Native Kernel `bash` Sandboxing & Fail-Closed Lifecycle Hooks

```sh
ANTHROPIC_API_KEY=... ./build/alien-harness --ui tui \
  --live-llm --provider anthropic --model "$MODEL" \
  --workspace /path/to/project \
  --allow-write --allow-bash \
  --sandbox auto --sandbox-net deny \
  --hooks-file ~/.alien-harness/hooks.json
```

Sandbox and hook flags:
- `--sandbox <off|auto|strict>` (also `--sandbox=...`): Select kernel
  confinement for `bash` and subprocess workers (`--sandbox` alone defaults to
  `auto`; any mode other than `off` fails closed if no verified kernel backend
  can enforce the policy; under `--sandbox strict`, Linux requires mount/PID
  namespaces via `bwrap` or `unshare` with inode-pinned workspace views, plus a
  network namespace when `--sandbox-net deny` is active; under `--sandbox auto`
  with `--sandbox-net deny`, Linux prefers `bwrap`/`unshare` with netns +
  seccomp-BPF and falls back on userns-restricted hosts to Landlock ABI v3+
  with FD sanitization,
  `LANDLOCK_SCOPE_SIGNAL` on ABI >= 6, and seccomp-BPF external network +
  `io_uring` denial, without PID/mount namespaces or metadata restrictions like
  `chmod`/`setxattr`, while macOS Seatbelt under `--sandbox auto` uses
  pathname-based SBPL rules and permits reads from standard system roots such
  as `/Library` and `/opt` for toolchain compatibility without inode-level
  protection against external parent renames).
- `--sandbox-net <deny|allow>` (default `deny`): Control network egress inside
  sandboxed commands.
- `--sandbox-rw <path>` / `--sandbox-ro <path>` (repeatable): Grant additional
  explicit absolute read-write or read-only paths inside the sandbox (invalid
  paths fail closed upfront).
- `--hooks-file <path>` (repeatable): Load operator-trusted `PreToolUse` /
  `PostToolUse` JSON hook rules in addition to `~/.alien-harness/hooks.json`
  (fail-closed by default unless opted out with `"on_error": "allow"`, while
  exit code `2` always denies).
- `--trust-repo-hooks`: Opt in to executing workspace-confined
  `.agents/hooks.json` hooks via pinned workspace FD (`O_NOFOLLOW`, with
  kernel-pinned `cwd` `(dev, ino)` verification before command exec; skipped by
  default when inspecting untrusted repositories; operator rules always
  re-validate any repo hook argument rewrite).

### Persistent Daemon, `--ui agentview` Split TUI, and `--mode acp`

```sh
# Start persistent background daemon (shared warm MCP pool + global AIMD cwnd)
# On macOS or Linux hosts without /proc/self/fd, pass --volatile-sessions explicitly
./build/alien-harness daemon start --daemon-port 7420 --sandbox auto

# Create detached sessions and send async prompts (use -- before flag-like text)
./build/alien-harness daemon new build-lane /path/to/project
./build/alien-harness daemon prompt <session-id> -- "/note release ready"
./build/alien-harness daemon approve <session-id> <approval-id> allow

# Inspect a session startup couldn't restore, then repair or delete it.
# The workspace is optional when the original directory has come back.
./build/alien-harness daemon inspect <session-id>
./build/alien-harness daemon repair <session-id> /path/to/moved-project
./build/alien-harness daemon delete <session-id>

# Open multi-session inbox split TUI (detaches cleanly on 'q')
./build/alien-harness --ui agentview

# Plug directly into ACP-compatible IDEs (Zed, JetBrains, Neovim, Node.js/libuv clients)
./build/alien-harness --mode acp --workspace /path/to/project --sandbox auto
```

Daemon sessions default to FD-anchored on-disk AlienDB (`"storage":"durable-fd"`, `DurableTier2Sync` via `/proc/self/fd/<fd>`) on Linux and fail closed when `/proc/self/fd` is unavailable unless `--volatile-sessions` is passed (`"storage":"volatile-memory"`, `DurableMemory`). ACP writes through non-blocking ACR dirty-I/O on pipes/FIFOs/TTYs and directly through inherited fd 1 on regular files and libuv/Node sockets (zero pathname reopen).

### Offline Supervised RPC Mode (Default -- Zero Outbound Network Calls)

```sh
./build/alien-harness --mode rpc \
  --db /tmp/my-harness-db \
  --provider anthropic \
  --model "$MODEL" \
  --failover-ladder "anthropic/$MODEL,openai/$FALLBACK_MODEL"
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
  --model "$MODEL" \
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
  --model "$LOCAL_MODEL" \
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
  into the live blackboard and FTS/vector indexes. AlienDB branches isolate
  blackboard notes (including the workspace code index) while keeping tasks,
  locks, mailbox, and your active conversation transcript session-wide; pass a
  `.jsonl` session file to `switch_session` to load a saved Pi conversation
  transcript instead.
- `/branches`: List all persisted copy-on-write session branches and their head LSNs.
- `/diff <branch-a> <branch-b>`: Show row-level inserted/updated/deleted counts.
- `/merge <base> <ours> <theirs> [target]`: Perform a 3-way row-level merge of
  `<ours>` and `<theirs>` via `<base>` onto `<target>` (default `<ours>`) and
  apply atomically to the live database.
- `/rewind <branch> <lsn>`: Restore `<branch>`'s historical blackboard snapshot
  as of `lsn` directly into the live database and indexes.
- `/spawn-branch <name> <task...>`: Fork a detached copy-on-write AlienDB
  branch, run an in-process supervised green-actor subagent on it, 3-way merge
  findings back on clean completion, or roll back cleanly on fault/abort.
- `/index`: Incrementally scan workspace source files (skipping unchanged
  FNV-1a hashes) and index line-bounded chunks into AlienDB hybrid BM25 +
  vector memory (using `--embed-url` dense embeddings when configured).
- `/cost`: Show cumulative session turns, input/output/cache tokens, and exact
  micro-USD spend.
- `/skills` / `/skill:<name> [args]`: List discovered `SKILL.md` skills or
  load and apply a skill on demand.
- `/hooks` / `/sandbox`: Inspect active fail-closed hooks and kernel sandbox
  backend status.
- `/mcp`: List connected MCP servers and discovered tool counts, resources,
  and prompts.
- `/bg <cmd>` and `/jobs`: Run background shell jobs, then list, tail, or kill
  them within the active session.
- `/resume [query|<id>]`: Fuzzy-search persisted workspace sessions, or load
  one directly by identifier.
- `/allow`: Add, list, or clear session-scoped tool approval rules within the
  startup policy ceiling.
- `/spawn-worktree <id1:task1> ; <id2:task2>`: Run concurrent worktree
  subagent lanes, with `/spawn-worktree merge <ids...>` for the merge.
- `/compact`: Compact earlier history into a structured checkpoint while
  keeping the retained tail and journal aligned.

### Scripted Mock Evaluation

The mock provider in `tools/bench/mock_provider.aln` isn't a model. It
replays each corpus task's known solution from the tool-call identifiers
already in the conversation, adapts argument names to the tools a client
advertises, and returns fixed usage counts. The runner starts it itself and
labels the evidence as mock, with performance ratios omitted:

```sh
make ALIEN_DIR=/path/to/alien build-eval-gates
./build/eval-runner --mock --baseline-cmd /path/to/pi \
  --opencode-cmd /path/to/opencode --trials 3 --out /tmp/mock-evidence
```

Drop a baseline you don't have. The runner declares the mock model as an explicit chat-completions entry for each baseline, so a catalog dialect can't send it elsewhere. `./build/mock-provider --port 0` also serves
the same provider on its own for pointing a harness at the corpus by hand.

## Workspace Configuration (`.alien-harness.sexp`)

Place an optional `.alien-harness.sexp` file at the workspace root to set
non-security project defaults (explicit CLI flags always take precedence, and
workspace config can only tighten -- never relax -- `write-policy`,
`bash-policy`, or `max-turns`):

```lisp
((model "<model>")
 (prompt-cache t)
 (max-turns 10)
 (embed-model "<embedding-model>")
 (skills-dirs (".alien-harness/skills" ".agents/skills")))
```

## Architecture

See [docs/architecture.md](docs/architecture.md) for module boundaries,
durability invariants, streaming wire codecs, and test coverage (`T1` through
`T47` plus the conformance, fault, resume, and deterministic evaluation
gates), [docs/v0.10.0-design.md](docs/v0.10.0-design.md) for the control-plane
design, [docs/v0.10.0-release.md](docs/v0.10.0-release.md) for that release,
and [docs/v0.10.1-release.md](docs/v0.10.1-release.md) for the trust fixes
that followed it.

## License

MIT. See [LICENSE](LICENSE).
