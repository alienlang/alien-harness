# Alien Repository Template Makefile
# Pin your upstream Alien checkout via ALIEN_DIR (matching ALIEN_REV).

ALIEN_DIR ?= ../alien
ALIEN_BIN_DIR := $(ALIEN_DIR)/build
ALIEN_LIB_DIR := $(ALIEN_DIR)/lib
ALIEN := $(ALIEN_BIN_DIR)/alien
ALIEN_RUN := $(ALIEN_BIN_DIR)/alien-run
ALIEN_FMT := $(ALIEN_BIN_DIR)/alien-fmt
CHECK_HEAD ?= HEAD

.PHONY: install-hooks check build build-binaries build-harness build-rpc-e2e build-control-runtime build-conformance build-sandbox build-win64 test test-self test-rpc-e2e run-conformance test-conformance bench clean

# Atomically install immutable trusted hooks, all 5 Alien toolchain binaries, Alien lib/,
# and tools/scripts/ into <git-common-dir>/alien-trusted-hooks.d/v-<sha256-16>, verify
# check_pre_push.aln --self-test from the snapshot, and point core.hooksPath at it.
install-hooks:
	@set -eu; \
	if command -v sha256sum >/dev/null 2>&1; then \
	  SHA_CMD="sha256sum"; \
	  SHA_CHK="sha256sum -c --status"; \
	elif command -v shasum >/dev/null 2>&1; then \
	  SHA_CMD="shasum -a 256"; \
	  SHA_CHK="shasum -a 256 -c -s"; \
	else \
	  echo "install-hooks: neither sha256sum nor shasum found (fail-closed)" >&2; \
	  exit 1; \
	fi; \
	for bin in alien alien-compiler alien-fmt alien-run alien-test; do \
	  if [ ! -x "$(ALIEN_BIN_DIR)/$$bin" ]; then \
	    echo "install-hooks: missing $(ALIEN_BIN_DIR)/$$bin (set ALIEN_DIR or build Alien toolchain)" >&2; \
	    exit 1; \
	  fi; \
	done; \
	if [ ! -d "$(ALIEN_LIB_DIR)" ]; then \
	  echo "install-hooks: missing $(ALIEN_LIB_DIR) (set ALIEN_DIR to your alien checkout)" >&2; \
	  exit 1; \
	fi; \
	CDIR=$$(cd "$$(git -c core.hooksPath=/dev/null rev-parse --git-common-dir)" && pwd -P); \
	VROOT="$$CDIR/alien-trusted-hooks.d"; \
	mkdir -p "$$VROOT"; \
	STAGE=$$(mktemp -d "$$VROOT/stage-XXXXXXXX"); \
	INV_TMP=$$(mktemp -d "$${TMPDIR:-/tmp}/install-hooks-inv-XXXXXX"); \
	cleanup() { \
	  if [ -n "$$STAGE" ] && [ -d "$$STAGE" ]; then \
	    chmod -R u+w "$$STAGE" 2>/dev/null || true; \
	    rm -rf "$$STAGE"; \
	    STAGE=""; \
	  fi; \
	  if [ -n "$$INV_TMP" ] && [ -d "$$INV_TMP" ]; then rm -rf "$$INV_TMP"; INV_TMP=""; fi; \
	}; \
	on_sig() { cleanup; exit 130; }; \
	trap 'cleanup' EXIT; \
	trap 'on_sig' HUP INT TERM; \
	mkdir -p "$$STAGE/tools"; \
	cp -f .githooks/pre-commit "$$STAGE/pre-commit"; \
	cp -f .githooks/pre-push "$$STAGE/pre-push"; \
	for bin in alien alien-compiler alien-fmt alien-run alien-test; do \
	  cp -f "$(ALIEN_BIN_DIR)/$$bin" "$$STAGE/$$bin"; \
	done; \
	cp -R "$(ALIEN_LIB_DIR)" "$$STAGE/lib"; \
	cp -R tools/scripts "$$STAGE/tools/scripts"; \
	find "$$STAGE" ! -type f ! -type d > "$$INV_TMP/stage.bad"; \
	if [ -s "$$INV_TMP/stage.bad" ]; then \
	  echo "install-hooks: symlinks or special files forbidden inside snapshot (fail-closed)" >&2; \
	  exit 1; \
	fi; \
	chmod 0755 "$$STAGE/pre-commit" "$$STAGE/pre-push" "$$STAGE/alien" "$$STAGE/alien-compiler" \
	  "$$STAGE/alien-fmt" "$$STAGE/alien-run" "$$STAGE/alien-test" "$$STAGE/tools/scripts/check_pre_push.aln"; \
	PATH="/usr/bin:/bin" "$$STAGE/alien-run" --lib-dir "$$STAGE/lib" \
	  "$$STAGE/tools/scripts/check_pre_push.aln" --self-test >/dev/null; \
	(cd "$$STAGE" && LC_ALL=C find . ! -name . -print0 > "$$INV_TMP/stage.all.nul"); \
	tr '\n' '\001' < "$$INV_TMP/stage.all.nul" | tr '\0' '\n' > "$$INV_TMP/stage.all.raw"; \
	if grep -q "$$(printf '\001')" "$$INV_TMP/stage.all.raw" 2>/dev/null; then \
	  echo "install-hooks: newline forbidden in snapshot path (fail-closed)" >&2; \
	  exit 1; \
	fi; \
	(cd "$$STAGE" && LC_ALL=C find lib tools/scripts -type f -print0 > "$$INV_TMP/sub.nul"); \
	{ printf '%s\n' pre-commit pre-push alien alien-compiler alien-fmt alien-run alien-test; \
	  tr '\0' '\n' < "$$INV_TMP/sub.nul"; } | LC_ALL=C sort > "$$INV_TMP/all.sorted"; \
	(cd "$$STAGE" && tr '\n' '\0' < "$$INV_TMP/all.sorted" | xargs -0 $$SHA_CMD > .hook-manifest.sha256); \
	HASH16=$$($$SHA_CMD "$$STAGE/.hook-manifest.sha256" | awk '{print substr($$1, 1, 16)}'); \
	find "$$STAGE/lib" "$$STAGE/tools/scripts" -type f -exec chmod 0444 {} +; \
	chmod 0555 "$$STAGE/pre-commit" "$$STAGE/pre-push" "$$STAGE/alien" "$$STAGE/alien-compiler" \
	  "$$STAGE/alien-fmt" "$$STAGE/alien-run" "$$STAGE/alien-test" "$$STAGE/tools/scripts/check_pre_push.aln"; \
	chmod 0444 "$$STAGE/.hook-manifest.sha256"; \
	chmod -R a-w "$$STAGE"; \
	VDIR="$$VROOT/v-$$HASH16"; \
	SBASE=$$(basename "$$STAGE"); \
	verify_vdir() { \
	  d="$$1"; \
	  [ -s "$$d/.hook-manifest.sha256" ] || return 1; \
	  find "$$d" ! -type f ! -type d > "$$INV_TMP/chk.bad" || return 1; \
	  [ ! -s "$$INV_TMP/chk.bad" ] || return 1; \
	  cmp -s "$$STAGE/.hook-manifest.sha256" "$$d/.hook-manifest.sha256" || return 1; \
	  (cd "$$d" && LC_ALL=C find . ! -name . -print0 > "$$INV_TMP/chk.all.nul") || return 1; \
	  tr '\n' '\001' < "$$INV_TMP/chk.all.nul" | tr '\0' '\n' > "$$INV_TMP/chk.all.raw"; \
	  if grep -q "$$(printf '\001')" "$$INV_TMP/chk.all.raw" 2>/dev/null; then return 1; fi; \
	  (cd "$$d" && LC_ALL=C find . -type f ! -path './.hook-manifest.sha256' -print0 > "$$INV_TMP/chk.nul") || return 1; \
	  tr '\0' '\n' < "$$INV_TMP/chk.nul" | sed 's|^\./||' | LC_ALL=C sort > "$$INV_TMP/chk.actual"; \
	  awk '{sub(/^[^[:space:]]+[[:space:]]+\*?/, ""); print}' "$$d/.hook-manifest.sha256" | LC_ALL=C sort > "$$INV_TMP/chk.expect"; \
	  cmp -s "$$INV_TMP/chk.actual" "$$INV_TMP/chk.expect" || return 1; \
	  (cd "$$d" && $$SHA_CHK .hook-manifest.sha256); \
	}; \
	if ! verify_vdir "$$STAGE"; then \
	  echo "install-hooks: freshly staged snapshot failed pre-publish inventory/manifest check (fail-closed)" >&2; \
	  exit 1; \
	fi; \
	if [ -d "$$VDIR" ]; then \
	  if verify_vdir "$$VDIR"; then \
	    cleanup; \
	  else \
	    echo "install-hooks: existing snapshot $$VDIR failed integrity check (fail-closed); recover with: chmod -R u+w '$$VDIR' && rm -rf '$$VDIR' && make ALIEN_DIR=<path-to-alien> install-hooks" >&2; \
	    exit 1; \
	  fi; \
	else \
	  if mv -T "$$STAGE" "$$VDIR" 2>/dev/null; then \
	    STAGE=""; \
	  elif [ ! -d "$$VDIR" ] && mv "$$STAGE" "$$VDIR" 2>/dev/null && [ ! -e "$$VDIR/$$SBASE" ]; then \
	    STAGE=""; \
	  elif [ -d "$$VDIR" ] && verify_vdir "$$VDIR"; then \
	    cleanup; \
	  else \
	    echo "install-hooks: failed to atomically publish snapshot $$VDIR" >&2; \
	    exit 1; \
	  fi; \
	fi; \
	set_cfg() { \
	  scope="$$1"; \
	  n=0; \
	  until git config "$$scope" core.hooksPath "$$VDIR" 2>/dev/null; do \
	    n=$$((n + 1)); \
	    if [ "$$n" -ge 40 ]; then git config "$$scope" core.hooksPath "$$VDIR"; fi; \
	    sleep 0.05; \
	  done; \
	}; \
	set_cfg --local; \
	SCOPE=""; \
	if [ "$$(git config --bool --get extensions.worktreeConfig 2>/dev/null || echo false)" = "true" ]; then \
	  set_cfg --worktree; \
	  SCOPE=" (worktree + local config)"; \
	fi; \
	EFF=$$(git config --includes --get core.hooksPath 2>/dev/null || true); \
	if [ "$$EFF" != "$$VDIR" ]; then \
	  echo "install-hooks: effective core.hooksPath ('$$EFF') != '$$VDIR'; inspect 'git config --show-origin --includes --get-all core.hooksPath'" >&2; \
	  exit 1; \
	fi; \
	echo "[OK] Installed and verified trusted hooks + 5-binary toolchain in $$VDIR$$SCOPE"

