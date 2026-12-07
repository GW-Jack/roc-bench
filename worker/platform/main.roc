platform ""
    requires {} { run : Str -> Str }
    exposes []
    packages {}
    provides { "roc_run": run_for_host }
    targets: {
        inputs_dir: "targets/",
        wasm32: {
            inputs: ["host.wasm", app],
            exports: ["wasm_alloc_input", "wasm_run", "wasm_result_len"],
        },
    }

run_for_host : Str -> Str
run_for_host = run
