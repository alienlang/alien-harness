# Repository Agent Instructions

This repository follows the canonical Alien engineering standards defined in
`alienlang/alien`. Read the upstream instructions and relevant role playbooks
before making changes:

- [Alien AGENTS.md](https://github.com/alienlang/alien/blob/main/AGENTS.md)
- [Performance playbook](https://github.com/alienlang/alien/blob/main/docs/agent-roles/perf.md)
- [Compiler playbook](https://github.com/alienlang/alien/blob/main/docs/agent-roles/compiler.md)
- [Reviewer playbook](https://github.com/alienlang/alien/blob/main/docs/agent-roles/reviewer.md)
- [Language migration playbook](https://github.com/alienlang/alien/blob/main/docs/agent-roles/burndown.md)
- [Docs and CI playbook](https://github.com/alienlang/alien/blob/main/docs/agent-roles/docs-ci.md)

## Repository-Specific Boundaries

- Scope: `alien-harness` is a 100% Pure-Alien (`.aln`) multi-agent runtime
  harness combining native Alien actor supervision (`one-for-one`,
  `rest-for-one`, `one-for-all`, sliding-window restart budgets, AIMD provider
  failover, and streaming OS subprocess workers), an embedded single-writer
  AlienDB state engine (Tier-2 `fdatasync` WAL + live BM25 full-text recall),
  and an open Pi-compatible JSONL RPC wire protocol with configurable host
  widget and capability-call keys.
- Keep all source code, scripts, and tests in Pure Alien (`.aln` or Typed
  Alien-S `.als`). `.alien-repo.sexp` carries an empty `allow-non-aln` list.
- Keep every protocol key, provider failover ladder, and wire adapter strictly
  generic and configurable via CLI flags (`--lanes-widget-key`,
  `--activity-widget-key`, `--call-protocol`, `--failover-ladder`). Never
  hardcode vendor-proprietary or private infrastructure identifiers.
- Verification commands:
  - `make ALIEN_DIR=/path/to/alien build`
  - `make ALIEN_DIR=/path/to/alien check`
  - `make ALIEN_DIR=/path/to/alien test`
  - `make ALIEN_DIR=/path/to/alien bench`

## Mandatory Upstreaming Policy

- General-purpose improvements to the Alien language, compiler, standard
  library, actor runtime, AlienDB, or shared developer tooling MUST be
  upstreamed to `https://github.com/alienlang/alien`.
- Do not fork or keep private copies of general Alien compiler, stdlib, or
  runtime fixes in this repository. Pin the upstream commit SHA in `ALIEN_REV`
  and update it once the upstream fix lands on `alienlang/alien` `main`.

## Hooks, Checks, and Commit Discipline

- Run `make ALIEN_DIR=/path/to/alien install-hooks` once per clone or worktree
  to install the immutable trusted hook snapshot and Alien toolchain outside
  the working tree.
- Run `make ALIEN_DIR=/path/to/alien check` and `make ALIEN_DIR=/path/to/alien test`
  before pushing.
- NEVER pass `--no-verify` or bypass `pre-commit` / `pre-push` checks.
- Use clean 7-bit ASCII English everywhere: zero em dashes, zero en dashes,
  and zero Markdown or HTML tables.
- Keep every source file at or below 3,000 physical lines, every function at
  or below 150 lines (target 80-100) with a 1-2 line `;;` docblock directly
  above it, and every directory at or below 50 direct tracked files.
- Format all `.aln` and `.als` files with `alien-fmt --check`.

## Canonical Commit Identity and Review

- Author and Committer identity:
  `Yariv Sadan <12111+yariv@users.noreply.github.com>`
  (or an email explicitly allowlisted via `ALIEN_ALLOWED_AUTHOR_EMAILS`).
- Bot-authored commits must include:
  `Co-authored-by: alienlang-bot[bot] <373006809+alienlang-bot[bot]@users.noreply.github.com>`
- Every push to `main` requires independent adversarial review first, with
  delta-only re-review after round 1 and a five-round cap. At round 5, stop
  opening new findings and settle what remains with an executable repro, test,
  or bench on base versus head. Public commits carry no review trailers and no
  model names; the gate rejects both, and review provenance belongs outside
  this repository.
- Pin the exact upstream `alienlang/alien` commit SHA in `ALIEN_REV` so local
  development and CI build against the same verified toolchain revision.