# Run the Pure-Alien gate self-test, staged/HEAD gate check, and alien-fmt --check on tracked .aln/.als files.
# The kill scan in this target has a specific history worth keeping. A hook
# teardown once passed a bare negative PGID to /bin/kill, Ubuntu's procps
# parsed only its first digit, and a group starting with 1 became kill(-1),
# which killed the CI runner and every watchdog alongside the hook.
check:
	@set -eu; \
	if [ ! -x "$(ALIEN_RUN)" ] || [ ! -x "$(ALIEN_FMT)" ]; then \
	  echo "check: missing $(ALIEN_RUN) or $(ALIEN_FMT) (set ALIEN_DIR to your alien checkout)" >&2; \
	  exit 1; \
	fi; \
	ALIEN_TRUSTED_FMT="$(ALIEN_FMT)" "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" tools/scripts/check_pre_push.aln --self-test; \
	TREF=$$(git -c core.hooksPath=/dev/null show-ref --verify --hash refs/remotes/origin/main 2>/dev/null || true); \
	if [ -n "$$TREF" ]; then \
	  ALIEN_TRUSTED_FMT="$(ALIEN_FMT)" "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" tools/scripts/check_pre_push.aln --staged --trusted-ref "$$TREF"; \
	  HEAD_SHA=$$(git -c core.hooksPath=/dev/null rev-parse --verify --end-of-options "$(CHECK_HEAD)^{commit}") || { \
	    echo "check: cannot resolve CHECK_HEAD='$(CHECK_HEAD)' to a commit (fail-closed)" >&2; \
	    exit 1; \
	  }; \
	  if [ "$$HEAD_SHA" != "$$TREF" ]; then \
	    ALIEN_TRUSTED_FMT="$(ALIEN_FMT)" "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" tools/scripts/check_pre_push.aln \
	      --base "$$TREF" --head "$$HEAD_SHA" --trusted-ref "$$TREF" --skip-review-trailer; \
	  fi; \
	elif git -c core.hooksPath=/dev/null rev-parse --verify HEAD >/dev/null 2>&1 || \
	     [ -n "$$(git -c core.hooksPath=/dev/null ls-files --cached | head -n 1)" ]; then \
	  ALIEN_TRUSTED_FMT="$(ALIEN_FMT)" "$(ALIEN_RUN)" --lib-dir "$(ALIEN_LIB_DIR)" tools/scripts/check_pre_push.aln --staged --bootstrap; \
	fi; \
	if ! git -c core.hooksPath=/dev/null ls-files src tests tools .github Makefile | xargs awk 'function isneg(s) { return (s ~ /\(cat "-"/ || s ~ /"-\$$/ || s ~ /[[:space:]]-\$$/ || s ~ /k[i]ll[[:space:]]+(-[A-Za-z0-9]+[[:space:]]+)?(-s[[:space:]]+[A-Za-z0-9]+[[:space:]]+)?-[1-9][0-9]+/) } function iskill(s) { return (s ~ /(^|[^A-Za-z-])k[i]ll[[:space:]]/ || s ~ /"\/bin\/k[i]ll"/ || s ~ /"\/usr\/bin\/k[i]ll"/ || s ~ /"k[i]ll"/) } function issafe(s) { return (s ~ /[[:space:]]--[[:space:]]/ || s ~ /"--"/) } FNR == 1 { prev = "" } { cur = $$0; joined = prev " " cur; if (isneg(cur) && ((iskill(cur) && !issafe(cur)) || (iskill(joined) && !issafe(joined)))) { print FILENAME ":" FNR ": " cur; bad = 1 } prev = cur } END { exit bad }'; then echo "check: a negative process-group id reaches kill without --, and procps kill would parse it as an option" >&2; exit 1; fi; \
	git -c core.hooksPath=/dev/null ls-files -z ':(icase)*.aln' ':(icase)*.als' | \
	  xargs -0 sh -c 'fmt="$$1"; shift; if [ "$$#" -gt 0 ]; then "$$fmt" --check -- "$$@"; fi' _ "$(ALIEN_FMT)"

