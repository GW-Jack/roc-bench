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
| [specs/01-math-manifold.md](specs/01-math-manifold.md) | Statistical & geometric core: paired log-ratios, Student-$t_4$ noise calibration, one-factor-per-metric + sparse canary residual model, Chebyshev manifold estimation, PR classification, profile synthesis, and decoupled active acquisition. |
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

### 3. Evaluate a Compiler You Built, in One Command
```sh
# Candidate against base on this machine: no coordinator, no worker. Every benchmark is measured once.
./roc-bench round my-change --compiler /path/to/cand/roc --base /path/to/base/roc

# The same at another opt level, on other suites
./roc-bench --opt native round my-change --compiler /path/to/cand/roc --base /path/to/base/roc --suite beat-c,backend-ct

# Two opt levels of one compiler against each other
./roc-bench --opt native round native-vs-speed --compiler /path/to/roc --base-opt speed
```
A round prints, per benchmark, compile time and (where the generated code differs) run time, each with its
95% interval over the pairs, then the engine's verdict. The verdict is `COLLECTING` until 90% of the posterior
agrees on one class and, for any class but `NO-OP`, the candidate differs from the base beyond its 95% region.
A few noisy benchmarks do not get there; more pairs (`--pairs`) or more benchmarks do. The class speaks for
the benchmarks as a whole, so a win on one of them appears under `TARGETED WINS` and not in the class.
`TYPICAL CHANGE PER METRIC` is the engine's estimate of that whole: what the change does to a benchmark that
does not stand apart. The round's own geomeans count every benchmark, and its `APART` line names the ones
that make the difference. The verdict covers this machine's instruction set only, as its `SCOPE` line says. Its measurements go into a store kept per base
compiler (`data/rounds/<base hash>-<opt>`), which the other commands read with `--data-dir`.

