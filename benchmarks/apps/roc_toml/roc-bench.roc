# roc-bench manifest — Karakatiza666/roc-toml (TOML 1.0 CST parser & comment-preserving printer)
manifest = {
    name: "roc_toml",
    suite: "apps",
    mode: "app",
    archetype: "app/toml-parser",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    source_git: "https://github.com/Karakatiza666/roc-toml.git",
    source_rev: "009d73f830cf918e4a9ad441e1980a28b62e3232",
    source_patch: "offline_deps.patch",
    c_baseline: None,
    c_tuned: None,
}
