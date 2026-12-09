# 01 — Mathematical & Optimization Specification

## 1. Objective

Maintain an online probabilistic estimate of the Roc compiler's achievable performance Pareto manifold $\widehat{\mathcal{M}}$ across heterogeneous programs, machines, and metrics—using sparse, noisy, decoupled measurements from volunteer and cloud machines—and use $\widehat{\mathcal{M}}$ to:

1. Geometrically classify performance PRs and local `try` commits (`EXPANSION`, `SLIDE`, `DOMINATED`, `NO-OP`) plus single-repo **canary regressions**.
2. Actively schedule the highest-value `(variant, repo)` benchmark run whenever any worker polls for work.
3. Quantify progress toward community milestones (currently: **Beat Idiomatic C Across the Board**).
4. Synthesize minimal-regret default compiler profiles and answer preference queries ("Ask the Manifold").

---

## 2. Spaces & Atomic Observations

### 2.1 Configuration Space (Phase 1)
Initial scope focuses on **discrete PRs and PR compositions**:
- $\mathcal{X} = \mathcal{V}$, containing:
  - $x_0 = \text{main}$ (reference anchor),
  - atomic PRs and unmerged local `try` commits,
  - explicit PR compositions $v_i \oplus v_j$ (and higher-order compositions) tested to discover additive stacks or conflicts,
  - reference external baselines (such as `idiomatic-c` per benchmark repo for milestone anchoring; see [05-milestones.md](05-milestones.md)).
- *Future extension:* Continuous/discrete compiler tuning parameters $\Theta$ extend $\mathcal{X} = \mathcal{V} \times \Theta$ without changing the ambient model or manifold geometry.

### 2.2 Ambient Evaluation Space ($\mathbb{R}^D$)
An ambient coordinate is a tuple $c = (p, m, k) \in \mathcal{C}$ of total dimension $D = P \cdot M \cdot K$:
- $p \in \{1, \dots, P\}$: benchmark repos (public and private-local).
- $m \in \{1, \dots, M\}$: machines, each mapped to a hardware/microarchitecture class $a(m) \in \mathcal{A}$ (e.g., `arm64-macos`, `x86_64-linux`, `arm64-linux`).
- $k \in \{1, \dots, K\}$: metrics collected together in every single benchmark run (all oriented **lower is better**):
  - `0`: `frontend_time` — parse + canonicalize + typecheck (via `roc build --timings`),
  - `1`: `codegen_time` — monomorphize + LIR + backend + link (via `roc build --timings`),
  - `2`: `runtime` — wall-clock execution time of the compiled ReleaseFast/speed binary,
  - `3`: `peak_rss` — peak resident memory footprint (plus optional low-noise covariates like `binary_size`, `instructions`, and `alloc_count`).

> **Why phase-split compile timings are mandatory:**
> A change to the compiler usually moves one of the two and not the other. Reported as one `total_compile_time`, a frontend win and a codegen loss of the same size would read as no change. `roc build --timings` already reports them apart.

### 2.3 Interleaved Paired Log-Ratio Observations
Workers never run `base` and `PR` in separate sequential blocks (which lets thermal throttling or background OS activity masquerade as real deltas). Every job runs $B$ interleaved pairs (`ref, x, x, ref, ...`) in one isolated session on machine $m$, producing paired log-ratios:

$$y_{x, x_{\text{ref}}, p, m, k}^{(b)} = \log\!\left(\frac{M_k^{(b)}(x, p, m)}{M_k^{(b)}(x_{\text{ref}}, p, m)}\right) = f_{p,m,k}(x) - f_{p,m,k}(x_{\text{ref}}) + \varepsilon_{p,m,k}^{(b)}$$

where $f(x) \in \mathbb{R}^D$ is true log-performance relative to `main` ($f(x_0) \equiv \mathbf{0}$).

- **Heavy-tailed noise model:**
  $$\varepsilon_{p,m,k}^{(b)} \sim \text{Student-}t_\nu\!\left(0, \sigma_{p,m,k}^2\right), \qquad \nu = 4$$
  Student-$t_4$ IRLS weights $\omega = (\nu + 1) / (\nu \sigma^2 + e^2)$ automatically down-weight thermal throttle spikes and OS interrupts without brittle heuristic outlier rejection.
