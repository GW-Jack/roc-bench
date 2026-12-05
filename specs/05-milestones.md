# 05 — Swappable Milestones & "Beat Idiomatic C Across the Board"

## 1. Milestone Abstraction

Milestones give the entire community a concrete, shared progress bar without hardcoding one permanent goal into the architecture. Every milestone is a declarative policy evaluated continuously against the current estimated manifold $\widehat{\mathcal{M}}$ and the current shipped `main` compiler:

```text
Milestone:
  id:               beat-idiomatic-c
  title:            Beat Idiomatic C Across the Board
  target_axes:      arm64_rt, x86_rt, arm64_linux_rt, mem_arc
  guardrail_axes:   frontend_ct, codegen_ct
  reference:        idiomatic_c (clang -O3 per repo)
  confidence_gate:  P(beats_reference) >= 0.95
```

When a milestone reaches 100% certified completion, it is archived on the website's completed milestone strip and a new milestone becomes active (for example: *"Sub-100ms Incremental Dev Builds"*, *"Beat C by 15% on Allocation-Heavy Workloads"*, or *"Zero-Regret Default Profiles Across All Targets"*).

---

## 2. Launch Milestone: "Beat Idiomatic C Across the Board"

### 2.1 How Idiomatic C Enters the Manifold
Each benchmark repo $p$ in the corpus may include an **Idiomatic C baseline** (`c_baseline = IdiomaticC(...)` in `roc-bench.roc`) written cleanly in standard C (no hand-written assembly tricks, no benchmark-specific UB hacks; compiled with standardized `clang -O3 -march=native` flags).

- For every repo $p$ with a C baseline, the worker runs interleaved paired comparisons between **`main` (Roc `--opt=speed`)** and **`idiomatic-c`** on machine $m$, observing:
  $$y_{\text{roc\_vs\_c}, p, m, k} = \log\!\left(\frac{M_k(\text{Roc } x_0, p, m)}{M_k(\text{Idiomatic C}, p, m)}\right)$$
  (where $y < 0$ means Roc is **faster / uses less memory than Idiomatic C**!).
- In the latent model, this pins an exact **C Reference Anchor** $z_{\text{C}} \in \mathbb{R}^d$ (and per-repo C reference offsets $r_{\text{C}, p, k}$) directly inside the same coordinate system as $\widehat{\mathcal{M}}$!
- Therefore, for **any** compiler state $x$ on $\widehat{\mathcal{M}}$—even an unmerged `roc-bench try` commit that only ran 20 paired jobs against `main`—we immediately get a calibrated posterior prediction of **how $x$ performs relative to Idiomatic C across every repo and every architecture**:
  $$\hat{f}_{p, m, k}^{\text{vs C}}(x) = \hat{f}_{p, m, k}(x) + \hat{f}_{p, m, k}(\text{main vs C})$$

### 2.2 Computing the "Fill Up the Bar" Percentage (Mathematically Honest)
Let $t_0$ be the launch snapshot of `main` when the milestone starts, with initial worst-case / per-axis gap above Idiomatic C:
$$g_a^{(0)} = \max\!\big(0,\; \text{median\_log\_ratio}_a(\text{main}_{t_0} \text{ vs C})\big)$$
for each target axis $a \in \{\text{arm64\_mac\_rt}, \text{x86\_linux\_rt}, \text{arm64\_linux\_rt}, \text{mem\_arc}\}$.

At any later time $t$ (for shipped `main` = **solid bar**, or `main + open frontier PRs` = **ghost striped preview bar**):
1. **Per-Axis Sub-Bar Progress ($0\% \to 100\%$):**
   $$\text{Progress}_a(x) = \text{clamp}_{[0, 1]}\!\left(1 - \frac{\max(0,\; \hat{g}_a(x))}{g_a^{(0)}}\right)$$
   - `0%` = launch baseline (`main` at $t_0$).
   - `100%` = Roc matches or beats Idiomatic C on axis $a$ ($\hat{g}_a(x) \le 0$).
2. **Tail-Coverage Term (Ensuring "Across the Board", Not Just on Average):**
   To prevent beating C by 2× on 3 microbenchmarks while losing badly on real applications, track the **fraction of C-baselined repos where Roc beats C** (with posterior probability $\ge 0.90$):
   $$\text{Coverage}(x) = \frac{1}{|P_{\text{C}}|} \sum_{p \in P_{\text{C}}} \mathbb{P}\!\big(\hat{f}_{p,\text{rt}}^{\text{vs C}}(x) \le 0\big)$$
3. **Compile-Speed Guardrail:**
   If `frontend_ct` or `codegen_ct` regresses beyond the milestone guardrail (e.g., >+25% slower than $t_0$ without being isolated to an opt-in `--opt=speed` profile), the milestone bar displays a guardrail warning and blocks 100% certification.
4. **Headline Bar Fill:**
   $$\text{MilestoneFill}(x) = 0.60 \cdot \left(\frac{1}{|A|} \sum_{a \in A} \text{Progress}_a(x)\right) + 0.40 \cdot \text{Coverage}(x)$$
5. **Certification / Fleet Lock-In Bar:**
   Separately displays the fraction of target `(repo × arch)` cells whose posterior uncertainty around the `0.0` (C parity) line is resolved to $\ge 95\%$ confidence. When both `MilestoneFill(main) == 100%` and `Certification >= 95%`, the milestone is **conquered**!

### 2.3 Credit Attribution for the Scoreboard
When a PR lands on `main`, its exact milestone contribution is simply:
$$\Delta \text{Milestone}(\text{PR}) = \text{MilestoneFill}(\text{main}_{\text{after}}) - \text{MilestoneFill}(\text{main}_{\text{before}})$$
paired with its full-manifold hypervolume gain $\Delta\text{HV}(\text{PR})$. Every PR, benchmark repo, and volunteer machine has an honest, mathematically grounded attribution back to the bar.
