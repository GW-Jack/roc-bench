# roc-bench manifest — 17-App Native Suite (17th app: sort_property)
# The other 16 apps of the 17-app suite live in benchmarks/beat_c/ (scaled + paired with C baselines).
manifest = {
    name: "sort_property",
    suite: "suite-17",
    mode: "app",
    archetype: "sort/adt",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    c_baseline: None,
    c_tuned: None,
}
