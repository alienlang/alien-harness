# Changelog

All notable changes to `alien-harness` are grouped by calendar date (`America/Los_Angeles`).

## 2026-12-31

- `v0.9.2`: Closed the cancellation window between a worktree merge's restorability probe and `git apply`, so a late cancel or a nearly spent deadline stops the merge before Git runs and removes what the merge had staged. The probe also checks fresh files whenever a parent directory sits on another device, ordinary CI now links and self-tests the macOS binary, and T33 runs honestly under root and uncommon umasks.

## 2026-12-30

- `v0.9.1`: Fixed the T33 self-test on macOS 15, where Darwin refuses a setgid chmod in a foreign group instead of stripping the bit, and named each T33 subcase on failure. No product behavior changed.
- `v0.9.0`: Live streaming `bash`, background `/jobs`, parallel `/spawn-worktree` batch orchestration, fuzzy `/resume`, session-scoped `/allow`, MCP `resources`/`prompts` with OAuth 2.1 PKCE `0600` token store, structured compaction checkpoints, prompt-cache hit-rate telemetry, dispatch-aware MCP cancellation, and identity-verified rollback of failed worktree merges, which restores file and directory permissions, ownership, ACLs, and special mode bits, and reports anything it cannot restore. Merges that touch a file owned by another user are now refused.

## 2026-12-29

- `v0.8.0` (`57c6e20`, macOS follow-up `0c708ab`): Zero-Python native Typed Alien-S Linux sandbox helpers (`x86_64` and `aarch64`), SSRF-guarded `web_fetch`, multimodal image input across all four LLM dialects, hardened FD-confined git worktrees, Win64 platform overlay, durable ACP `session/load`, and portable anonymous-pipe macOS self-tests.
- `v0.7.2` (`14358a3`, `d1ee003`): Fixed macOS hook spawning and symlink-ancestor path canonicalization.
- `v0.7.1` (`9e104fd`, `22aab17`): Hardened Linux Landlock sandbox with seccomp-BPF network denial and FD sanitization.
- `v0.7.0` (`a2f29a9`): Added fail-closed `PreToolUse`/`PostToolUse` hooks, OS-native kernel bash sandbox (Seatbelt on macOS, Landlock + unshare on Linux), persistent HTTP/SSE daemon, Agent Client Protocol (`--mode acp`), and `agentview` split TUI.
- Repository gate cleanup (`4b7ec41`): Removed non-public review trailers and model identifiers from repository gates and docs.

## 2026-12-28

- `v0.6.0` (`e39de15`, `c6829e8`, `3b192dd`): Shipped interactive terminal UI with diff-preview approvals, prompt caching, OpenAI `/v1/responses`, micro-USD cost ledger, copy-on-write branch subagents, dense code indexing, live web SSE inspector, macOS/BSD portability hardening, and cross-compiled multi-platform release workflow.
- `v0.2` through `v0.4` (`a068e72`, `b591aff`, `99c217f`): Multi-provider streaming LLM client, core coding tools, stdio and HTTP/SSE MCP hub, embedded web UI inspector, isolated database branching, hybrid BM25 + SIMD vector recall, and upstream `acr-tls-abort!` TLS cancellation.

## 2026-12-27

- Initial Pure-Alien supervised multi-agent harness (`850f7d3`) with OTP-style supervision trees, AIMD 429 provider failover, durable AlienDB WAL store, and JSONL RPC protocol.