# Compile pure-Alien native binaries (strict-types + ACR actor runtime at -O2).
# Set ALIEN_TARGET (e.g. aarch64-apple-darwin) to target a specific platform; Darwin uses --link-exe.
# Reusable shell recipe to build and atomically publish alien-sandbox into $$SBX_DEST_DIR (no recursive Make).
SBX_OUT_DIR ?= build
ALIEN_TARGET ?=
define BUILD_SANDBOX_SH
set -eu; \
umask 022; \
if [ "$$(uname -s)" = "Linux" ] && ! printf '%s' "$(ALIEN_TARGET)" | grep -q "darwin"; then \
  SBX_TGT="x86-64-linux"; SBX_SRC="src/sandbox_helper/linux_sandbox_x64.als"; \
  if [ "$$(uname -m)" = "aarch64" ] || printf '%s' "$(ALIEN_TARGET)" | grep -q "aarch64"; then \
    SBX_TGT="aarch64-linux"; SBX_SRC="src/sandbox_helper/linux_sandbox_a64.als"; \
  fi; \
  if [ -L "$$SBX_DEST_DIR" ]; then echo "error: $$SBX_DEST_DIR must not be a symlink" >&2; exit 1; fi; \
  mkdir -p "$$SBX_DEST_DIR"; \
  chmod 0755 "$$SBX_DEST_DIR"; \
  if [ -L "$$SBX_DEST_DIR" ] || [ ! -d "$$SBX_DEST_DIR" ] || [ "$$(stat -c '%u' "$$SBX_DEST_DIR")" != "$$(id -u)" ] || [ "$$(( 0$$(stat -c '%a' "$$SBX_DEST_DIR") & 022 ))" -ne 0 ]; then \
    echo "error: $$SBX_DEST_DIR directory must be owner-owned and not group/world-writable" >&2; exit 1; \
  fi; \
  SBX_TMP=$$(umask 077 && mktemp -d "$$SBX_DEST_DIR/.sbx-stage-XXXXXX"); \
  trap 'rm -rf "$$SBX_TMP"' EXIT; \
  if [ "$$(stat -c '%d' "$$SBX_DEST_DIR")" != "$$(stat -c '%d' "$$SBX_TMP")" ]; then \
    echo "error: staging directory must reside on destination filesystem" >&2; exit 1; \
  fi; \
  "$(ALIEN)" --alien-s --allow-syscall --target "$$SBX_TGT" --file "$$SBX_SRC" --out-obj "$$SBX_TMP/alien-sandbox.o" || exit 1; \
  ld -nostdlib -static -e sbx_entry -o "$$SBX_TMP/alien-sandbox" "$$SBX_TMP/alien-sandbox.o" || exit 1; \
  chmod 0755 "$$SBX_TMP/alien-sandbox" || exit 1; \
  mv -f -T "$$SBX_TMP/alien-sandbox" "$$SBX_DEST_DIR/alien-sandbox" || exit 1; \
  rm -rf "$$SBX_TMP"; \
  trap - EXIT; \
