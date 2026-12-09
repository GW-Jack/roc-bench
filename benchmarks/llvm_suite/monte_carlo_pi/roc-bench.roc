# roc-bench manifest — LLVM Test Suite / SciMark2 (monte_carlo_pi)
manifest = {
    name: "monte_carlo_pi",
    suite: "llvm-suite",
    mode: "app",
    archetype: "fp/montecarlo",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 1e-6,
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
