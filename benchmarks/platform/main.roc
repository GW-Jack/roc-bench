platform ""
    requires {} { run! : Str => Str }
    exposes []
    packages {}
    provides { "roc_run": run_for_host! }
    targets: {
        inputs_dir: "targets/",
        x64mac: { inputs: ["libhost.a", app] },
        arm64mac: { inputs: ["libhost.a", app] },
        x64glibc: { inputs: ["Scrt1.o", "crti.o", "libhost.a", app, "crtn.o", "libc.so"] },
        arm64glibc: { inputs: ["Scrt1.o", "crti.o", "libhost.a", app, "crtn.o", "libc.so"] },
        x64musl: { inputs: ["libhost.a", app] },
        arm64musl: { inputs: ["libhost.a", app] },
    }

run_for_host! : Str => Str
run_for_host! = |input| run!(input)
