platform ""
    requires {} { run! : Str => Str }
    exposes [Host]
    packages {}
    provides { "roc_run": run_for_host! }
    hosted {
        "roc_host_mix_u64": Host.mix_u64!,
        "roc_host_step_rec": Host.step_rec!,
        "roc_host_hash_str": Host.hash_str!,
    }
    targets: {
        inputs_dir: "targets/",
        x64mac: { inputs: ["libhost.a", app] },
        arm64mac: { inputs: ["libhost.a", app] },
        x64glibc: { inputs: ["Scrt1.o", "crti.o", "libhost.a", app, "crtn.o", "libc.so"] },
        arm64glibc: { inputs: ["Scrt1.o", "crti.o", "libhost.a", app, "crtn.o", "libc.so"] },
        x64musl: { inputs: ["libhost.a", app] },
        arm64musl: { inputs: ["libhost.a", app] },
    }

import Host

run_for_host! : Str => Str
run_for_host! = |input| run!(input)
