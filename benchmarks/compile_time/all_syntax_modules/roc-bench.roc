# roc-bench manifest — Multi-module frontend compile-time benchmark (12 modules)
manifest = {
    name: "all_syntax_modules",
    suite: "compile-time",
    mode: "check",
    archetype: "fe/multi-module",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: [],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    c_baseline: None,
    c_tuned: None,
}