fi
endef

build-sandbox:
	@SBX_DEST_DIR="$(SBX_OUT_DIR)"; $(BUILD_SANDBOX_SH)

# Every recipe that writes binaries into build/ starts here: a real directory, and nothing group-writable.
define BUILD_DIR_SH
umask 022; \
	if [ -L build ]; then echo "error: build must not be a symlink" >&2; exit 1; fi; \
	mkdir -p build; \
	chmod 0755 build
endef

# Shared shell setup for the binary builds, which stay separate targets so CI can
# time and name each compilation instead of losing a hang inside one long recipe.
define BUILD_SETUP_SH
set -eu; \
$(BUILD_DIR_SH); \
TARGET_ARGS=""; \
OUT_FLAG="--out-elf"; \
if [ -n "$(ALIEN_TARGET)" ]; then TARGET_ARGS="--target $(ALIEN_TARGET)"; fi; \
if [ "$$(uname -s)" = "Darwin" ] || printf '%s' "$(ALIEN_TARGET)" | grep -q "darwin"; then \
  OUT_FLAG="--link-exe"; \
fi
endef

# Pure capability checks plus the harness binary.
build-harness:
	@$(BUILD_SETUP_SH); \
	"$(ALIEN)" --check-only --strict-types --caps none --lib-dir src --lib-dir "$(ALIEN_LIB_DIR)" --file src/alien_harness/schema.aln; \
	"$(ALIEN)" --check-only --strict-types --caps none --lib-dir src --lib-dir "$(ALIEN_LIB_DIR)" --file src/alien_harness/control_plane.aln; \
	"$(ALIEN)" --check-only --strict-types --caps none --lib-dir src --lib-dir "$(ALIEN_LIB_DIR)" --file src/alien_harness/selftest_v10_cp.aln; \
	"$(ALIEN)" --check-only --strict-types --caps none --lib-dir src --lib-dir "$(ALIEN_LIB_DIR)" --file src/alien_harness/rpc_wire.aln; \
	"$(ALIEN)" --check-only --strict-types --caps none --lib-dir src --lib-dir "$(ALIEN_LIB_DIR)" --file src/alien_harness/memory_ext.aln; \
	"$(ALIEN)" --check-only --strict-types --caps none --lib-dir src --lib-dir "$(ALIEN_LIB_DIR)" --file src/alien_harness/llm_cost.aln; \
	"$(ALIEN)" --acr $$TARGET_ARGS --strict-types -O2 --lib-dir src/platform/posix --lib-dir src --lib-dir "$(ALIEN_LIB_DIR)" --file src/main.aln $$OUT_FLAG build/alien-harness

