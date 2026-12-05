manifest = {
    name: "hash_mix",
    archetype: "parser-ast",
    roc_entry: "main.roc",
    run_args: [],
    expected_stdout_blake3: "99e7efc47011aa24b443101993238d8879b0ebf82d85fef26e8fc5b72b899599",
    warmup_runs: 1,
    c_baseline: IdiomaticC({
        build_cmd: ["clang", "-O3", "bench_c/main.c", "-o", "bench_c/bench_c"],
        bin_path: "bench_c/bench_c",
        run_args: [],
    }),
}
