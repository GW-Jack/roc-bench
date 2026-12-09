# 02 — CLI & Agent Experience Specification

## 1. Design Philosophy

`roc-bench` is designed to be driven equally well by **coding agents** and **humans in a terminal**. Every operational task—testing compiler changes, exploring tradeoffs, submitting benchmarks, and running volunteer/cloud workers—lives in the CLI. There are **no chores on the website**.

### Core Ergonomic Rules
1. **Non-interactive by default:** Never block waiting for stdin prompts unless `--interactive` is explicitly passed. Every flag has sensible defaults.
2. **Compact, structured plain text:** Clean key-value headers + aligned tables readable by humans and LLMs directly without JSON token bloat. (Scripts needing strict parsing can pass `--tsv` or `--kv`.)
3. **Actionable `next:` footer:** Every command ends with 1–3 concrete, copy-pasteable follow-up commands based on the current result (e.g., an exact `repro` command when a canary fires).
4. **Deterministic exit codes:**
   - `0` — Confident pass / clean completion (`EXPANSION`, `SLIDE` within policy, `NO-OP`, verified repo, healthy worker).
   - `1` — Usage, auth, build, or network error (prints exact remediation).
   - `2` — In progress / still collecting (`COLLECTING`; confidence below threshold).
   - `3` — Action required (`DOMINATED` or **Canary Alert** triggered).

---

## 2. Command Reference

### 2.1 Compiler Optimization & Agent Loop

#### `roc-bench gaps [--milestone <id>]`
Shows the highest-leverage compiler optimization opportunities right now according to $\widehat{\mathcal{M}}$:
- Current milestone bar progress (e.g., **Beat Idiomatic C Across the Board**) and remaining gaps per bottleneck axis,
- Top preference profiles where `main` has the highest regret relative to $\widehat{\mathcal{M}}$,
- Steepest local tradeoff walls (where a true frontier-expanding algorithmic change yields the largest $\Delta\text{HV}$),
- Highest epistemic uncertainty regions (hardware/workload info multipliers).

#### `roc-bench [--opt <level>] round [NAME] [--compiler PATH] [--base PATH] [--base-opt <level>] [--suite S,..] [--repo R,..] [--filter Q] [--pairs 5] [--no-aa] [--no-c] [--keep-scratch]`
Runs one optimization round on this machine, start to finish, with no coordinator and no worker:
- **Subjects:** the candidate is `--compiler` built at `--opt`; the base is `--base` built at `--base-opt`. `--base` defaults to the candidate's binary and `--base-opt` to `--opt`, so two opt levels of one compiler can be compared, and a compiler against itself is a control.
- **Coverage:** every selected benchmark is measured exactly once per round (default suite `beat-c`). The fleet scheduler is not consulted.
- **Per benchmark:** `--pairs` interleaved build pairs, then `--pairs` interleaved run pairs unless the two executables' code is identical. Each delta is printed with its 95% interval over the pairs (Student-$t$, so three pairs earn a wide one), and compile cost also as instructions retired, which repeat almost exactly where time does not. The same spread goes to the engine with each observation.
- **Scope:** the round's store has one worker, this machine, so its verdict covers this machine's instruction set and says so on the `SCOPE` line; the other runtime factor reads `not measured`.
- **Apart:** the summary's geomeans count every benchmark, and the engine's typical change sets aside the benchmarks it lists as canaries or targeted wins. An `APART` line under the geomeans names those benchmarks, and the `next:` footer gives the `repro` command for the first.
- **Store:** measurements are recorded as a worker's would be, in a store that belongs to one base (`<data-dir>/rounds/<base blake3>-<opt>` unless `--data-dir` is given). The base's A/A calibration and C anchors are measured once per benchmark and reused by later rounds against that base. `pr status`, `repo list`, `repro` and `gaps` read the store through `--data-dir`.
- **Exit code:** the engine's verdict code, 1 if a benchmark could not be measured, 3 if the candidate's program printed something else than the base's.

