# roc-bench manifest — lukewilliamboswell/roc-graph-layout (Sugiyama layered + orthogonal routing)
manifest = {
    name: "roc_graph_layout",
    suite: "apps",
    mode: "app",
    archetype: "app/graph-layout",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    source_git: "https://github.com/lukewilliamboswell/roc-graph-layout.git",
    source_rev: "fca194230040732e1197ca5c60b47d54a9a0bc81",
    c_baseline: None,
    c_tuned: None,
}
