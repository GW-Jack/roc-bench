#!/usr/bin/env sh
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
RB="$ROOT/roc-bench"
ROC_BIN="${ROC_BIN:-$ROOT/../roc/zig-out/bin/roc}"
PORT="${E2E_PORT:-18787}"
URL="http://127.0.0.1:$PORT"
DATA_DIR="$(mktemp -d /tmp/roc-bench-e2e.XXXXXX)"

COORD_PID=""
cleanup() {
    if [ -n "$COORD_PID" ]; then
        kill "$COORD_PID" 2>/dev/null || true
        wait "$COORD_PID" 2>/dev/null || true
    fi
    rm -rf "$DATA_DIR"
}
trap cleanup EXIT

echo "=== 1. Zig unit tests ==="
zig build --build-file "$ROOT/build.zig" test

echo "=== 2. Debug compiler guard check ==="
if "$ROC_BIN" --version | grep -q "debug-"; then
    if "$RB" --data-dir "$DATA_DIR" try guard-check --compiler "$ROC_BIN" >/dev/null 2>&1; then
        echo "FAIL: Debug compiler should have been rejected without --allow-debug-compiler"
        exit 1
    fi
    echo "PASS: Debug compiler rejected by default (requires ReleaseFast or --allow-debug-compiler)"
fi

echo "=== 3. Start real HTTP Coordinator on $URL ==="
"$RB" --data-dir "$DATA_DIR" --web-dir "$ROOT/web" --roc-bin "$ROC_BIN" \
    coordinator start --host 127.0.0.1 --port "$PORT" >"$DATA_DIR/coord.log" 2>&1 &
COORD_PID=$!

# Wait for coordinator readiness
ready=0
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    if curl -sf "$URL/api/health" | grep -q "OK|roc-bench-coordinator-v1"; then
        ready=1
        break
    fi
    sleep 0.2
done
if [ "$ready" -ne 1 ]; then
    echo "FAIL: coordinator did not become ready"
    cat "$DATA_DIR/coord.log"
    exit 1
fi
echo "PASS: coordinator healthy"

echo "=== 4. Verify read-only Website & bespoke /snapshot.txt endpoints ==="
curl -sf "$URL/" | grep -q "Beat Idiomatic C Across the Board"
curl -sf "$URL/snapshot.txt" | grep -q "FORMAT|roc-bench-snapshot-v1"
echo "PASS: website HTML and live /snapshot.txt served cleanly"

echo "=== 5. Register two workers (volunteer public-signed + cloud all-cloud-sandbox) ==="
"$RB" --url "$URL" worker init --name volunteer-node --trust public-signed --owner community --config "$DATA_DIR/w0.cfg"
"$RB" --url "$URL" worker init --name cloud-sandbox --trust all-cloud-sandbox --owner jack --config "$DATA_DIR/w1.cfg"

echo "=== 6. Submit 2 public C-baselined repos + 1 private-local repo ==="
"$RB" --url "$URL" repo submit --dir "$ROOT/benchmarks/beat_c/collatz_400k" --public
"$RB" --url "$URL" repo submit --dir "$ROOT/benchmarks/beat_c/sieve_2m" --public
"$RB" --url "$URL" repo submit --dir "$ROOT/benchmarks/beat_c/binary_trees" --private-local --worker cloud-sandbox

echo "=== 7. Submit unmerged Tier-1 try commit ==="
"$RB" --url "$URL" --allow-debug-compiler try try-opt-experiment --compiler "$ROC_BIN" --author jack

echo "=== 8. Verify Two-Tier Trust Isolation on volunteer-node (public-signed) ==="
# Run 3 A/A calibration pairs + 2 public C-baseline anchor runs, then 1 more poll which MUST return IDLE
# (volunteer-node must NOT receive Tier-1 try-opt-experiment or cloud-sandbox's private-local tree_alloc!)
OUT_VOL="$("$RB" --url "$URL" --allow-debug-compiler worker start --worker-id 0 --max-jobs 6 --pairs 1)"
echo "$OUT_VOL"
echo "$OUT_VOL" | grep -q "IDLE|no_eligible_variants_for_trust_public-signed"
echo "PASS: Two-tier trust isolation verified (volunteer-node never received Tier-1 try or private repo)"

echo "=== 9. Verify cloud-sandbox executes private-local repo + Tier-1 try commit ==="
# 3 A/A + 1 private binary_trees C-baseline + 2 Tier-1 try paired runs
OUT_CLOUD="$("$RB" --url "$URL" --allow-debug-compiler worker start --worker-id 1 --max-jobs 6 --pairs 1 --private-repo-dir "$ROOT/benchmarks/beat_c/binary_trees")"
echo "$OUT_CLOUD"
echo "$OUT_CLOUD" | grep -q "repo=binary_trees"
echo "$OUT_CLOUD" | grep -q "x=1"
echo "PASS: cloud-sandbox executed both private-local repo and Tier-1 try commit"

echo "=== 10. Maintainer approval promotes variant 1 to Tier-2 -> volunteer-node now runs it ==="
"$RB" --url "$URL" pr approve 1
OUT_VOL2="$("$RB" --url "$URL" --allow-debug-compiler worker start --worker-id 0 --once --pairs 1)"
echo "$OUT_VOL2"
echo "$OUT_VOL2" | grep -q "x=1"
echo "PASS: Tier-2 promotion verified (volunteer-node picked up signed/approved variant 1)"

echo "=== 11. Verify all CLI manifold queries on real collected observations ==="
"$RB" --url "$URL" gaps
"$RB" --url "$URL" pr list
set +e
PR_OUT="$("$RB" --url "$URL" pr status 1)"
PR_EXIT=$?
set -e
echo "$PR_OUT"
echo "pr status 1 exit code = $PR_EXIT"
if [ "$PR_EXIT" -ne 2 ]; then
    echo "FAIL: expected exit code 2 (COLLECTING) when x86_rt is unobserved, got $PR_EXIT"
    exit 1
fi
echo "PASS: Cross-arch uncertainty guard returned exit code 2 (COLLECTING)"
"$RB" --url "$URL" ask --for arm64-prod
"$RB" --url "$URL" profiles --count 2
"$RB" --url "$URL" repo list
"$RB" --url "$URL" worker status

echo "=== 12. Verify swappable milestone updates live /snapshot.txt ==="
"$RB" --url "$URL" milestone set beat-c-15 "Beat Idiomatic C by 15%" 0.85
curl -sf "$URL/snapshot.txt" | grep -q "MILESTONE|beat-c-15|Beat Idiomatic C by 15%"
echo "PASS: swappable milestone reflected live in /snapshot.txt"

echo ""
echo "ALL END-TO-END TESTS PASSED!"
