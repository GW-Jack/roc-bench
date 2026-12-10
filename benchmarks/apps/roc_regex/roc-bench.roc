# roc-bench manifest — grayrest/roc-regex (pure-Roc NFA/DFA regex engine)
manifest = {
    name: "roc_regex",
    suite: "apps",
    mode: "app",
    archetype: "app/regex-engine",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    source_git: "https://github.com/grayrest/roc-regex.git",
    source_rev: "53f50e13a6abd23ee0dd34cf335047e060f7862e",
    c_baseline: None,
    c_tuned: None,
}