# Live RPC end-to-end test binary only.
build-rpc-e2e:
	@$(BUILD_SETUP_SH); \
	"$(ALIEN)" --acr $$TARGET_ARGS --strict-types -O2 --lib-dir src/platform/posix --lib-dir src --lib-dir "$(ALIEN_LIB_DIR)" --file tests/rpc_e2e_test.aln $$OUT_FLAG build/rpc-e2e-test

# Control-plane runtime test binary only.
build-control-runtime:
	@$(BUILD_SETUP_SH); \
	"$(ALIEN)" --acr $$TARGET_ARGS --strict-types -O2 --lib-dir src/platform/posix --lib-dir src --lib-dir "$(ALIEN_LIB_DIR)" --file tests/control_runtime_test.aln $$OUT_FLAG build/control-runtime-test

# Recorded-frame conformance runner only. It needs the toolchain and nothing else, so CI
# builds it first and a compiler hang here cannot hide behind the harness build.
build-conformance:
	@$(BUILD_SETUP_SH); \
	"$(ALIEN)" --acr $$TARGET_ARGS --strict-types -O2 --lib-dir src/platform/posix --lib-dir src --lib-dir "$(ALIEN_LIB_DIR)" --file tests/rpc_conformance_test.aln $$OUT_FLAG build/rpc-conformance-test

