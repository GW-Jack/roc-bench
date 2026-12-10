# roc-bench manifest — lukewilliamboswell/roc-font (TrueType/OpenType parser & text shaper)
manifest = {
    name: "roc_font",
    suite: "apps",
    mode: "app",
    archetype: "app/font-shaper",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    source_git: "https://github.com/lukewilliamboswell/roc-font.git",
    source_rev: "5f7787bb6917404616cbb45d1afdad82ba446dd1",
    c_baseline: None,
    c_tuned: None,
}
