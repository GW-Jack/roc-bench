# roc-bench manifest — GW-Jack/concave real-world package (analytics)
manifest = {
    name: "concave_analytics",
    suite: "compile-time",
    mode: "check",
    archetype: "app/analytics",
    roc_entry: ".upstream/packages/analytics/Analytics.roc",
    run_args: [],
    perturbed_args: [],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    source_git: "https://github.com/GW-Jack/concave.git",
    source_rev: "354e9aacd763aa45d7f334426587c5e1de00295d",
    c_baseline: None,
    c_tuned: None,
}
