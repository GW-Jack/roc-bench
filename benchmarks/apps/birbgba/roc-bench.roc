# roc-bench manifest — birbGBA Game Boy Advance Emulator (zhenweigc/birbGBA, GPL-3.0)
# Cloned on demand at pinned commit 495be40859df4d97a0304a38fc9ef95bbf23625d with a
# 1-line package header patch, running headlessly on a synthetic ARM+Thumb+DMA3+PPU Mode 3 ROM.
manifest = {
    name: "birbgba",
    suite: "apps",
    mode: "app",
    archetype: "emu/gba",
    roc_entry: "main.roc",
    run_args: [],
    perturbed_args: ["x", "x", "x"],
    expected_stdout_blake3: "",
    float_rel_tol: 0.0,
    warmup_runs: 1,
    source_git: "https://github.com/zhenweigc/birbGBA.git",
    source_rev: "495be40859df4d97a0304a38fc9ef95bbf23625d",
    source_patch: "package_header.patch",
    c_baseline: None,
    c_tuned: None,
}
