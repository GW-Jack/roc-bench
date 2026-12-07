#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ROC_BIN="${ROC_BIN:-$ROOT_DIR/../roc/.claude/worktrees/beat-c-campaign/zig-out/bin/roc}"
if [ ! -x "$ROC_BIN" ]; then
  ROC_BIN="${ROC_BIN_FALLBACK:-$ROOT_DIR/../roc/zig-out/bin/roc}"
fi

mkdir -p "$ROOT_DIR/worker/platform/targets/wasm32" "$ROOT_DIR/worker/src"

echo "1) Building freestanding wasm32 host object..."
zig build-obj \
  -target wasm32-freestanding \
  -O ReleaseSmall \
  -fPIC \
  -ffunction-sections \
  -fdata-sections \
  -fcompiler-rt \
  -femit-bin="$ROOT_DIR/worker/platform/targets/wasm32/host.wasm" \
  "$ROOT_DIR/worker/platform/host.zig"

echo "2) Compiling pure-Roc EngineCore to worker/src/engine.wasm..."
(
  cd "$ROOT_DIR"
  "$ROC_BIN" build --no-cache --target=wasm32 --opt=speed --output=worker/src/engine.wasm engine_wasm.roc
)

ls -lh "$ROOT_DIR/worker/src/engine.wasm"
