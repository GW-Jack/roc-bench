# roc-bench

**Distributed multidimensional Pareto manifold benchmarking for the Roc compiler.**

Compiler optimization is straightforward until tradeoffs appear—compile speed vs. runtime speed, Apple Silicon vs. x86-64 vs. ARM64 servers, memory/ARC footprint vs. throughput, microbenchmarks vs. large real-world apps. Optimizing on one developer machine quickly hits a ceiling.

`roc-bench` turns compiler performance engineering into a closed-loop, community-powered process built around a single core mathematical object: **a continuously updated probabilistic estimate of Roc's full multidimensional Pareto manifold $\widehat{\mathcal{M}}$** across `(programs × hardware × metrics)`.

## Core Principles

1. **Estimate the full manifold, not ad-hoc 2D tradeoffs.** Every PR is classified geometrically against $\widehat{\mathcal{M}}$: does it *expand* the achievable frontier, *slide along* the existing frontier (a tradeoff/profile shift), fall *inside* (dominated), or trigger an isolated *canary regression* on a specific repo?
2. **CLI-first for humans and coding agents.** All real work—running unmerged local `try` commits, querying optimization gaps, submitting benchmarks, volunteering compute, and reproducing regressions—happens through `roc-bench` on the command line.
3. **No chores on the website.** The webpage is strictly read-only: a visual, milestone-driven **"Fill Up the Bar"** progress showcase, a package/repo explorer, and contributor highlights across PR breakthroughs, informative benchmarks, and compute.
4. **Swappable community milestones.** Today's flagship milestone is **Beat Idiomatic C Across the Board**.

## Specification Index

| Document | Scope |
| :--- | :--- |
| [specs/01-math-manifold.md](specs/01-math-manifold.md) | Statistical & geometric core: paired log-ratios, Student-$t_4$ noise calibration, conic ($W \ge 0$) low-rank + sparse canary residual model, Chebyshev manifold estimation, PR classification, profile synthesis, and decoupled active acquisition. |
| [specs/02-cli-and-agents.md](specs/02-cli-and-agents.md) | Complete `roc-bench` CLI design for coding agents and humans (`gaps`, `try`, `pr`, `compose`, `repro`, `ask`, `profiles`, `repo`, `worker`), exit codes, output formats, and `roc-bench.roc` benchmark manifest. |
| [specs/03-website.md](specs/03-website.md) | Read-only community showcase: "Fill Up the Bar" milestone hero, package explorer, three-pillar contributor highlights, and live breakthrough/canary ticker. |
| [specs/04-architecture.md](specs/04-architecture.md) | Distributed system design: coordinator, sandboxed worker daemon, two-tier security/trust model (`try` drafts vs. vetted PRs), private-local repo mode, cloud bursts, wire formats, and build roadmap. |
| [specs/05-milestones.md](specs/05-milestones.md) | Swappable milestone framework and the mathematical definition of Milestone 1: **Beat Idiomatic C Across the Board**. |

## Phase 1 Validation Sandbox (`sim/`)

[sim/](sim/) contains a runnable pure-Roc simulation validating the mathematical core on a 960-coordinate synthetic compiler world ($P = 30$ repos, $M = 8$ heterogeneous volunteer/cloud machines, $K = 4$ metrics, intrinsic bottleneck dimension $d = 5$, 34 base PRs/compositions + 6 candidate PR archetypes) at >95% tensor sparsity. See [sim/README.md](sim/README.md) for instructions and empirical results.
