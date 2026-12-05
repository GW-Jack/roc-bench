# roc-bench manifest — Single-file syntax & type-checker stress benchmark
manifest = {
    name: "all_syntax_single",
    suite: "compile-time",
    mode: "check",
    archetype: "fe/syntax-stress",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: [],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    c_baseline: None,
    c_tuned: None,
}
