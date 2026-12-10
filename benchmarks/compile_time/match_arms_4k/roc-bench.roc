# roc-bench manifest — backend compile-time workload (match_arms_4k); regenerate with ../gen_backend.py
manifest = {
    name: "match_arms_4k",
    suite: "compile-time",
    mode: "app",
    archetype: "backend/match",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    c_baseline: None,
    c_tuned: None,
}
