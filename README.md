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

## Quick Start

### 1. Build & Run Full End-to-End Integration Suite
```sh
zig build test
./tests/e2e.sh
```

### 2. Start the Coordinator & Read-Only Website
```sh
./roc-bench coordinator start --port 8787
# Website:       http://127.0.0.1:8787/
# Live snapshot: http://127.0.0.1:8787/snapshot.txt
```

### 3. Register Workers & Benchmarks, Submit Local `try` Commits
```sh
# Register a volunteer node (Tier-2 signed PRs only) and a cloud sandbox node (Tier-1 try + Tier-2)
./roc-bench --url http://127.0.0.1:8787 worker init --name my-m5 --trust public-signed
./roc-bench --url http://127.0.0.1:8787 worker init --name cloud-x86 --trust all-cloud-sandbox

# Verify & submit real Roc + Idiomatic C benchmarks (or private-local proprietary repos)
./roc-bench repo verify --dir benchmarks/sieve_primes
./roc-bench --url http://127.0.0.1:8787 repo submit --dir benchmarks/sieve_primes --public
./roc-bench --url http://127.0.0.1:8787 repo submit --dir benchmarks/tree_alloc --private-local --worker cloud-x86

# Test an unmerged local compiler build (Tier-1 isolated from other volunteers)
./roc-bench --url http://127.0.0.1:8787 try my-opt-pass --compiler /path/to/releasefast/roc --wait

# Promote a vetted PR to Tier-2 (Ed25519 signed) for the volunteer fleet
./roc-bench --url http://127.0.0.1:8787 pr approve 1

# Query the estimated Pareto manifold
./roc-bench --url http://127.0.0.1:8787 gaps
./roc-bench --url http://127.0.0.1:8787 ask --for x86-server
./roc-bench --url http://127.0.0.1:8787 profiles --count 3
```

### 4. Repository Layout
- [engine.roc](engine.roc) & [sim/](sim/) — Pure-Roc mathematical core (Student-$t_4$ A/A EM, conic $W \ge 0$ IRLS, Empirical-Bayes canary residuals, Chebyshev Pareto manifold, 5D Halton QMC hypervolume, ROPE PR classifier, Sherman-Morrison in-flight active scheduler, Beat Idiomatic C milestone engine, and standalone 4-experiment validation suite [sim/main.roc](sim/main.roc)).
- [src/](src/) & [build.zig](build.zig) — Native Zig 0.17 runtime (`coordinator`, bespoke HTTP wire API, append-only log store, `roc-bench.roc` parser, sandboxed interleaved A/B runner with `roc build --timings` + `clang -O3` + BLAKE3 miscompile verification, Ed25519 signing, and full CLI).
- [benchmarks/](benchmarks/) — Real deterministic Roc + Idiomatic C (`clang -O3`) benchmark corpus (`sieve_primes`, `tree_alloc`, `nbody`, `hash_mix`) with pinned BLAKE3 stdout digests.
- [web/index.html](web/index.html) — Read-only "Fill Up the Bar" milestone showcase (auto-fetches live `/snapshot.txt` when served by the coordinator, or opens offline directly via `file://`).
- [tests/e2e.sh](tests/e2e.sh) — Full end-to-end integration test covering Debug-compiler guard, HTTP coordinator, website endpoints, Ed25519 workers, two-tier trust isolation, private-local repos, Tier-2 promotion, real Roc-vs-C and Roc-vs-Roc paired execution, and swappable milestones.
