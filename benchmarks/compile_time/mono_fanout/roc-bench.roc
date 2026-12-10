# roc-bench manifest — backend compile-time workload (mono_fanout); regenerate with ../gen_backend.py
manifest = {
    name: "mono_fanout",
    suite: "compile-time",
    mode: "app",
    archetype: "backend/mono-fanout",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    c_baseline: None,
    c_tuned: None,
}