build-binaries: build-harness build-rpc-e2e build-control-runtime build-conformance

build: build-binaries build-sandbox

# Cross-compile native Windows x86-64 ACR COFF object (link on Windows with lld-link/link.exe).
build-win64:
	@set -eu; \
	mkdir -p build; \
	"$(ALIEN)" --target win64 --acr --strict-types -O2 --lib-dir src/platform/win --lib-dir src --lib-dir "$(ALIEN_LIB_DIR)" --file src/main.aln --out-obj build/alien-harness-win64.obj

# Pick how the fault and resume gates run. Strict v0.10 is the default whatever version string the
# binary reports; an older binary needs an explicit V10_COMPAT=1, and any other value is an error.
V10_STRICT ?=
V10_COMPAT ?=
define V10_FLAG_SH
case "$(V10_STRICT)/$(V10_COMPAT)" in \
	    /|1/) V10_FLAG="--strict-v10" ;; \
	    /1) V10_FLAG="--pre-v10-compat" ;; \
	    *) echo "set V10_COMPAT=1 for a pre-v0.10 binary, or neither variable (V10_STRICT='$(V10_STRICT)' V10_COMPAT='$(V10_COMPAT)')" >&2; exit 2 ;; \
	  esac
endef

# Sandbox destination regression, 47-suite self-test, and GC 64 KiB stress. The run
# targets below deliberately have no build prerequisites: CI builds each binary in its
# own timed step, and a prerequisite here would quietly rebuild everything.
test-self:
	@set -eu; \
	if [ "$$(uname -s)" = "Linux" ]; then \
	  SBX_REG=$$(umask 077 && mktemp -d); \
	  trap 'rm -rf "$$SBX_REG"' EXIT; \
	  mkdir -p "$$SBX_REG/alien-sandbox"; \
	  set +e; (SBX_DEST_DIR="$$SBX_REG"; $(BUILD_SANDBOX_SH)) >/dev/null 2>&1; SBX_RC=$$?; set -e; \
	  if [ "$$SBX_RC" -eq 0 ]; then \
	    echo "FAIL: build-sandbox must fail when destination is a directory" >&2; exit 1; \
	  fi; \
	  if [ -e "$$SBX_REG/alien-sandbox/alien-sandbox" ]; then \
	    echo "FAIL: build-sandbox moved helper inside existing destination directory" >&2; exit 1; \
	  fi; \
	  rm -rf "$$SBX_REG"; \
	  trap - EXIT; \
	fi; \
	./build/alien-harness --self-test; \
	gc_out="$$(./build/alien-harness --gc-size 65536 --self-test)"; \
	printf '%s\n' "$$gc_out"; \
	printf '%s\n' "$$gc_out" | grep -q "Self-test summary: 47/47 passed"

