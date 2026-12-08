# 04 — Distributed Architecture, Security, & Build Roadmap

## 1. System Topology

```mermaid
flowchart TB
    subgraph Dev["Developer / Coding Agent"]
        CLI["roc-bench CLI"]
    end

    subgraph Coord["Coordinator (Single Stateful Service)"]
        API["Bespoke Wire API (HTTPS)"]
        EST["Manifold Estimator (Conic IRLS + Chebyshev + Canary)"]
        SCHED["Decoupled Active Scheduler (In-Flight Cov Updates)"]
        SNAP["Read-Only Snapshot Publisher"]
        DB["Append-Only Observation Log + SQLite/LMDB State"]
    end

    subgraph Compute["Heterogeneous Compute Fleet"]
        CLOUD["Cloud Sandbox Pool (Draft `try` + Reference Nodes)"]
        VOL["Volunteer Workers (Signed Vetted PRs + Public Repos)"]
        PRIV["Private-Local Workers (Signed PRs + Proprietary Repos)"]
    end

    subgraph Web["Public Read-Only Website"]
        SITE["Static/Streaming Milestone Showcase & Package Explorer"]
    end

    CLI -->|"try / pr / gaps / ask / repo submit"| API
    API --> EST
    EST --> SCHED
    EST --> SNAP
    SNAP --> SITE
    CLOUD <-->|"poll job / upload paired log-ratios"| SCHED
    VOL <-->|"poll job / upload paired log-ratios"| SCHED
    PRIV <-->|"pull signed PR binaries / upload anonymized deltas"| SCHED
    EST <--> DB
```

### Design Principle: Keep the Coordinator Simple & Reproducible
- **Append-only observation log** is the single source of truth (`obs_id, timestamp, x, x_ref, p, m, y_frontend, y_codegen, y_runtime, y_rss, stdout_blake3, is_aa`).
- Because the entire estimator (`Estimator.roc` + `Manifold.roc` + `Scheduler.roc`) is pure and deterministic over the observation log, the full manifold state $\widehat{\mathcal{M}}$ can always be rebuilt from scratch, audited, or re-run with updated model hyperparameters.
- **No JSON in internal protocols or CLI:** Use a compact, line-oriented bespoke text/binary format for worker wire payloads, CLI output, and observation logs (consistent with Roc compiler conventions). The public website reads a pre-generated compact snapshot produced by the snapshot publisher.

---

## 2. Two-Tier Security & Trust Model

Benchmarking compiler PRs and community repos involves compiling and executing code. Security must be **structural and non-negotiable**:

### Tier 1 — Untrusted / Unmerged Drafts (`roc-bench try`)
- Triggered by developers or coding agents on local unmerged commits before opening a PR.
- **Execution boundary:** Runs **exclusively** on:
  1. The author's own registered local worker(s), and/or
  2. Dedicated ephemeral **cloud sandbox VMs** (e.g., Firecracker / gVisor / isolated container with no outbound network, strict CPU/RAM/time cgroup limits, and wiped rootfs per job).
- **Never** dispatched to other volunteers' machines.

### Tier 2 — Vetted PRs & Public Benchmark Corpus (Volunteer Fleet)
- A PR enters the volunteer fleet **only after explicit maintainer approval** (e.g., signed GitHub label/bot trigger or allowlisted commit hash).
- **Centralized ReleaseFast compiler builds:** Trusted build infrastructure compiles the approved Roc PR compiler binary in `ReleaseFast` mode (never Debug builds for performance data!) and signs its SHA-256 / BLAKE3 digest. Volunteers pull signed prebuilt compiler binaries rather than executing untrusted compiler build scripts.
- **Sandboxed benchmark execution on volunteer nodes:**
  - Network disabled during compile + run (`unshare -n` / container network=none / macOS `sandbox-exec` profile).
  - Read-only mounted benchmark source, scratch `/tmp` dir wiped between runs, non-root user, hard memory & wall-clock caps.
  - Verified output digest (`expected_stdout_blake3`) checked on every run to reject miscompilations immediately.

