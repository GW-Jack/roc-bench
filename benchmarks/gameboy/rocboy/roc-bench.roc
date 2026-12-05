# roc-bench manifest — RocBoy Game Boy (DMG/CGB) Emulator (D35P4C1T0/rocboy, MIT)
# Vendored pure-Roc core @ 44c8a6772b5b824a03e7477fe1aa61b117b2b594, running headlessly
# on BenchRom.roc (60 DMG frames with full CPU + PPU + OAM + Timer + APU).
manifest = {
    name: "rocboy_dmg",
    suite: "gameboy",
    mode: "app",
    archetype: "emu/gameboy",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    c_baseline: None,
    c_tuned: None,
}