# Live RPC end-to-end suite, assuming build already ran.
test-rpc-e2e:
	./build/rpc-e2e-test

# Recorded-frame conformance, assuming build already ran.
run-conformance:
	@echo "running recorded-frame RPC conformance"
	./build/rpc-conformance-test

# Full test suite: template gate + strict pure checks + 47-suite self-test + GC 64 KiB stress + control-plane runtime + live RPC E2E + recorded-frame RPC conformance + deterministic fault/resume/eval gates.
test: check build build-eval-gates
	@set -eu; \
	if [ -n "$(ALIEN_TARGET)" ]; then \
	  echo "Built binaries for $(ALIEN_TARGET); skipping host test execution."; \
	else \
	  $(MAKE) test-self; \
	  ./build/control-runtime-test; \
	  $(MAKE) test-rpc-e2e; \
	  $(MAKE) run-conformance; \
	  $(V10_FLAG_SH); \
	  ./build/fault-injection-test $$V10_FLAG; \
	  ./build/resume-recovery-test $$V10_FLAG; \
	  ./build/eval-runner --out build/eval-evidence-deterministic; \
	  ./build/mock-provider-test; \
	  ./build/eval-runner --mock --tasks T5_fault_429_and_reset --trials 1 --timeout-s 60 --fleet-mem-sessions 0 --out build/eval-evidence-mock; \
	fi

# Recorded-frame RPC conformance only (fixtures are Linux-labelled and skip elsewhere).
test-conformance: build
	./build/rpc-conformance-test

# Run measured AlienDB WAL, BM25 recall, and live actor crash-recovery microbenchmarks.
bench: build
	./build/alien-harness --bench

# Fault injection (Gate 3), interruption + resume (Gate 4), and deterministic evaluation (Gate 6) gates.
.PHONY: build-eval-gates test-faults test-resume eval-evidence-deterministic

build-eval-gates:
	@set -eu; \
	$(BUILD_DIR_SH); \
	TARGET_ARGS=""; OUT_FLAG="--out-elf"; \
	if [ -n "$(ALIEN_TARGET)" ]; then TARGET_ARGS="--target $(ALIEN_TARGET)"; fi; \
	if [ "$$(uname -s)" = "Darwin" ] || printf '%s' "$(ALIEN_TARGET)" | grep -q "darwin"; then OUT_FLAG="--link-exe"; fi; \
	"$(ALIEN)" --acr $$TARGET_ARGS --strict-types -O2 --lib-dir src/platform/posix --lib-dir src --lib-dir tools --lib-dir "$(ALIEN_LIB_DIR)" --file tests/fault_injection_test.aln $$OUT_FLAG build/fault-injection-test; \
	"$(ALIEN)" --acr $$TARGET_ARGS --strict-types -O2 --lib-dir src/platform/posix --lib-dir src --lib-dir tools --lib-dir "$(ALIEN_LIB_DIR)" --file tests/resume_recovery_test.aln $$OUT_FLAG build/resume-recovery-test; \
	"$(ALIEN)" --acr $$TARGET_ARGS --strict-types -O2 --lib-dir src --lib-dir tools --lib-dir "$(ALIEN_LIB_DIR)" --file tools/bench/eval_runner.aln $$OUT_FLAG build/eval-runner; \
	"$(ALIEN)" --acr $$TARGET_ARGS --strict-types -O2 --lib-dir tools --lib-dir "$(ALIEN_LIB_DIR)" --file tools/bench/mock_provider_main.aln $$OUT_FLAG build/mock-provider; \
	"$(ALIEN)" --acr $$TARGET_ARGS --strict-types -O2 --lib-dir tools --lib-dir "$(ALIEN_LIB_DIR)" --file tests/mock_provider_test.aln $$OUT_FLAG build/mock-provider-test