- **Continuous A/A noise calibration:** Each machine runs periodic invisible A/A null pairs ($x = x_{\text{ref}}$). Machine noise scales $\hat{\sigma}_{m,k}^2$ are estimated via exact Student-$t_4$ EM updates on A/A runs.
- **Per-observation noise:** $\hat{\sigma}_{m,k}$ is one number for everything a machine runs, learned from a few A/A jobs, yet a 30 ms build and a 5 s build on one machine differ several-fold in relative noise. Each job therefore reports the standard error $s_k$ of its mean log-ratio over its own $B$ pairs, widened by the Student-$t$ quantile for $B-1$ degrees of freedom ($s_k = t_{0.975,\,B-1}\,\text{se}_k / 1.96$, a factor of 2.2 for three pairs), and an observation enters the fit with variance $\max(\hat{\sigma}_{m,k}^2,\, s_k^2)$. $\hat{\sigma}_{m,k}$ stays the floor: a job's pairs run back to back, so a disturbance that outlasts them moves its mean without widening its spread. A job that reports no $s_k$ (one pair, or an older worker) is weighted by $\hat{\sigma}_{m,k}$ alone.
- **Generalized pairing:** While `main` ($x_0$) anchors the graph, the scheduler may pair two nearby frontier variants $(x, x_{\text{ref}})$ directly to tighten local boundary differences.

---

## 3. Surrogate Model: One Factor per Metric + Sparse Canary Residuals

### 3.1 Avoiding High-Dimensional Pareto Collapse
In raw $\mathbb{R}^D$ ($D \approx 500\text{–}5000$), naive coordinatewise dominance collapses because almost every variant beats every other variant on at least one noisy `(repo, machine)` cell.

The model therefore describes a variant by a short vector $z(x) \in \mathbb{R}^d$, what it does to each metric across the corpus, and keeps what single repos do differently in an explicit **sparse residual channel**:

$$f_{p,m,k}(x) = z_{\varphi(a(m),\,k)}(x) + r_{x, p, k}$$

There are $d = 5$ factors: `frontend_ct`, `codegen_ct`, `arm64_rt`, `x86_rt` and `peak_rss`. $\varphi$ sends a metric to its factor. Frontend time, codegen time and peak RSS each have one. Runtime has one per instruction set, since a change can speed one up and slow the other down.

**Why a factor is one metric and not a blend.** An earlier design made every metric a non-negative blend of latent bottleneck factors, with loadings $W_{p,m,k}$ on the simplex learned per repo. The blends were assumed, not measured, and they misread any large change: a tenfold codegen speed-up with unchanged memory showed as a memory factor of +60%, because peak RSS was assumed to load on the codegen factor. They also contradicted a fact the system relies on, that identical code cannot change runtime or peak RSS whatever happens to compile time. With one factor per metric, a factor reads as the typical change in that metric and can be held against a measurement.

