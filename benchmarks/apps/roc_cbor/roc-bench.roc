# roc-bench manifest — Karakatiza666/roc-cbor (CBOR binary codec with derived readers/writers)
manifest = {
    name: "roc_cbor",
    suite: "apps",
    mode: "app",
    archetype: "app/cbor-codec",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    source_git: "https://github.com/Karakatiza666/roc-cbor.git",
    source_rev: "2a6783819d4e1500723599075ab09665f2fb5a2e",
    c_baseline: None,
    c_tuned: None,
}
