# roc-bench manifest — backend compile-time workload (loop_chain_200); regenerate with ../gen_backend.py
manifest = {
    name: "loop_chain_200",
    suite: "compile-time",
    mode: "app",
    archetype: "backend/loops",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    c_baseline: None,
    c_tuned: None,
}
