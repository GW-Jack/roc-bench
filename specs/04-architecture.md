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
2. Build repo `p` with both compilers (`roc build --timings --opt=speed`) in interleaved order (`x_ref, x, x, x_ref, ...`), recording `frontend_time` and `codegen_time`.
3. Verify `expected_stdout_blake3` for both built executables (if mismatch → abort and upload `MISCOMPILE` alert immediately!).
4. Run warmup iterations, then execute $B$ interleaved runtime pairs (`x_ref, x, x, x_ref, ...`), capturing wall-clock `runtime` and `peak_rss` (`getrusage` / `/usr/bin/time` / `perf_event_open` where available).
5. Compute paired log-ratios $y_k^{(b)} = \log(M_k^{(b)}(x) / M_k^{(b)}(x_{\text{ref}}))$ and upload to coordinator.
6. Periodically (e.g., 1 in 15 jobs), coordinator sends an A/A null job (`x == x_ref`) to keep $\hat{\sigma}_{m,k}$ calibrated and detect thermal throttling or degraded nodes automatically.

---

## 4. Phased Implementation Roadmap

### Phase 1 — Mathematical Sandbox (`sim/`) — *Complete*
- Pure-Roc synthetic-world simulation validating conic low-rank + canary estimation, ROPE-aware PR classification, cold-start onboarding, profile synthesis, and in-flight decoupled active acquisition at >95% sparsity.

### Phase 2 — CLI & Website Prototypes Driven by Live Simulator Data
- Expose the exact `roc-bench` CLI subcommands (`gaps`, `try`, `pr status`, `ask`, `profiles`, `repo submit`) backed by the pure-Roc manifold engine.
- Build the read-only **"Fill Up the Bar" Milestone Website** prototype ("Beat Idiomatic C Across the Board") consuming real snapshots emitted by the estimator.

### Phase 3 — Two-Node Real Compiler Harness (Apple Silicon M5 + Dedicated Cloud x86-64)
- Implement the real sandboxed interleaved A/B runner wrapping `roc build --timings --opt=speed` + `clang -O3` C baseline builds.
- Onboard 8–12 real Roc benchmark repos (with idiomatic C baselines) and run A/A calibration studies on macOS arm64 + Linux x86-64 to validate real-world $\hat{\sigma}_{m,k}$ and verify the Student-$t_4$ noise model.

### Phase 4 — Coordinator Service, Unmerged `try` Cloud Pool, & Volunteer Fleet
- Stand up the stateful coordinator with append-only observation log and active scheduler.
- Enable `roc-bench try` against ephemeral cloud sandboxes for agent-driven compiler optimization loops.
- Open Tier-2 signed PR benchmarking to community volunteers and private-local enterprise workers, and launch the live public Milestone Website.
