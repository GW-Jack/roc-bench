# roc-bench manifest — niclas-ahden/roc-deflate (pure-Roc DEFLATE compressor/decompressor)
manifest = {
    name: "roc_deflate",
    suite: "apps",
    mode: "app",
    archetype: "app/deflate",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    source_git: "https://github.com/niclas-ahden/roc-deflate.git",
    source_rev: "d2ebe915859589aff660ea5fe05de38930677d47",
    c_baseline: None,
    c_tuned: None,
}
