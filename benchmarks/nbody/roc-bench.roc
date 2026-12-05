manifest = {
    name: "nbody",
    archetype: "numeric-loop",
    roc_entry: "main.roc",
    run_args: [],
    expected_stdout_blake3: "edb5ff71e396eb41a6e7ddc3c4eda74b80de01c3c94ed69e7dae737c13dff69a",
    warmup_runs: 1,
    c_baseline: IdiomaticC({
        build_cmd: ["clang", "-O3", "-ffp-contract=off", "bench_c/main.c", "-lm", "-o", "bench_c/bench_c"],
        bin_path: "bench_c/bench_c",
        run_args: [],
    }),
}
