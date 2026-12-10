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

### 5. Repository Layout
- [engine.roc](engine.roc) & [sim/](sim/) — Pure-Roc mathematical core (Student-$t_4$ A/A EM, robust factor IRLS, Empirical-Bayes canary residuals, Chebyshev Pareto manifold, 5D Halton QMC hypervolume, ROPE PR classifier, Sherman-Morrison in-flight active scheduler, Beat Idiomatic C milestone engine, and standalone 4-experiment validation suite [sim/main.roc](sim/main.roc)).
- [src/](src/) & [build.zig](build.zig) — Native Zig 0.17 runtime (`coordinator`, bespoke HTTP wire API, append-only log store, `roc-bench.roc` parser, sandboxed interleaved A/B runner with `roc build --timings` + `clang -O3` + BLAKE3 miscompile verification, Ed25519 signing, and full CLI).
- [benchmarks/](benchmarks/) — Real deterministic Roc benchmark suites (239 total manifests across 13 suites, including 96 native Roc-vs-C apps, plus the virtual `--suite ct-mark` slice):
  - `beat-c` (17 apps): Full 17-app Beat-C Campaign scaled workloads (`collatz_400k`, `list_sum_200m`, `aoc_parse_960k`, `dict_800k`, `json_to_str_2m`, `sort_2m`, `sort_property`, `nbody_f64`, `matmul_f64`, `dec_finance`, `binary_trees`, `bytecode_vm`, `sha256_4mb`, `json_parse_100k`, `closure_pipe`, `sieve_2m`, `dijkstra_512`) paired with both `IdiomaticC` (`clang -O3`) and `TunedC` (`clang -O3 -march=native -flto`) baselines, perturbed-input anti-CTFE checks, and clean libc hosts (`benchmarks/platform/` and `benchmarks/platform_alloc/`).
  - `llvm-suite` (36 apps): Curated non-overlapping ports from [llvm/llvm-test-suite](https://github.com/llvm/llvm-test-suite) (`SingleSource/Benchmarks/` & `MultiSource/Benchmarks/`) and [lac-dcc/Benchmarks](https://github.com/lac-dcc/Benchmarks) covering BenchmarkGame (`fannkuch_redux`, `spectral_norm`, `mandelbrot`, `fasta`, `regex_nfa`, `k_nucleotide`), PolyBench (`floyd_warshall`, `jacobi_2d`, `lu_decomp`, `cholesky`, `seidel_2d`), SciMark2 & HPCG (`fft_radix2`, `cg_spmv`, `monte_carlo_pi`), Stanford/Olden/Shootout ADTs (`queens_13`, `avl_trees`, `bh_barnes_hut`, `list_mergesort_adt`, `rbtree_map`), MiBench & BitBench (`huffman_codec`, `lz77_codec`, `aes_ctr`, `levenshtein_dp`, `base64_codec`, `bwt_mtf`, `aho_corasick`), Graph & Search (`tarjan_scc`, `dinic_flow`, `sat_dpll`), and Misc/Prolangs/McCat (`reed_solomon`, `ray_sphere`, `expr_eval`, `convex_hull`, `str_template`, `csv_aggregate`, `rk4_ode`), each paired with both `IdiomaticC` (`clang -O3`) and `TunedC` (`clang -O3 -march=native -flto`) baselines and perturbed-input checks.
  - `llvm-apps` (4 multi-module apps): Whole-program multi-module applications inspired by `llvm-test-suite/MultiSource/Applications/` — 5-module Scheme/Lisp lexer+parser+bytecode compiler+VM (`mini_lisp_vm`), 5-module B-tree SQL query engine (`mini_sql_btree`), 3-module Connect-4 bitboard alpha-beta + transposition-table search (`fhourstones_c4`), and 4-module JPEG 8x8 DCT/quantize/Huffman/bitstream codec (`jpeg_dct_codec`), each paired with `IdiomaticC` and `TunedC` baselines.
  - `llvm-kernels` (8 apps): Targeted vectorization, image-processing, HPC, and combinatorial kernels from `llvm-test-suite` (`TSVC`, `LoopInterchange`, `ImageProcessing`, `DOE-ProxyApps-C`, `Rodinia`, `ASC_Sequoia`, `VersaBench`) — 10-kernel auto-vectorization suite (`tsvc_vec_loops`), SLP 4-wide vector + loop-interchange (`slp_vec4_interchange`), Harris corner detection pipeline (`harris_corners`), Floyd-Steinberg error-diffusion dithering (`floyd_dither`), CoMD 3D cell-list Lennard-Jones MD (`comd_neighbors`), 3-layer MLP backpropagation training (`backprop_train`), 3D V-cycle geometric multigrid solver (`multigrid_3d`), and Kernighan-Lin graph partitioning (`kl_graph_part`), each paired with `IdiomaticC` and `TunedC` baselines.
  - `roc-idioms` (12 apps): Targeted Roc-idiomatic and runtime/type-coverage benchmarks closing gaps left by C-ported suites — recursive DOM rendering (`dom_render`), `Box` heap-state mutation (`box_ecs_sim`), `Try`+`?` S-expression parsing over seamless `List.sublist` slices (`sexpr_parser`), `Dict(Str, List(U64))` inverted index (`word_index`), zero-copy string slicing/cleaning (`str_slices_log`), nested refcounted `List(List(U64))` graph passes (`nested_graph_adj`), persistent `rc > 1` treap snapshots (`persistent_tree`), runtime-erased closure pipelines `List(I64 -> I64)` (`combinator_pipe`), `F32` neural network inference (`mlp_f32`), `U8`/`I32` 2D image convolution (`sobel_blur_u8`), `U128` Miller-Rabin primality (`miller_rabin_u128`), and `Dec` + 8-variant tag union ledger (`ledger_dec`), each paired with `IdiomaticC` and `TunedC` baselines.
  - `roc-runtime` (11 apps): Targeted runtime-kernel, LIR-pass, multi-module, and beyond-cache benchmarks — multilingual UTF-8 validation/lossy/Unicode trim (`utf8_normalize`), pure-Zig `float_math` trig (`haversine_trig`), `F64`/`Dec` CSV parsing & formatting (`float_csv_serde`), `Dict.remove` + `Set` eviction churn (`lru_cache_dict`), pure-functional `List` ETL pipeline (`etl_list_pipeline`), narrow-int `I16`/`I8`/`U16` DSP + quantized GEMV (`audio_biquad_i16`), 1.5M-deep erased-closure tail-call trampoline (`cps_trampoline`), flag-controlled `while !$done` loop COW guard (`flag_loop_cow`), direct `box_reuse` + `return_slot` LIR pass-pinning (`pass_triggers`), 6-module `I128` order-book matching engine (`multi_mod_orderbook`), and 64 MB beyond-cache LSD radix sort (`radix_sort_64mb`), each paired with `IdiomaticC` and `TunedC` baselines.
  - `roc-stdlib` (8 apps): First-class Roc 0.1.0 stdlib & allocator-profile benchmarks — lazy `Iter` analytics (`iter_analytics`), builtin `Json.parse`/`Json.to_str` round-trip (`json_roundtrip`), recursive ADT `Str.inspect` serialization (`inspect_ast`), HTTP caseless header search + UTF-16LE decoding (`http_header_scan`), `Set` algebra + `Dict` iteration (`set_algebra`), wide `{ ..r }` record updates + saturating/checked overflow math (`saturated_record_sim`), builtin `Crypto.SHA256` + `Crypto.BLAKE3` Merkle tree (`crypto_merkle`), and mixed-size 16B–4KB out-of-order heap churn (`mixed_heap_churn`), each paired with `IdiomaticC` and `TunedC` baselines.
  - `gameboy` (2 emulators): Headless, zero-SDL, deterministic DMG benchmarks for both [RocBoy](https://github.com/D35P4C1T0/rocboy) (MIT) and [roc-ngb-emu](https://github.com/ricardo-valero/roc-ngb-emu) (fetched on demand at pinned commit + minimal Roc 0.1.0 patch), both running the open-source 32 KiB `BenchRom.roc` exercising SM83 CPU, CB opcodes, WRAM, VRAM tiles/map, 16 animated OAM sprites, PPU scanlines, Timer, and APU.
  - `exercism` (15 flagship) + `exercism-full` (114 additional = 129 total): MIT-licensed self-contained [exercism/roc](https://github.com/exercism/roc) exercises verified via `roc test --no-cache --opt=speed`.
  - `compile-time` (4 suites): `all_syntax_modules` (12-module syntax graph), `all_syntax_single` (single-file syntax/checker stress), `dag_modules_50` (50-module 10-layer diamond dependency DAG), and `wide_row_poly` (48-tag open union + 32-shape extensible-record row-polymorphism inference) via `roc check --no-cache`. Regenerate generated suites with `benchmarks/compile_time/gen_ct.py`.
  - `backend-ct` (5 apps): generated compile-time stress workloads — large single procedures (`match_arms_4k`, `live_vars_300`, `loop_chain_200`), polymorphic monomorphization fan-out (`mono_fanout`), and derived `Json`+`Str.inspect` codec synthesis (`derived_codecs_ct`). Regenerate with `benchmarks/backend_ct/gen.py`.
  - `concave` (3 real-world packages): [GW-Jack/concave](https://github.com/GW-Jack/concave) multi-module pure-Roc packages (`analytics`, `monitor`, `auth`) fetched at pinned commit.
  - `ct-mark` (virtual curated slice, 13 targets): LLVM `CTMark`-style compile-time, peak compiler RSS, and binary-size tracking slice across real multi-module apps (`mini_lisp_vm`, `mini_sql_btree`, `fhourstones_c4`, `jpeg_dct_codec`, `multi_mod_orderbook`, `rocboy_dmg`, `roc_ngb_emu_dmg`, `concave_analytics`, `concave_auth`, `concave_monitor`, `json_roundtrip`) plus key compile-time stress anchors (`derived_codecs_ct`, `dag_modules_50`). Selectable anywhere via `--suite ct-mark`.
- [web/index.html](web/index.html) — Read-only "Fill Up the Bar" milestone showcase (auto-fetches live `/snapshot.txt` when served by the coordinator, or opens offline directly via `file://`).
- [tests/e2e.sh](tests/e2e.sh) — Full end-to-end integration test covering Debug-compiler guard, HTTP coordinator, website endpoints, Ed25519 workers, two-tier trust isolation, private-local repos, Tier-2 promotion, real Roc-vs-C and Roc-vs-Roc paired execution, and swappable milestones.
