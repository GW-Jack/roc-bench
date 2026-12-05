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
> Validated empirically in `sim/`: reporting only undifferentiated `total_compile_time` makes `frontend` and `codegen` latent factors collinear and ill-conditioned under sparse sampling. Splitting compile time into `frontend_time` and `codegen_time` (already supported by `roc build --timings`) makes all bottleneck axes cleanly identifiable.

### 2.3 Interleaved Paired Log-Ratio Observations
Workers never run `base` and `PR` in separate sequential blocks (which lets thermal throttling or background OS activity masquerade as real deltas). Every job runs $B$ interleaved pairs (`ref, x, x, ref, ...`) in one isolated session on machine $m$, producing paired log-ratios:

$$y_{x, x_{\text{ref}}, p, m, k}^{(b)} = \log\!\left(\frac{M_k^{(b)}(x, p, m)}{M_k^{(b)}(x_{\text{ref}}, p, m)}\right) = f_{p,m,k}(x) - f_{p,m,k}(x_{\text{ref}}) + \varepsilon_{p,m,k}^{(b)}$$

where $f(x) \in \mathbb{R}^D$ is true log-performance relative to `main` ($f(x_0) \equiv \mathbf{0}$).

- **Heavy-tailed noise model:**
  $$\varepsilon_{p,m,k}^{(b)} \sim \text{Student-}t_\nu\!\left(0, \sigma_{p,m,k}^2\right), \qquad \nu = 4$$
  Student-$t_4$ IRLS weights $\omega = (\nu + 1) / (\nu \sigma^2 + e^2)$ automatically down-weight thermal throttle spikes and OS interrupts without brittle heuristic outlier rejection.
- **Continuous A/A noise calibration:** Each machine runs periodic invisible A/A null pairs ($x = x_{\text{ref}}$). Machine noise scales $\hat{\sigma}_{m,k}^2$ are estimated via exact Student-$t_4$ EM updates on A/A runs.
- **Generalized pairing:** While `main` ($x_0$) anchors the graph, the scheduler may pair two nearby frontier variants $(x, x_{\text{ref}})$ directly to tighten local boundary differences.

---

## 3. Surrogate Model: Conic Low-Rank + Sparse Canary Residuals

### 3.1 Avoiding High-Dimensional Pareto Collapse
In raw $\mathbb{R}^D$ ($D \approx 500\text{–}5000$), naive coordinatewise dominance collapses because almost every variant beats every other variant on at least one noisy `(repo, machine)` cell. Yet programs and CPUs share a small number $d \ll D$ of physical bottleneck archetypes (e.g., `frontend_ct`, `codegen_ct`, `arm64_rt`, `x86_rt`, `mem_arc`).

Unconstrained factorizations ($W z(x)$ / PCA) are only identifiable up to arbitrary invertible rotations $R$, and Pareto dominance is **not rotation-invariant**.

We therefore enforce **non-negative (conic) loadings on the probability simplex** plus an explicit **sparse residual channel**:

$$f_{p,m,k}(x) = \sum_{j=1}^{d} W_{p,m,k,j}\, z_j(x) + r_{x, p, k}, \qquad W_{p,m,k,j} \ge 0,\quad \sum_{j=1}^{d} W_{p,m,k,j} = 1$$

### 3.2 Structural Properties
1. **Exact monotonic Pareto preservation:** Because $W \ge 0$, every latent axis $z_j$ has unambiguous *"lower is better"* meaning, and $z(x) \preceq z(x')$ in $\mathbb{R}^d$ guarantees systemic dominance $W z(x) \preceq W z(x')$ across all $D$ ambient coordinates.
2. **Tradeoffs require no negative loadings:** Anti-correlated objectives (e.g., slower codegen for faster runtime) live in the distribution of $z(x)$ across variants—not in negative entries of $W$.
3. **Hierarchical loading regularization:** Loadings $W_{p, m, k}$ pool/shrink toward architecture-level repo loadings $W_{p, a(m), k}$ and metric-architecture structural priors, enabling immediate generalization across machines of the same architecture.
4. **Composition prior on $z(x)$:**
   - Atomic PRs / `try` commits carry a weakly informative prior $z(x) \sim \mathcal{N}(\mathbf{0}, \tau_{\text{atom}}^2 I_d)$.
   - PR compositions $v_i \oplus v_j$ carry an additive-interaction prior:
     $$z(v_i \oplus v_j) \sim \mathcal{N}\!\big(z(v_i) + z(v_j),\; \tau_{\text{int}}^2 I_d\big)$$
     so compositions share statistical strength immediately while letting real data capture diminishing returns, synergies, or conflicts.
5. **Canary residuals $r_{x, p, k}$:**
   - Pooled across machines for each `(variant, repo, metric)` under Empirical-Bayes adaptive shrinkage (prior variance $\tau_r^2$ stays near zero unless evidence exceeds $\sim 3\sigma$, then opens smoothly).
   - Systemic behavior lives in $W z(x)$; if a PR introduces a pathological edge case in one specific user repo, $r_{x, p, k}$ spikes cleanly without corrupting global factors or being averaged away.
6. **Dynamic intrinsic dimension $d$:** Monitor cross-repo/cross-machine residual correlation; if unexplained residuals organize along a coherent new axis, increment $d \leftarrow d + 1$.

