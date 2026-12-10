# roc-bench manifest — llvm-kernels (multigrid_3d)
manifest = {
    name: "multigrid_3d",
    suite: "llvm-kernels",
    mode: "app",
    archetype: "hpc/multigrid",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 1e-4,
    warmup_runs: 1,
    c_baseline: IdiomaticC({
        build_cmd: ["clang", "-std=c11", "-Wall", "-Wextra", "-O3", "c_idiomatic.c", "-lm", "-o", "c_idiomatic_bin"],
        bin_path: "c_idiomatic_bin",
        run_args: [],
    }),
    c_tuned: TunedC({
        build_cmd: ["clang", "-std=c11", "-Wall", "-Wextra", "-O3", "-march=native", "-flto", "c_tuned.c", "-lm", "-o", "c_tuned_bin"],
        bin_path: "c_tuned_bin",
        run_args: [],
    }),
}