### 4. Register Workers & Benchmarks, Submit Local `try` Commits
```sh
# Register a volunteer node (Tier-2 signed PRs only) and a cloud sandbox node (Tier-1 try + Tier-2)
./roc-bench --url http://127.0.0.1:8787 worker init --name my-m5 --trust public-signed
./roc-bench --url http://127.0.0.1:8787 worker init --name cloud-x86 --trust all-cloud-sandbox

# Verify & submit real benchmark suites (beat-c, apps, kernels, roc-core, compile-time, exercism)
./roc-bench suite summary
./roc-bench suite list --suite apps
./roc-bench suite verify --suite beat-c
./roc-bench suite verify --suite gameboy
./roc-bench --url http://127.0.0.1:8787 suite submit --suite core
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

### 5. Repository Layout
- [engine.roc](engine.roc) & [sim/](sim/) — Pure-Roc mathematical core (Student-$t_4$ A/A EM, robust factor IRLS, Empirical-Bayes canary residuals, Chebyshev Pareto manifold, 5D Halton QMC hypervolume, ROPE PR classifier, Sherman-Morrison in-flight active scheduler, Beat Idiomatic C milestone engine, and standalone 4-experiment validation suite [sim/main.roc](sim/main.roc)).
- [src/](src/) & [build.zig](build.zig) — Native Zig 0.17 runtime (`coordinator`, bespoke HTTP wire API, append-only log store, `roc-bench.roc` parser, sandboxed interleaved A/B runner with `roc build --timings` + `clang -O3` + BLAKE3 miscompile verification, Ed25519 signing, and full CLI).
- [benchmarks/](benchmarks/) — Real deterministic Roc benchmark suites (251 total manifests across 6 directories / 7 primary suites, including 100 native Roc-vs-C apps; run `./roc-bench suite summary` for live counts):
  - `beat-c` ([benchmarks/beat_c/](benchmarks/beat_c), 17 apps): Canonical 17-app Beat-C Campaign flagship workloads (`collatz_400k`, `list_sum_200m`, `aoc_parse_960k`, `dict_800k`, `json_to_str_2m`, `sort_2m`, `sort_property`, `nbody_f64`, `matmul_f64`, `dec_finance`, `binary_trees`, `bytecode_vm`, `sha256_4mb`, `json_parse_100k`, `closure_pipe`, `sieve_2m`, `dijkstra_512`) paired with `IdiomaticC` (`clang -O3`) and `TunedC` (`clang -O3 -march=native -flto`) baselines, perturbed-input anti-CTFE checks, and clean libc hosts (`benchmarks/platform/`, `benchmarks/platform_alloc/`, and `benchmarks/platform_hosted/`). Default suite for `round` and `pass-audit`.
  - `apps` ([benchmarks/apps/](benchmarks/apps), 18 whole-program multi-module apps & ecosystem engines): 5 C-baselined multi-module apps (`mini_lisp_vm`, `mini_sql_btree`, `fhourstones_c4`, `jpeg_dct_codec`, `multi_mod_orderbook`); 2 headless Game Boy DMG emulators ([RocBoy](https://github.com/D35P4C1T0/rocboy) `rocboy_dmg` and [roc-ngb-emu](https://github.com/ricardo-valero/roc-ngb-emu) `roc_ngb_emu_dmg`, sharing `bench_rom/`); 3 real-world [GW-Jack/concave](https://github.com/GW-Jack/concave) packages (`concave_analytics`, `concave_auth`, `concave_monitor`); and 8 large pure-Roc [roc-awesome](https://github.com/lukewilliamboswell/roc-awesome) ecosystem engines fetched on demand at pinned commits (`roc_parser`, `roc_graph_layout`, `roc_font`, `termigan`, `roc_regex`, `roc_cbor`, `roc_deflate`, `roc_toml`).
  - `kernels` ([benchmarks/kernels/](benchmarks/kernels), 44 apps): Single-file compute, algorithmic, vectorization, image, HPC, graph, crypto & compression kernels ported from [llvm/llvm-test-suite](https://github.com/llvm/llvm-test-suite) and [lac-dcc/Benchmarks](https://github.com/lac-dcc/Benchmarks) — BenchmarkGame (`fannkuch_redux`, `spectral_norm`, `mandelbrot`, `fasta`, `regex_nfa`, `k_nucleotide`), PolyBench (`floyd_warshall`, `jacobi_2d`, `lu_decomp`, `cholesky`, `seidel_2d`), SciMark2/HPCG/ProxyApps (`fft_radix2`, `cg_spmv`, `monte_carlo_pi`, `comd_neighbors`, `backprop_train`, `multigrid_3d`), Vectorization & Image (`tsvc_vec_loops`, `slp_vec4_interchange`, `harris_corners`, `floyd_dither`), ADTs/Search/Graph (`queens_13`, `avl_trees`, `bh_barnes_hut`, `list_mergesort_adt`, `rbtree_map`, `tarjan_scc`, `dinic_flow`, `sat_dpll`, `kl_graph_part`), MiBench/BitBench (`huffman_codec`, `lz77_codec`, `aes_ctr`, `levenshtein_dp`, `base64_codec`, `bwt_mtf`, `aho_corasick`), and Misc (`reed_solomon`, `ray_sphere`, `expr_eval`, `convex_hull`, `str_template`, `csv_aggregate`, `rk4_ode`), all paired with `IdiomaticC` and `TunedC` baselines.
  - `roc-core` ([benchmarks/roc_core/](benchmarks/roc_core), 34 apps): Roc-specific language idioms, runtime kernels, stdlib, explicit SIMD, hosted ABI, polymorphism, ARC & LIR pass benchmarks — idioms (`dom_render`, `box_ecs_sim`, `sexpr_parser`, `word_index`, `str_slices_log`, `nested_graph_adj`, `persistent_tree`, `combinator_pipe`, `mlp_f32`, `sobel_blur_u8`, `miller_rabin_u128`, `ledger_dec`), runtime & LIR passes (`utf8_normalize`, `haversine_trig`, `float_csv_serde`, `lru_cache_dict`, `etl_list_pipeline`, `audio_biquad_i16`, `cps_trampoline`, `flag_loop_cow`, `pass_triggers`, `radix_sort_64mb`), stdlib & allocator (`iter_analytics`, `json_roundtrip`, `inspect_ast`, `http_header_scan`, `set_algebra`, `saturated_record_sim`, `crypto_merkle`, `mixed_heap_churn`), explicit 128-bit SIMD (`simd_csv_scan`, `simd_pixel_ops`), hosted-effect ABI (`hosted_abi_loop`), and `where`-constrained polymorphism + erased closures (`erased_poly_dispatch`), all paired with `IdiomaticC` and `TunedC` baselines.
  - `compile-time` ([benchmarks/compile_time/](benchmarks/compile_time), 9 workloads): 4 frontend `roc check` workloads (`all_syntax_modules`, `all_syntax_single`, `dag_modules_50`, `wide_row_poly`, regenerate with `gen_fe.py`) and 5 backend `roc build` workloads (`match_arms_4k`, `live_vars_300`, `loop_chain_200`, `mono_fanout`, `derived_codecs_ct`, regenerate with `gen_backend.py`).
  - `exercism` (15 flagship) + `exercism-full` (114 additional = 129 total, [benchmarks/exercism/](benchmarks/exercism)): MIT-licensed self-contained [exercism/roc](https://github.com/exercism/roc) exercises verified via `roc test --no-cache --opt=speed`.
  - **Virtual slices (`--suite <name>`):** `core` (137 = all suites except `exercism-full`, default coordinator set), `c-baseline` (100 = all C-baselined apps), `ct-mark` (21 = curated real-app compile-time/RSS/binary-size slice), `fe-ct` (4), `backend-ct` (5), `gameboy` (2), `concave` (3), and `all` (251).
- [web/index.html](web/index.html) — Read-only "Fill Up the Bar" milestone showcase (auto-fetches live `/snapshot.txt` when served by the coordinator, or opens offline directly via `file://`).
- [tests/e2e.sh](tests/e2e.sh) — Full end-to-end integration test covering Debug-compiler guard, HTTP coordinator, website endpoints, Ed25519 workers, two-tier trust isolation, private-local repos, Tier-2 promotion, real Roc-vs-C and Roc-vs-Roc paired execution, and swappable milestones.
