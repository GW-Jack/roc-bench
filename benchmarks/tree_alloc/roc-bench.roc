manifest = {
    name: "tree_alloc",
    archetype: "alloc-heavy",
    roc_entry: "main.roc",
    run_args: [],
    expected_stdout_blake3: "0bd598b3fa27d6f751e66aba90c037b17a6c6ff20ac2a430f2eea8a0ed19e951",
    warmup_runs: 1,
    c_baseline: IdiomaticC({
        build_cmd: ["clang", "-O3", "bench_c/main.c", "-o", "bench_c/bench_c"],
        bin_path: "bench_c/bench_c",
        run_args: [],
    }),
}