### 3.3 Inference Procedure
Alternating Student-$t_4$ IRLS over $(Z, R, W)$:
1. **Update $\hat{\sigma}_{m,k}$** via Student-$t_4$ EM on A/A null runs.
2. **Update $(Z, \Sigma_z)$:** Exact $d \times d$ SPD block Cholesky solve per variant $x$ yielding posterior mean $\hat{\mu}_z(x)$, posterior covariance $\widehat{\Sigma}_z(x) = \Lambda_x^{-1}$, and Cholesky factor $L_x$ for joint sampling.
3. **Update $(R, \text{Var}(R))$:** Student-$t_4$ weighted Empirical-Bayes shrinkage per `(x, p, k)`.
4. **Update $W$:** Projected gradient updates per `(p, arch, k)` projected onto $\Delta^{d-1}$ via exact Euclidean simplex projection (Duchi et al.).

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
1. `NO-OP` if $\|z^{(s)}(x_{\text{cand}})\|_\infty < \epsilon_{\text{rope}}$ (default `0.025`, i.e., within ±2.5% of `main` on every bottleneck axis).
2. `EXPANSION` if $\Delta\text{HV}^{(s)} > \epsilon_{\text{HV}}$ or $\delta^{(s)} < -\epsilon_{\text{exp}}$ (default `-0.012`).
3. `DOMINATED` if $\delta^{(s)} > +\epsilon_{\text{dom}}$ (default `+0.010`).
4. `SLIDE` otherwise (sits on the existing frontier, matched by witness $b^*$).

Independently, flag a **Canary Alert** whenever any `(p, k)` satisfies $\hat{r}_{x, p, k} > \tau_{\text{canary}}$ (default `+0.12`) with $z\text{-score} > 3.5$.

A verdict becomes **confident** when the dominant class posterior probability crosses the requested threshold (default `0.90`) and minimum architecture coverage is met; otherwise the PR remains `COLLECTING`.

### 4.3 Profile Synthesis & Manifold Queries
- **Minimax/Expected-Regret Profile Cover:** Choose $B$ default compiler profiles $\{x_1, \dots, x_B\} \subset \widehat{\mathcal{M}}$ minimizing $\frac{1}{L} \sum_{\lambda \in \Lambda} \min_{b=1..B} (s_\lambda(z(x_b)) - s_\lambda^*)$ via greedy + 1-swap search.
- **"Ask the Manifold" Query:** Given any user/repo preference $\lambda \in \Delta^{d-1}$, return optimal $x^*(\lambda) \in \widehat{\mathcal{M}}$, `main` regret $s_\lambda(\mathbf{0}) - s_\lambda(z(x^*))$, and local finite-difference exchange rates across adjacent Pareto neighbors.

---

## 5. Decoupled Active Acquisition (Fleet Scheduler)

When an idle worker on machine $m$ polls for work, the coordinator selects the `(x, x_ref, p)` job maximizing expected manifold uncertainty reduction plus canary confirmation value per unit repo cost $C_m(p)$:

$$\alpha_m(x, p) = \frac{q(x) \cdot \sum_{k=0}^{K-1} \dfrac{\mathbf{w}_{p,m,k}^\top \widehat{\Sigma}_z(x)^2 \mathbf{w}_{p,m,k}}{\hat{\sigma}_{m,k}^2 + \mathbf{w}_{p,m,k}^\top \widehat{\Sigma}_z(x) \mathbf{w}_{p,m,k}} + \beta \cdot \text{CanaryBonus}(x, p)}{C_m(p)}$$

where:
- The first term is the exact Sherman-Morrison expected reduction in $\text{tr}(\widehat{\Sigma}_z(x))$ from running repo $p$ on machine $m$.
- $q(x)$ is variant $x$'s **frontier relevance** across posterior draws (highest for uncertain boundary variants and pending PRs/tries; near zero for confidently dominated interior variants).
- $\text{CanaryBonus}(x, p)$ ensures pending PRs sweep across unprobed repos and immediately confirm suspicious residuals.

### In-Flight Covariance Updates (Critical for Concurrent Workers)
Because the Gaussian covariance update $\Sigma_z(x) \leftarrow \Sigma_z(x) - \frac{(\Sigma_z \mathbf{w})(\Sigma_z \mathbf{w})^\top}{\sigma^2 + \mathbf{w}^\top \Sigma_z \mathbf{w}}$ **does not depend on the unseen measurement $y$**, the coordinator applies this rank-1 update immediately upon dispatching a job to a worker (reverting it only if the job times out). This prevents concurrent workers from redundantly piling onto the same `(variant, repo)` cell.

### Cold-Start Onboarding (`d + 2` D-Optimal Probes)
When a new repo $p_{\text{new}}$ is submitted, the coordinator selects $d + 2$ distinct frontier variants maximizing $\log\det(\lambda I + \sum z_x z_x^\top)$ (greedy D-optimal design without replacement), infers $\hat{W}_{p_{\text{new}}, \cdot}$ via simplex-projected ridge regression, and computes its **Novelty Score**:

$$\text{Novelty}(p_{\text{new}}) = \text{distance of } \hat{W}_{p_{\text{new}}} \text{ to existing corpus convex hull} + \text{unexplained residual energy}$$

Repos with high novelty automatically earn higher scheduling weight and prominence on the informative-benchmarks leaderboard.
