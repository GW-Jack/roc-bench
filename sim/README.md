# Phase 1 Validation Sandbox (`sim/`)

A self-contained pure-Roc simulation validating the core mathematical design in [../specs/01-math-manifold.md](../specs/01-math-manifold.md) before building distributed worker infrastructure.

## Modules

- `Math.roc` — IEEE-754 `ln`/`exp`, $d \times d$ SPD Cholesky solve & inversion, exact Euclidean probability simplex projection (Duchi et al.), in-place unique-list updates.
- `Rng.roc` — Deterministic SplitMix64 PRNG, Box-Muller Normal, and exact Student-$t_4$ sampler.
- `World.roc` — Synthetic 960-coordinate compiler world ($P = 30$ repos, $M = 8$ heterogeneous volunteer/cloud machines across 3 architectures, $K = 4$ metrics: `frontend_time`, `codegen_time`, `runtime`, `peak_rss`, intrinsic dimension $d = 5$), 34 base PRs & compositions (24 Pareto-optimal, 10 dominated interior) + 6 candidate PR archetypes + heavy-tailed Student-$t_4$ noise with thermal bursts.
- `Estimator.roc` — Student-$t_4$ A/A EM machine noise calibration, alternating robust IRLS for conic loadings $W \ge 0$, composition-aware Gaussian posteriors $(Z, \Sigma_z)$, Empirical-Bayes sparse canary residuals, and cold-start simplex ridge regression.
- `Manifold.roc` — Posterior manifold draws, 5D Halton QMC hypervolume, augmented Chebyshev scalarization, ROPE-aware PR geometric classifier, minimax-regret profile synthesis, and "Ask the Manifold" preference queries.
- `Scheduler.roc` — Decoupled Sherman-Morrison active acquisition with in-flight covariance updates for concurrent workers, plus greedy D-optimal cold-start probe selection.
- `main.roc` — Runs all four validation experiments and prints the summary report.

## Running

Assuming a sibling `roc` compiler checkout at `../roc` (built with `zig build roc`):

```sh
../roc/zig-out/bin/roc build --no-cache --opt=speed --output=/tmp/manifold_sim sim/main.roc
/tmp/manifold_sim
```

If your `roc` checkout lives elsewhere, override the test platform path with `--replace-dep`:

```sh
/path/to/roc build --no-cache --opt=speed \
  --replace-dep ../../roc/test/fx/platform/main.roc /path/to/roc/test/fx/platform/main.roc \
  --output=/tmp/manifold_sim sim/main.roc
/tmp/manifold_sim
```

## Summary of Validated Findings

1. **Manifold recovery at >95% sparsity (Experiment 1):** Decoupled active acquisition with in-flight covariance updates achieved `Front RMSE = 0.023`, `HV Error = 0.000`, `IGD = 0.006` at **2.3× lower compute cost** than uniform sampling (`240.8` vs. `559.4`), and beat Uniform's 360-run accuracy in 240 runs (**3.5× less compute**).
2. **PR geometric classification (Experiment 2):** Cleanly classified all 6 candidate PR archetypes (`GlobalBreakthrough`, `NicheArmMemBreakthrough`, `ManifoldSlide`, `DominatedInterior`, `CanaryRegression`, `NoOp`), recovering exact frontier witnesses (`comp(1+5)`) and localizing the `+38%` single-repo canary (`+39.9%`, `z = 46.25`) with zero false alerts.
3. **Cold-start repo onboarding (Experiment 3):** 7 D-optimal frontier probes reduced unseen-variant prediction RMSE from `0.025 → 0.009` (`frontend_ct`) and `0.041 → 0.012` (`runtime`).
4. **Profile synthesis & manifold queries (Experiment 4):** Synthesizing $B = 3$ default profiles from $\widehat{\mathcal{M}}$ achieved expected regret `0.016` (vs. `0.015` ground-truth oracle and `0.066` for `main` alone).
