# roc-bench manifest — backend compile-time workload (live_vars_300); regenerate with ../gen_backend.py
manifest = {
    name: "live_vars_300",
    suite: "compile-time",
    mode: "app",
    archetype: "backend/liveness",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    c_baseline: None,
    c_tuned: None,
}