### Private-Local Repo Mode
- Organizations with proprietary Roc codebases run `roc-bench worker start --private-repos` on their own hardware.
- The worker pulls **signed Tier-2 PR binaries** and executes paired A/B benchmarks locally against their private repo.
- Only **anonymized paired log-ratios** $(y_0, \dots, y_{K-1})$, an opaque repo ID (`private-repo-#4`), hardware class $a(m)$, and inferred conic loadings $\hat{W}_p$ leave the machine—never source code, filenames, or binary artifacts.

---

## 3. Worker Execution Protocol (Zero-Drift Interleaved Pairing)

When a worker receives job `(x, x_ref, p, pairs=B)`:
1. Verify signatures of compiler binaries for `x` and `x_ref` and pinned commit hash of repo `p`.
2. Build repo `p` with both compilers, each at its variant's opt level (`roc build --timings --opt=<level>`), in interleaved order (`x_ref, x, x, x_ref, ...`) after one untimed build of each, recording `frontend_time` and `codegen_time` as the mean log ratio over the pairs. Every phase after the frontend counts as codegen, whichever backend ran.
3. Verify `expected_stdout_blake3` for both built executables (if mismatch → abort and upload `MISCOMPILE` alert immediately!).
4. Run warmup iterations, then execute $B$ interleaved runtime pairs (`x_ref, x, x, x_ref, ...`), capturing wall-clock `runtime` and `peak_rss` (`getrusage` / `/usr/bin/time` / `perf_event_open` where available).
5. Compute paired log-ratios $y_k^{(b)} = \log(M_k^{(b)}(x) / M_k^{(b)}(x_{\text{ref}}))$ and upload to coordinator.
6. Periodically (e.g., 1 in 15 jobs), coordinator sends an A/A null job (`x == x_ref`) to keep $\hat{\sigma}_{m,k}$ calibrated and detect thermal throttling or degraded nodes automatically.

---

## 4. Phased Implementation Roadmap

### Phase 1 — Mathematical Sandbox (`sim/`) — *Complete*
- Pure-Roc synthetic-world simulation validating conic low-rank + canary estimation, ROPE-aware PR classification, cold-start onboarding, profile synthesis, and in-flight decoupled active acquisition at >95% sparsity.

### Phase 2 — CLI & Website Prototypes Driven by Live Estimator Data — *Complete*
- Agent-first `roc-bench` CLI subcommands (`gaps`, `try`, `pr`, `compose`, `repro`, `ask`, `profiles`, `repo`, `worker`, `milestone`) backed by the pure-Roc manifold engine.
- Read-only **"Fill Up the Bar" Milestone Website** (`web/index.html`) consuming live bespoke plain-text snapshots (`/snapshot.txt` or offline `snapshot_data.js`).

### Phase 3 — Real Sandboxed Interleaved Runner & C-Baseline Corpus — *Complete*
- Native Zig runtime (`src/runner.zig`, `src/manifest.zig`, `src/crypto.zig`) wrapping `roc build --timings --opt=speed` + `clang -O3` Idiomatic C baselines with networkless OS sandboxing (`sandbox-exec` on macOS), exact nanosecond timing, per-child peak RSS, ReleaseFast build-mode guard, and BLAKE3 miscompile detection.
- Real deterministic Roc + Idiomatic C benchmark corpus under `benchmarks/` (`sieve_primes`, `tree_alloc`, `nbody`, `hash_mix`) with pinned stdout BLAKE3 hashes.

### Phase 4 — Stateful Coordinator, Two-Tier Trust, & Fleet Integration — *Complete*
- Stateful HTTP Coordinator (`src/coordinator.zig`, `src/store.zig`, `src/engine_bridge.zig`) with append-only observation log, in-flight job leases, Ed25519 worker & PR signing, two-tier trust enforcement (`try` drafts isolated to cloud/author nodes vs. vetted PRs on volunteer fleet), private-local repo mode, live website hosting, and automated end-to-end test suite (`tests/e2e.sh`).
