# roc-bench manifest — roc-ngb-emu Game Boy (DMG/CGB) Emulator (ricardo-valero/roc-ngb-emu)
# Cloned on demand at pinned commit 5ac1901f02bfbf1c1a0c4a2e4c8f1a36654d6267 with minimal
# Roc 0.1.0 compatibility patch (roc_0_1_0.patch), running headlessly on BenchRom.roc.
manifest = {
    name: "roc_ngb_emu_dmg",
    suite: "gameboy",
    mode: "app",
    archetype: "emu/gameboy",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    source_git: "https://github.com/ricardo-valero/roc-ngb-emu.git",
    source_rev: "5ac1901f02bfbf1c1a0c4a2e4c8f1a36654d6267",
    source_patch: "roc_0_1_0.patch",
    c_baseline: None,
    c_tuned: None,
}
