manifest = {
    name: "sieve_primes",
    archetype: "numeric-loop",
    roc_entry: "main.roc",
    run_args: [],
    expected_stdout_blake3: "b91375626e0374c8443b082014da0d7f8d2fb2e2eb5f87cdf6717e17845b7848",
    warmup_runs: 1,
    c_baseline: IdiomaticC({
        build_cmd: ["clang", "-O3", "bench_c/main.c", "-o", "bench_c/bench_c"],
        bin_path: "bench_c/bench_c",
        run_args: [],
    }),
}
