# roc-bench manifest — lukewilliamboswell/roc-parser (real-world multi-format parser combinators)
manifest = {
    name: "roc_parser",
    suite: "apps",
    mode: "app",
    archetype: "app/parser",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    source_git: "https://github.com/lukewilliamboswell/roc-parser.git",
    source_rev: "23e44a47df2f93dc6a051290f85fee67b0f907fa",
    source_patch: "offline_deps.patch",
    c_baseline: None,
    c_tuned: None,
}
