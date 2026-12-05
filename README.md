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

## Phase 1 & Phase 2 Prototypes

### Agent-First CLI (`./roc-bench`)
Backed directly by the pure-Roc Pareto manifold estimator ([cli.roc](cli.roc) + [sim/](sim/)):

```sh
./roc-bench gaps                                # active milestone ('Beat Idiomatic C') & highest-payoff gaps
./roc-bench pr list                             # open candidate PRs with geometric verdicts & canary alerts
./roc-bench try cand-1 --wait                   # evaluate an unmerged local commit (exit 0 = confident expansion)
./roc-bench try cand-5 --wait                   # commit with a single-repo canary regression (exit 3 = alert)
./roc-bench ask --for x86-server                # project M̂ onto x86-64 server workloads
./roc-bench profiles --count 3                  # synthesize minimum-regret default compiler profiles
./roc-bench repo submit --name app --private-local  # 7 D-optimal cold-start probes
./roc-bench worker status                       # fleet workers, noise grades & Information Gain
./roc-bench update-site                         # regenerate web/snapshot.txt from live Roc estimator
```

### Read-Only Milestone Website (`web/index.html`)
Open [web/index.html](web/index.html) directly in a browser (zero build step, zero server required, zero chores). Every bar, C-ratio, package bottleneck fingerprint ($\hat{W}_p$), novelty score, canary alert, and worker info-gain number is parsed directly from the bespoke plain-text snapshot [web/snapshot.txt](web/snapshot.txt) emitted by `./roc-bench update-site`.

### Phase 1 Validation Sandbox (`sim/`)
[sim/](sim/) also includes [sim/main.roc](sim/main.roc), which runs the 4 standalone mathematical validation experiments (Active vs. Uniform recovery at >95% sparsity, 6-archetype PR classification, cold-start onboarding, and profile synthesis). See [sim/README.md](sim/README.md) for details.