#### `--opt <level>` (global)
The opt level the compiler a command names builds benchmarks with: `speed` (default), `size`, `native` or `dev`. A variant is a compiler binary at one opt level: `try`, `pr eval` and `compose` record it, and workers build with it. A coordinator's `main` is the one variant that is not registered by a command: `bin publish main` states its opt level along with its compiler, and it cannot change once something has been measured against it. A coordinator that does not record opt levels (`/api/health` without `|opt`) refuses a variant at any level but `speed`. `pass-audit` measures `speed` only.

#### `roc-bench try [REV] [--base main] [--wait] [--confidence 0.90] [--budget <cost>] [--only-local]`
Evaluates an **unmerged local commit** (default `HEAD`, or a local diff/patch against `--base`) before opening a GitHub PR:
- Packages the commit diff or prebuilt ReleaseFast compiler artifact (signed by the user's CLI key).
- **Routing / Trust:** Untrusted unmerged `try` commits run only on the **author's own workers** and **dedicated cloud sandbox pool**—never on other volunteers' bare machines.
- With `--wait` against a coordinator, asks for the verdict every `--poll-secs` (10) until there is one or `--wait-secs` (3600) have passed, printing a progress line whenever the run count or tentative verdict changes. The exit code is the verdict's. `try` measures nothing itself: workers do, and on one machine `round` is the command that does both.

Example output:
```text
$ roc-bench try --wait --confidence 0.90
try_id:       try-94a2f1 (base=main@df2ab89d, 4 files changed)
routing:      cloud-sandbox + local workers (unmerged draft)
progress:     38 paired runs across 3 archs, 19 repos (cost 14.2) -> confident

VERDICT:      EXPANSION (P=0.97)  +  CANARY ALERT
MILESTONE:    Beat Idiomatic C -> +4.8% preview (74.2% -> 79.0% if merged)
DELTA_HV:     +0.011
SIGNED_DIST:  -0.024 ± 0.005  (outside M̂_-)
WITNESS:      comp(3+5)

TYPICAL CHANGE PER METRIC (lower is better):
  frontend_ct   +0.2% ± 0.5%  (neutral)
  codegen_ct    -1.1% ± 0.6%
  arm64_rt      -6.8% ± 0.9%  <-- primary win
  x86_rt        -5.4% ± 0.8%  <-- primary win
  peak_rss      -3.9% ± 0.5%

VS IDIOMATIC C (projected release profile):
  arm64_rt      1.04x C -> 0.97x C  (BEATS C!)
  x86_rt        1.11x C -> 1.05x C
  peak_rss      1.08x C -> 1.04x C

CANARY ALERTS:
  ! repo=deep_nested_records  metric=runtime  +37.4% (z=46.2)  [4/4 runs]

SYNERGY HINT:
  additive with open PR #418 (fast_typecheck) -> est. combined dHV +0.029

next:
  roc-bench repro try-94a2f1 --repo deep_nested_records
  roc-bench compose try-94a2f1 pr-418
```
Exit code: `3` (canary alert).

`pr status` prints a `TYPICAL CHANGE PER METRIC` block: the engine's estimate, one row per factor, of what the candidate does to a benchmark that does not stand apart. It is a robust centre and not a geomean, so a few benchmarks with large changes do not move it; those are listed below it.

It also prints a `TARGETED WINS` block: every repo and metric the candidate improved beyond the typical change, with the same thresholds as a canary alert in the other direction. `CANARY ALERTS` lists every regression of that kind, not only the worst. Both show the cell's change against main. The verdict line gains `+ TARGETED WIN`; the class and the exit code are unchanged. A change aimed at one benchmark shows up here and not in the class.

#### `roc-bench pr eval <pr#> [--wait] [--confidence 0.90]`
Queues an open GitHub PR into the fleet (once approved by a maintainer label or allowlist, fans out across the full volunteer + cloud fleet).

#### `roc-bench pr status <id>`
Prints the latest geometric diff for a PR or `try` ID (same schema as `try` above, plus architecture coverage counts).

#### `roc-bench compose <idA> <idB> [idC...] [--wait]`
Builds and evaluates the composed patch stack (`idA + idB`), testing whether the interaction term $\delta_{AB}$ is synergistic, additive, redundant, or conflicting.

#### `roc-bench repro <id> --repo <repo_name> [--metric <k>]`
Checks out the pinned benchmark repo + compiler build locally and runs a reproducible paired comparison + profiling command so a developer or agent can debug a canary regression or bottleneck directly.

#### `roc-bench ask [--for <preset> | --repo <name> | --weights f0,f1,f2,f3,f4]`
Projects $\widehat{\mathcal{M}}$ onto a specific intent:
- Optimal operating point $x^* \in \widehat{\mathcal{M}}$
- Regret of current `main` (and current distance to Idiomatic C)
- Local tradeoff exchange rates along $\widehat{\mathcal{M}}$ (e.g., `d(rt)/d(ct)`)

#### `roc-bench profiles [--count 3]`
Runs the minimax/expected-regret profile cover solver over $\widehat{\mathcal{M}}$, showing the optimal $B$ compiler profiles/defaults and any high-regret pockets of submitted repos or architectures.

---

### 2.2 Benchmark Submission (`repo`)

#### `roc-bench repo init [--with-c-baseline]`
Scaffolds a `roc-bench.roc` manifest in the current repo (and optionally a stub C reference harness under `bench_c/` for the Beat Idiomatic C milestone).

#### `roc-bench repo verify [--pairs 5]`
Runs locally before submission:
- Verifies reproducible builds with `roc build --timings --opt=speed` and execution without network access.
- Measures empirical variance $\hat{\sigma}$ via A/A pairs and relative wall-clock cost.
- Rejects flaky or non-deterministic benchmarks with actionable diagnostics (e.g., *"output hash differed across runs"* or *"variance 14.2% — check disk I/O or wall-clock seed"*).

#### `roc-bench repo submit [--public <git-url> | --private-local]`
- **`--public <git-url>`:** Registers the pinned commit/manifest in the public corpus, dispatches $d + 2$ D-optimal cold-start probes, and reports the **Novelty Score** and (if a C baseline is present) initial Roc-vs-C ratio.
- **`--private-local`:** Registers the repo *only* on the user's local worker. The worker pulls signed approved PR binaries, benchmarks them against the proprietary codebase locally, and uploads only anonymized paired log-ratios. Zero source code ever leaves the user's machine.

---

### 2.3 Worker & Cloud Compute (`worker`)

#### `roc-bench worker init [--name <label>] [--cloud-tag <provider>]`
Detects CPU model, architecture, core count, RAM, and OS; runs a brief A/A stability check to assign a **Noise Grade** (`A`–`D`) and initial $\hat{\sigma}_{m,k}$; generates a worker keypair and registers with the coordinator.

#### `roc-bench worker start [--idle-only] [--on-ac] [--cores <N>] [--trust public-signed|self-only] [--private-repos]`
Starts the sandboxed worker loop:
- Polls coordinator for highest-VoI `(x, x_ref, p)` job for its architecture.
- Runs interleaved paired A/B benchmarks inside a networkless sandbox.
- Uploads paired log-ratios (`frontend_time`, `codegen_time`, `runtime`, `peak_rss`) + periodic A/A calibration checks.
- Cloud VMs run the exact same binary (`--trust all-cloud-sandbox` for unmerged `try` drafts).

#### `roc-bench worker status`
Shows runs completed, current calibrated noise $\hat{\sigma}_m$, total **Information Gain** delivered, and any regressions/canaries caught by this machine.

---

## 3. Benchmark Manifest Contract (`roc-bench.roc`)

Benchmarks are configured declaratively in Roc (no JSON):

```roc
BenchManifest : {
    name : Str,
    roc_entry : Str,
    run_args : List(Str),
    expected_stdout_blake3 : Str,
    warmup_runs : U64,
    c_baseline : [None, IdiomaticC({ build_cmd : List(Str), bin_path : Str, run_args : List(Str) })],
}
```

- **Deterministic verification:** Every benchmark execution hashes stdout (or a designated output digest) against `expected_stdout_blake3` so miscompilations are caught immediately and never recorded as "infinite speedups."
- **C baseline contract:** When `IdiomaticC(...)` is provided, the worker compiles the reference C implementation with a standardized toolchain (`clang -O3 -march=native` / documented flags) and pairs Roc builds directly against it on the same machine to anchor the **Beat Idiomatic C** milestone.
