# roc-bench manifest — LLVM Test Suite / BenchmarkGame (fannkuch_redux)
manifest = {
    name: "fannkuch_redux",
    suite: "llvm-suite",
    mode: "app",
    archetype: "perm/mut",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    c_baseline: IdiomaticC({
        build_cmd: ["clang", "-std=c11", "-Wall", "-Wextra", "-O3", "c_idiomatic.c", "-o", "c_idiomatic_bin", "-lm"],
        bin_path: "c_idiomatic_bin",
        run_args: [],
    }),
    c_tuned: TunedC({
        build_cmd: ["clang", "-std=c11", "-Wall", "-Wextra", "-O3", "-march=native", "-flto", "c_tuned.c", "-o", "c_tuned_bin", "-lm"],
        bin_path: "c_tuned_bin",
        run_args: [],
    }),
}
