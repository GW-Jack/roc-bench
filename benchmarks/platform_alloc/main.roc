platform ""
    requires {} { run! : Str => Str }
    exposes [Host]
    packages {}
    provides { "roc_run": run_for_host! }
    hosted {
        "roc_host_alloc_count": Host.alloc_count!,
        "roc_host_alloc_bytes": Host.alloc_bytes!,
    }
    targets: {
        inputs_dir: "targets/",
        x64mac: { inputs: ["libhost.a", app] },
        arm64mac: { inputs: ["libhost.a", app] },
        x64glibc: { inputs: ["libhost.a", app] },
        arm64glibc: { inputs: ["libhost.a", app] },
        x64musl: { inputs: ["libhost.a", app] },
        arm64musl: { inputs: ["libhost.a", app] },
    }

import Host

run_for_host! : Str => Str
run_for_host! = |input| run!(input)
