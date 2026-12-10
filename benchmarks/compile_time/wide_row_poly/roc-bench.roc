# roc-bench manifest — frontend compile-time workload (wide_row_poly); regenerate with ../gen_fe.py
manifest = {
    name: "wide_row_poly",
    suite: "compile-time",
    mode: "check",
    archetype: "fe/row-poly",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: [],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    c_baseline: None,
    c_tuned: None,
}
