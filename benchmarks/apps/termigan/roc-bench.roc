# roc-bench manifest — hassox/termigan (pure-Roc VT100/ANSI terminal emulator core)
manifest = {
    name: "termigan",
    suite: "apps",
    mode: "app",
    archetype: "app/vt100-term",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    source_git: "https://github.com/hassox/termigan.git",
    source_rev: "a41fc06ca22e4ed5844c891b91eb601c1cd9e858",
    c_baseline: None,
    c_tuned: None,
}
