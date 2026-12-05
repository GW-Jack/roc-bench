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

# Verify & submit real benchmark suites (Beat-C, 17-app, Game Boy emulators, Exercism, Concave, compile-time)
./roc-bench suite list
./roc-bench suite verify --suite beat-c
./roc-bench suite verify --suite gameboy
./roc-bench --url http://127.0.0.1:8787 suite submit --suite beat-c
./roc-bench --url http://127.0.0.1:8787 repo submit --dir benchmarks/beat_c/binary_trees --private-local --worker cloud-x86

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
- [benchmarks/](benchmarks/) — Real deterministic Roc benchmark suites (153 total manifests across 7 suites):
  - `beat-c` (16 apps): Full Beat-C Campaign scaled workloads (`collatz_400k`, `list_sum_200m`, `aoc_parse_960k`, `dict_800k`, `json_to_str_2m`, `sort_2m`, `nbody_f64`, `matmul_f64`, `dec_finance`, `binary_trees`, `bytecode_vm`, `sha256_4mb`, `json_parse_100k`, `closure_pipe`, `sieve_2m`, `dijkstra_512`) paired with both `IdiomaticC` (`clang -O3`) and `TunedC` (`clang -O3 -march=native -flto`) baselines, perturbed-input anti-CTFE checks, and clean libc host (`benchmarks/platform/`).
  - `suite-17` (1 + 16 apps): `sort_property` (with `benchmarks/platform_alloc/` in-place allocation verification) completing the 17-app native suite alongside the 16 Beat-C workloads.
  - `gameboy` (2 emulators): Headless, zero-SDL, deterministic DMG benchmarks for both [RocBoy](https://github.com/D35P4C1T0/rocboy) (MIT) and [roc-ngb-emu](https://github.com/ricardo-valero/roc-ngb-emu) (fetched on demand at pinned commit + minimal Roc 0.1.0 patch), both running the open-source 32 KiB `BenchRom.roc` exercising SM83 CPU, CB opcodes, WRAM, VRAM tiles/map, 16 animated OAM sprites, PPU scanlines, Timer, and APU.
  - `exercism` (15 flagship) + `exercism-full` (114 additional = 129 total): MIT-licensed self-contained [exercism/roc](https://github.com/exercism/roc) exercises verified via `roc test --no-cache --opt=speed`.
  - `compile-time` (2 suites): `all_syntax_modules` (12-module frontend dependency graph) and `all_syntax_single` (single-file syntax/type-checker stress) via `roc check --no-cache`.
  - `concave` (3 real-world packages): [GW-Jack/concave](https://github.com/GW-Jack/concave) multi-module pure-Roc packages (`analytics`, `monitor`, `auth`) fetched at pinned commit.
- [web/index.html](web/index.html) — Read-only "Fill Up the Bar" milestone showcase (auto-fetches live `/snapshot.txt` when served by the coordinator, or opens offline directly via `file://`).
- [tests/e2e.sh](tests/e2e.sh) — Full end-to-end integration test covering Debug-compiler guard, HTTP coordinator, website endpoints, Ed25519 workers, two-tier trust isolation, private-local repos, Tier-2 promotion, real Roc-vs-C and Roc-vs-Roc paired execution, and swappable milestones.