test-faults: build
	@set -eu; \
	$(BUILD_DIR_SH); \
	TARGET_ARGS=""; OUT_FLAG="--out-elf"; \
	if [ -n "$(ALIEN_TARGET)" ]; then TARGET_ARGS="--target $(ALIEN_TARGET)"; fi; \
	if [ "$$(uname -s)" = "Darwin" ] || printf '%s' "$(ALIEN_TARGET)" | grep -q "darwin"; then OUT_FLAG="--link-exe"; fi; \
	"$(ALIEN)" --acr $$TARGET_ARGS --strict-types -O2 --lib-dir src/platform/posix --lib-dir src --lib-dir tools --lib-dir "$(ALIEN_LIB_DIR)" --file tests/fault_injection_test.aln $$OUT_FLAG build/fault-injection-test; \
	if [ -n "$(ALIEN_TARGET)" ]; then \
	  echo "Built build/fault-injection-test for $(ALIEN_TARGET); skipping host execution."; \
	else \
	  $(V10_FLAG_SH); \
	  ./build/fault-injection-test $$V10_FLAG; \
	fi

test-resume: build
	@set -eu; \
	$(BUILD_DIR_SH); \
	TARGET_ARGS=""; OUT_FLAG="--out-elf"; \
	if [ -n "$(ALIEN_TARGET)" ]; then TARGET_ARGS="--target $(ALIEN_TARGET)"; fi; \
	if [ "$$(uname -s)" = "Darwin" ] || printf '%s' "$(ALIEN_TARGET)" | grep -q "darwin"; then OUT_FLAG="--link-exe"; fi; \
	"$(ALIEN)" --acr $$TARGET_ARGS --strict-types -O2 --lib-dir src/platform/posix --lib-dir src --lib-dir tools --lib-dir "$(ALIEN_LIB_DIR)" --file tests/resume_recovery_test.aln $$OUT_FLAG build/resume-recovery-test; \
	if [ -n "$(ALIEN_TARGET)" ]; then \
	  echo "Built build/resume-recovery-test for $(ALIEN_TARGET); skipping host execution."; \
	else \
	  $(V10_FLAG_SH); \
	  ./build/resume-recovery-test $$V10_FLAG; \
	fi

eval-evidence-deterministic: build
	@set -eu; \
	$(BUILD_DIR_SH); \
	TARGET_ARGS=""; OUT_FLAG="--out-elf"; \
	if [ -n "$(ALIEN_TARGET)" ]; then TARGET_ARGS="--target $(ALIEN_TARGET)"; fi; \
	if [ "$$(uname -s)" = "Darwin" ] || printf '%s' "$(ALIEN_TARGET)" | grep -q "darwin"; then OUT_FLAG="--link-exe"; fi; \
	"$(ALIEN)" --acr $$TARGET_ARGS --strict-types -O2 --lib-dir src --lib-dir tools --lib-dir "$(ALIEN_LIB_DIR)" --file tools/bench/eval_runner.aln $$OUT_FLAG build/eval-runner; \
	if [ -n "$(ALIEN_TARGET)" ]; then \
	  echo "Built build/eval-runner for $(ALIEN_TARGET); skipping host execution."; \
	else \
	  ./build/eval-runner --out build/eval-evidence-deterministic; \
	fi

# Remove compiled build artifacts.
clean:
	rm -rf build