### 3.2 Structural Properties
1. **Pareto order on the factors is Pareto order on the metrics:** every axis means *"lower is better"*, and $z(x) \preceq z(x')$ says that $x$ is no worse than $x'$ on any metric for the typical repo.
2. **The instruction sets are tied only by a prior:** `arm64_rt` and `x86_rt` share a hierarchical prior (§9), so a measurement on one informs the other as far as the variant's regime allows, and no further.
3. **Composition prior on $z(x)$:**
   - Atomic PRs / `try` commits carry a weakly informative, heavy-tailed prior $z(x) \sim \text{Student-}t_4(\mathbf{0}, \tau_{\text{atom}}^2 I_d)$ on their free factors. Most changes move a factor by a few percent and a few (another opt level, another backend) by a multiple; a Gaussian of scale $\tau_{\text{atom}} = 0.2$ holds an effect of $e^{-2.5}$ back by an eighth even when every repo shows it. It is applied as a scale mixture: the Gaussian precision times $(\nu + d_{\text{free}}) / (\nu + \delta^2)$, with $\delta^2$ the variant's squared distance from main in prior units.
   - PR compositions $v_i \oplus v_j$ carry an additive-interaction prior:
     $$z(v_i \oplus v_j) \sim \mathcal{N}\!\big(z(v_i) + z(v_j),\; \tau_{\text{int}}^2 I_d\big)$$
     so compositions share statistical strength immediately while letting real data capture diminishing returns, synergies, or conflicts.
4. **Canary residuals $r_{x, p, k}$:**
   - Pooled across machines for each `(variant, repo, metric)` under Empirical-Bayes adaptive shrinkage (prior variance $\tau_r^2$ stays near zero unless evidence exceeds $\sim 3\sigma$, then opens smoothly).
   - What the corpus shares lives in $z(x)$; a repo that responds differently, whether a pathological edge case or a benchmark the change was aimed at, shows in $r_{x, p, k}$ without moving the factors or being averaged away.

### 3.3 Inference Procedure
Alternating Student-$t_4$ IRLS over $(Z, R)$, in an order that decides what is a factor and what is a residual:
- **$Z$ alone first, with $R = 0$.** One least-squares pass starts the factors from what the repos show on average; Student-$t_4$ weights measured from main would call a large effect an outlier in every repo and never let the factors reach it. Student-$t_4$ passes then pull the factors to the robust centre of the repos, until a pass moves no factor by more than $10^{-4}$.
- **Then $R$ opens**, and six alternating passes over $(Z, R)$ follow. A residual so holds what the corpus does not share. Opened earlier, it takes whatever the factors have not reached yet, the factors are then fitted to the remainder, and the split stays at its first guess.

The steps of a pass:
1. **Update $\hat{\sigma}_{m,k}$** via Student-$t_4$ EM on A/A null runs.
2. **Update $(Z, \Sigma_z)$:** Exact $d \times d$ SPD block Cholesky solve per variant $x$ yielding posterior mean $\hat{\mu}_z(x)$, posterior covariance $\widehat{\Sigma}_z(x) = \Lambda_x^{-1}$, and Cholesky factor $L_x$ for joint sampling. An observation bears on one factor, so the data add to the diagonal of $\Lambda_x$; the block solve is for the prior, which ties the two runtime factors.
3. **Update $(R, \text{Var}(R))$:** Student-$t_4$ weighted Empirical-Bayes shrinkage per `(x, p, k)`.

---

## 4. Pareto Manifold Representation & PR Classification

### 4.1 Posterior Manifold Draws & Augmented Chebyshev Parameterization
Draw $S$ posterior samples $z^{(s)}(x) = \hat{\mu}_z(x) + L_x \eta^{(s)}$ ($\eta^{(s)} \sim \mathcal{N}(0, I_d)$) across all active variants.

Across a well-spread preference simplex grid $\Lambda = \{\lambda_1, \dots, \lambda_L\} \subset \Delta^{d-1}$ (axis corners + pairwise edges + Halton-Dirichlet interior), evaluate the augmented Chebyshev scalarization:

$$s_\lambda(z) = \max_{j=1..d}\; \lambda_j \big(z_j - z_j^{\text{utopia}}\big) + \rho \sum_{j=1}^d \lambda_j \big(z_j - z_j^{\text{utopia}}\big), \qquad \rho = 0.05$$

Unlike linear weights, augmented Chebyshev recovers **both convex and non-convex** frontier geometry. Dominated hypervolume $\text{HV}(\mathcal{M}^{(s)})$ is integrated deterministically using a fixed $d$-dimensional Halton QMC point set in $[z^{\text{utopia}}, z^{\text{ref}}]^d$ (zero Monte Carlo jitter on $\Delta\text{HV}$).

### 4.2 ROPE-Aware Geometric PR Classification
Given a candidate PR or `try` commit $x_{\text{cand}}$ evaluated against base variants $\mathcal{B}$, for each posterior draw $s \in \{1, \dots, S\}$ compute:
- **Hypervolume gain:** $\Delta\text{HV}^{(s)} = \text{HV}(\mathcal{B} \cup \{x_{\text{cand}}\}) - \text{HV}(\mathcal{B})$.
- **Signed Chebyshev distance & witness:**
  $$\delta^{(s)} = \min_{\lambda \in \Lambda} \Big(s_\lambda\!\big(z^{(s)}(x_{\text{cand}})\big) - \min_{b \in \mathcal{B}} s_\lambda\!\big(z^{(s)}(b)\big)\Big)$$
  The minimizing direction $\lambda^*$ identifies *where* $x_{\text{cand}}$ performs best relative to $\widehat{\mathcal{M}}_{-}$; the minimizing base point $b^*$ is its concrete **witness** on the existing frontier.
- **ROPE norm relative to `main`:** $\|z^{(s)}(x_{\text{cand}})\|_\infty$.

Per-draw classification (mitigating the high-dimensional minimum winner's curse):
1. `NO-OP` if $\|z^{(s)}(x_{\text{cand}})\|_\infty < \epsilon_{\text{rope}}$ (default `0.025`, i.e., within ±2.5% of `main` on every factor).
2. `EXPANSION` if $\Delta\text{HV}^{(s)} > \epsilon_{\text{HV}}$ or $\delta^{(s)} < -\epsilon_{\text{exp}}$ (default `-0.012`).
3. `DOMINATED` if $\delta^{(s)} > +\epsilon_{\text{dom}}$ (default `+0.010`).
4. `SLIDE` otherwise (sits on the existing frontier, matched by witness $b^*$).

Independently, flag a **Canary Alert** whenever any `(p, k)` satisfies $\hat{r}_{x, p, k} > \tau_{\text{canary}}$ (default `+0.12`) with $z\text{-score} > 3.5$, and the cell's fitted change against main, $\hat{z}_{\varphi(a(m),k)}(x) + \hat{r}_{x,p,k}$ on the machines that measured it, also exceeds $\tau_{\text{canary}}$. The second condition keeps a repo that merely gained less than the rest of the corpus from being reported as a regression.

Symmetrically, list a **Targeted Win** for every `(p, k)` with $\hat{r}_{x, p, k} < -\tau_{\text{canary}}$, $z\text{-score} < -3.5$ and a fitted change against main below $-\tau_{\text{canary}}$. The class describes the corpus: the fit sets a repo that departs from the factors aside as a residual precisely so that it cannot move them, so a change aimed at one benchmark leaves $z(x)$, and with it the class, where it was. Without the list such a change reads as `NO-OP`. A targeted win changes neither the class nor the exit code.

A verdict becomes **confident** when the dominant class posterior probability crosses the requested threshold (default `0.90`) the candidate has a run on every repo in the corpus, and minimum architecture coverage is met; otherwise the PR remains `COLLECTING`. A repo the candidate never ran on could be the one it breaks.

**Coverage is judged against the instruction sets the store has workers for.** A store whose workers are all arm64 leaves `x86_rt` out of the fit, pinned at main, and its verdict says it is about arm64 only; the mirror holds for x86. A `BOUNDARY` variant, whose x86 effect cannot be inferred from arm64, would otherwise wait for a measurement that such a store can never supply. That is the common case for a developer's round on one machine, and it is where most backend work lands. Once the store has a worker of the other instruction set, the verdict waits for it as before.

Every class but `NO-OP` also requires that the candidate **differs from main**: $\hat{z}_x^\top \hat{\Sigma}_x^{-1} \hat{z}_x$ must exceed the 95% quantile of $\chi^2$ with as many degrees of freedom as $x$ has free factors (two under `COMPILE_ONLY`, otherwise $d$). The class probabilities cannot stand in for this test. A draw votes `EXPANSION` when the candidate is ahead in any one direction, and a wide posterior centred on main is ahead in some direction in nearly every draw, so a noisy A/A comparison votes `EXPANSION` with probability near one.

### 4.3 Profile Synthesis & Manifold Queries
- **Minimax/Expected-Regret Profile Cover:** Choose $B$ default compiler profiles $\{x_1, \dots, x_B\} \subset \widehat{\mathcal{M}}$ minimizing $\frac{1}{L} \sum_{\lambda \in \Lambda} \min_{b=1..B} (s_\lambda(z(x_b)) - s_\lambda^*)$ via greedy + 1-swap search.
- **"Ask the Manifold" Query:** Given any user/repo preference $\lambda \in \Delta^{d-1}$, return optimal $x^*(\lambda) \in \widehat{\mathcal{M}}$, `main` regret $s_\lambda(\mathbf{0}) - s_\lambda(z(x^*))$, and local finite-difference exchange rates across adjacent Pareto neighbors.

---

## 5. Decoupled Active Acquisition (Fleet Scheduler)

When an idle worker on machine $m$ polls for work, the coordinator selects the `(x, x_ref, p)` job that removes the most expected variance per unit repo cost $C_m(p)$:

$$\alpha_m(x, p) = \frac{q(x)}{C_m(p)} \left[ \sum_{k=0}^{K-1} \dfrac{\mathbf{w}_{p,m,k}^\top \widehat{\Sigma}_z(x)^2 \mathbf{w}_{p,m,k}}{\hat{\sigma}_{m,k}^2 + \mathbf{w}_{p,m,k}^\top \widehat{\Sigma}_z(x) \mathbf{w}_{p,m,k}} + \beta \sum_{k=0}^{K-1} \dfrac{b_{x,p,k}^2}{\hat{\sigma}_{m,k}^2 + b_{x,p,k}} \right]$$

where:
- The first sum is the exact Sherman-Morrison expected reduction in $\text{tr}(\widehat{\Sigma}_z(x))$ from running repo $p$ on machine $m$. $\mathbf{w}_{p,m,k}$ is the unit vector of the factor that metric $k$ is measured on by machine $m$. It is the same for every repo, so alone it would always pick the cheapest one.
- The second sum is the expected reduction in the variance $b_{x,p,k}$ of the residual $r_{x,p,k}$, what the variant does to this repo in particular. It is what distinguishes repos: one the variant has not run on, or whose residual is still uncertain, removes the most, so a candidate's runs spread over the corpus and return to a repo only while it remains uncertain. $\beta$ is 1 for candidates and 0 for variants already on the frontier.
- $q(x)$ is variant $x$'s **frontier relevance** across posterior draws (highest for uncertain boundary variants and pending PRs/tries; near zero for confidently dominated interior variants).

A worker is only offered variants whose compiler it can obtain (see `worker/README.md`).

### In-Flight Covariance Updates (Critical for Concurrent Workers)
Because the Gaussian covariance update $\Sigma_z(x) \leftarrow \Sigma_z(x) - \frac{(\Sigma_z \mathbf{w})(\Sigma_z \mathbf{w})^\top}{\sigma^2 + \mathbf{w}^\top \Sigma_z \mathbf{w}}$ **does not depend on the unseen measurement $y$**, the coordinator applies this rank-1 update, and the matching one to the residual variances $b_{x,p,k}$, immediately upon dispatching a job to a worker (reverting it only if the job times out). This prevents concurrent workers from redundantly piling onto the same `(variant, repo)` cell.

### Cold-Start Onboarding (`d + 2` D-Optimal Probes)
When a new repo $p_{\text{new}}$ is submitted, the coordinator selects $d + 2$ distinct frontier variants maximizing $\log\det(\lambda I + \sum z_x z_x^\top)$ (greedy D-optimal design without replacement), so that its first runs cover variants that differ from one another.

Its **Novelty Score** rises when the repo catches a canary, is private, or carries a C baseline. A term for how differently the repo responds from the rest of the corpus went with the loadings it was computed from; the residuals $r_{x,p,k}$ now hold that information and could supply it.

Repos with high novelty automatically earn higher scheduling weight and prominence on the informative-benchmarks leaderboard.

---

## 9. Hardware-Invariant Dominance, Deterministic Telemetry & Hierarchical Runtime Prior

Unlike black-box optimization domains, compiler engineering sits **above** the OS/hardware abstraction boundary:
- **Monotone work-elimination passes** (eliminating heap allocations, redundant `incref`/`decref` pairs, dead code, bounds checks, or extra scalar copies) strictly reduce abstract-machine work and win on every CPU/OS. Conversely, strict pessimizations are bad everywhere.
- **Opaque-boundary changes** (growing `.text` code size via inlining/unrolling/specialization, trading higher RSS or allocator behavior for speed, trading compile time for runtime, or changing backend instruction selection/register pressure) interact with opaque CPU microarchitectures (register counts, icache/uop-cache, branch predictors) and OS allocators (`NanoZone` vs. `glibc ptmalloc` vs. `musl`), where true multi-objective tradeoffs live.

Rather than treating `arm64_rt` and `x86_rt` as independent priors—which would force every obvious monotone win to block on x86-64 hardware—`roc-bench` exploits this structure via three exact, non-heuristic mechanisms:

### 9.1 Exact Deterministic Telemetry (Zero Noise)
Every compiled binary is inspected directly (Mach-O `__TEXT,__text` or ELF `.text`) with zero runtime overhead:
- **`code_blake3` (`same_code`):** Exact BLAKE3 digest of the emitted `.text` machine code section (ignoring linker UUIDs and timestamps). If `cand_code_blake3 == ref_code_blake3`, runtime and memory deltas are **provably zero**—runtime execution is skipped completely and the PR is evaluated purely on `(frontend_ct, codegen_ct)`.
- **`text_bytes` (`y_text = log(cand_text / ref_text)`):** Exact byte delta of emitted machine code.
- Together with `y_fe`, `y_cg`, `y_rss`, and per-repo runtime sign concordance, these observables deterministically classify whether a PR stayed above or crossed into the opaque hardware/OS boundary.

### 9.2 Hierarchical Cross-Arch Runtime Prior
Decompose runtime factors into a shared hardware-invariant component plus a hardware/OS interaction residual:
$$z_{\text{arch\_rt}}(x) = z_{\text{univ}}(x) + \delta_{\text{arch}}(x), \qquad z_{\text{univ}} \sim \mathcal{N}(0, \sigma_u^2), \quad \delta_{\text{arch}} \sim \mathcal{N}(0, \sigma_a(x)^2)$$

This replaces the diagonal prior on indices `(arm64_rt, x86_rt)` with the exact $2\times 2$ correlated covariance and closed-form precision block:
$$\Sigma_{\text{rt}}(x) = \begin{pmatrix} \sigma_u^2 + \sigma_a^2 & \sigma_u^2 \\ \sigma_u^2 & \sigma_u^2 + \sigma_a^2 \end{pmatrix}, \qquad \Lambda_{\text{rt}}(x) = \frac{1}{\sigma_a^2 (2\sigma_u^2 + \sigma_a^2)} \begin{pmatrix} \sigma_u^2 + \sigma_a^2 & -\sigma_u^2 \\ -\sigma_u^2 & \sigma_u^2 + \sigma_a^2 \end{pmatrix}$$

### 9.3 Bounded Preference Cones (Replacing Hardcoded Compile-Time Cutoffs)
Rather than applying an arbitrary hardcoded compile-time guardrail (which permits death-by-a-thousand-cuts on small slowdowns and falsely blocks huge wins) or evaluating over the entire unconstrained simplex $\Delta^4$ (which includes absurd corners like 96% compile-time weight for `--opt=speed`), PR classification uses **exact cone dominance** over build-profile preference cones:
- **`--opt=speed` cone $\Lambda_{\text{speed}}$:** Total compile-time weight $\lambda_{\text{fe}} + \lambda_{\text{cg}} \in [0.04, 0.20]$ (at least a **4:1** runtime/memory-to-compile-time marginal exchange rate), while `(arm64_rt, x86_rt, mem_arc)` span `[0.80, 0.96]`.
  - A new IR pass paying `+2%` compile time for `-15%` runtime (7.5:1 payoff) strictly improves every preference in $\Lambda_{\text{speed}}$ → `EXPANSION`.
  - A death-by-a-thousand-cuts PR paying `+3%` compile time for `-0.4%` runtime fails $\Lambda_{\text{speed}}$ → blocked automatically.
  - A strict runtime pessimization is cone-dominated across every $\lambda \in \Lambda_{\text{speed}}$ → `DOMINATED` (even with minor compile-time noise).
- **`COMPILE_ONLY` cone $\Lambda_{\text{compile}}$:** 96% weight on `(frontend_ct, codegen_ct)` when emitted `.text` BLAKE3 is bit-identical.

### 9.4 Three-Stage Escalation Funnel (Explicit Scope + Boundary Observables)
Each candidate variant records its explicit compiler-layer `scope` (`monotone` | `boundary` | `auto` — auto-detected from `git diff` at `roc-bench try` / `pr eval` time, or set explicitly via `--scope` / `--cross-arch`), combined with exact deterministic observables:

| Stage / Regime | Exact Condition | Cross-Arch Residual $\sigma_a(x)$ | Cone & Behavior |
| :--- | :--- | :---: | :--- |
| **Stage 0: `COMPILE_ONLY`** | All runs have `same_code = 1` (identical `.text` BLAKE3) | exact $0$ (pinned) | $\Lambda_{\text{compile}}$: runtime/RSS locked to `0.0% ± 0.0%`; pure compile-time evaluation |
| **Stage 1: `MONOTONE`** | `scope != boundary`, $\ge 2$ runs, `max(y_text) <= +0.5%`, `mean(y_rss) <= +1%`, concordant per-repo runtime signs | `0.03` ($\pm 3\%$) | $\Lambda_{\text{speed}}$: clear cone wins and pessimizations resolve on 1 machine; compile-time cost is priced continuously by the cone (never triggers hardware boundary) |
| **Stage 2: `BOUNDARY`** | `scope == boundary` (`src/backend/`, inliner, `spec_constr`, allocator, linker — catches regalloc/isel/`cmov` changes even when `.text` bytes are unchanged), OR `.text` grew (`> +0.5%`), OR RSS grew (`> +1%`), OR mixed repo signs, OR $< 2$ runs | `0.16` ($\pm 16\%$) | $\Lambda_{\text{speed}}$ + full cross-arch Pareto manifold (`COLLECTING`, exit `2` until x86-64/Linux observed) + Sherman-Morrison active scheduling |

Post-merge, low-priority background cross-arch spot checks audit merged `MONOTONE` commits on `main` to catch rare OS/CPU surprises and empirically recalibrate $\sigma_a$.
