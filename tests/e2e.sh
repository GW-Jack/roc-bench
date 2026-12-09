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
"$RB" --url "$URL" --allow-debug-compiler try try-opt-experiment --compiler "$ROC_BIN" --author jack --local-only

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

# An x86 worker that never reports: with it in the fleet, a verdict has to answer for x86 too,
# which is what the BOUNDARY check below relies on.
curl -sf -X POST "$URL/api/workers/register" --data-binary "WORKER|x86-node|1|public-signed|community|-" >/dev/null

echo "=== 11. Verify all CLI manifold queries & 3-Stage Regimes (COMPILE_ONLY / MONOTONE / BOUNDARY) ==="
"$RB" --url "$URL" gaps
"$RB" --url "$URL" pr list
# Variant 1 ran with identical compiler binary -> Stage 0 COMPILE_ONLY (same_code=true, runtime provably 0)
set +e
PR1_OUT="$("$RB" --url "$URL" pr status 1)"
set -e
echo "$PR1_OUT"
echo "$PR1_OUT" | grep -q "REGIME:       COMPILE_ONLY"
echo "PASS: Stage 0 COMPILE_ONLY detected automatically from identical .text BLAKE3"

# Variant 2: Stage 1 MONOTONE universal win on ARM64 alone (new pass adds +4% codegen compile time,
# but scope=monotone, code_size <= 0, rss <= 0, concordant -16% runtime -> inside --opt=speed cone, resolves exit 0)
"$RB" --url "$URL" --allow-debug-compiler try monotone-arc-win --compiler "$ROC_BIN" --author jack --scope monotone --local-only >/dev/null
curl -sf -X POST "$URL/api/jobs/submit" --data-binary "RESULT|0|2|0|0|0|0.010000|0.040000|-0.160000|-0.060000|0|a1|-0.020000|0" >/dev/null
curl -sf -X POST "$URL/api/jobs/submit" --data-binary "RESULT|0|2|0|1|0|0.010000|0.035000|-0.170000|-0.050000|0|a2|-0.015000|0" >/dev/null
curl -sf -X POST "$URL/api/jobs/submit" --data-binary "RESULT|0|2|0|2|0|0.010000|0.045000|-0.150000|-0.070000|0|a3|-0.010000|0" >/dev/null
set +e
PR2_OUT="$("$RB" --url "$URL" pr status 2)"
PR2_EXIT=$?
set -e
echo "$PR2_OUT"
echo "$PR2_OUT" | grep -q "REGIME:       MONOTONE"
echo "$PR2_OUT" | grep -q "VERDICT:      EXPANSION"
if [ "$PR2_EXIT" -ne 0 ]; then
    echo "FAIL: expected exit code 0 for clear Stage 1 MONOTONE win on ARM64 alone, got $PR2_EXIT"
    exit 1
fi
echo "PASS: Stage 1 MONOTONE win (even with +4% pass compile time) resolved immediately on ARM64 alone (exit 0)"

# Variant 3: Stage 2 BOUNDARY via explicit compiler scope (--scope boundary, e.g. regalloc/cmov
# with ZERO .text size change!) -> still triggers BOUNDARY and returns exit 2 (COLLECTING)
"$RB" --url "$URL" --allow-debug-compiler try boundary-regalloc --compiler "$ROC_BIN" --author jack --scope boundary --local-only >/dev/null
curl -sf -X POST "$URL/api/jobs/submit" --data-binary "RESULT|0|3|0|0|0|0.000000|0.010000|-0.090000|0.000000|0|b1|0.000000|0" >/dev/null
curl -sf -X POST "$URL/api/jobs/submit" --data-binary "RESULT|0|3|0|1|0|0.000000|0.010000|-0.100000|0.000000|0|b2|0.000000|0" >/dev/null
curl -sf -X POST "$URL/api/jobs/submit" --data-binary "RESULT|0|3|0|2|0|0.000000|0.010000|-0.080000|0.000000|0|b3|0.000000|0" >/dev/null
set +e
PR3_OUT="$("$RB" --url "$URL" pr status 3)"
PR3_EXIT=$?
set -e
echo "$PR3_OUT"
echo "$PR3_OUT" | grep -q "REGIME:       BOUNDARY"
if [ "$PR3_EXIT" -ne 2 ]; then
    echo "FAIL: expected exit code 2 (COLLECTING) for Stage 2 BOUNDARY PR when x86_rt is unobserved, got $PR3_EXIT"
    exit 1
fi
echo "PASS: Stage 2 BOUNDARY (scope=boundary even with y_text=0) escalated to cross-arch guard (exit 2)"

# Variant 4: Stage 1 MONOTONE strict pessimization (+15% runtime) -> cone-dominated immediately on ARM64 alone (exit 3)
"$RB" --url "$URL" --allow-debug-compiler try monotone-pessimization --compiler "$ROC_BIN" --author jack --scope monotone --local-only >/dev/null
curl -sf -X POST "$URL/api/jobs/submit" --data-binary "RESULT|0|4|0|0|0|0.005000|0.005000|0.150000|0.000000|0|p1|0.000000|0" >/dev/null
curl -sf -X POST "$URL/api/jobs/submit" --data-binary "RESULT|0|4|0|1|0|0.005000|0.005000|0.140000|0.000000|0|p2|0.000000|0" >/dev/null
curl -sf -X POST "$URL/api/jobs/submit" --data-binary "RESULT|0|4|0|2|0|0.005000|0.005000|0.160000|0.000000|0|p3|0.000000|0" >/dev/null
set +e
PR4_OUT="$("$RB" --url "$URL" pr status 4)"
PR4_EXIT=$?
set -e
echo "$PR4_OUT"
echo "$PR4_OUT" | grep -q "VERDICT:      DOMINATED"
if [ "$PR4_EXIT" -ne 3 ]; then
    echo "FAIL: expected exit code 3 (DOMINATED) for strict pessimization on ARM64 alone, got $PR4_EXIT"
    exit 1
fi
echo "PASS: Strict pessimization rejected immediately as DOMINATED on ARM64 alone (exit 3)"

"$RB" --url "$URL" ask --for arm64-prod
"$RB" --url "$URL" profiles --count 2
"$RB" --url "$URL" repo list
"$RB" --url "$URL" worker status

echo "=== 12. Verify swappable milestone updates live /snapshot.txt ==="
"$RB" --url "$URL" milestone set beat-c-15 "Beat Idiomatic C by 15%" 0.85
curl -sf "$URL/snapshot.txt" | grep -q "MILESTONE|beat-c-15|Beat Idiomatic C by 15%"
echo "PASS: swappable milestone reflected live in /snapshot.txt"

echo "=== 13. Opt levels: an unknown one is refused, a variant keeps the one it was registered with ==="
if "$RB" --url "$URL" --opt fastest gaps >/dev/null 2>&1; then
    echo "FAIL: an unknown --opt level should have been refused"
    exit 1
fi
"$RB" --url "$URL" --allow-debug-compiler --opt native try --local-only --compiler "$ROC_BIN" native-try | grep -q "name=native-try  opt=native"
grep -q "|native-try|.*|native$" "$DATA_DIR/variants.log"
grep -q "^VARIANT|0|main|.*|speed$" "$DATA_DIR/variants.log"
echo "PASS: --opt is validated, recorded per variant, and the name is found after the flags"

echo "=== 14. One-command local round (no coordinator, no worker) ==="
# --opt dev keeps this quick under a Debug compiler; the candidate is the base, so the code is identical.
set +e
ROUND_OUT="$("$RB" --data-dir "$DATA_DIR/round" --allow-debug-compiler --opt dev round e2e-round --compiler "$ROC_BIN" --repo collatz_400k --pairs 2 --no-c)"
ROUND_EXIT=$?
set -e
echo "$ROUND_OUT"
echo "$ROUND_OUT" | grep -q "MEASURED: 1 of 1 benchmark(s)"
echo "$ROUND_OUT" | grep -q "collatz_400k .* code identical, not run"
echo "$ROUND_OUT" | grep -q "REGIME:       COMPILE_ONLY"
if [ "$ROUND_EXIT" -ne 0 ] && [ "$ROUND_EXIT" -ne 2 ]; then
    echo "FAIL: expected a verdict exit code (0 or 2) from the round, got $ROUND_EXIT"
    exit 1
fi
# The store belongs to that base: another base must be refused, not mixed in.
if "$RB" --data-dir "$DATA_DIR/round" --allow-debug-compiler --opt dev round other --compiler "$ROC_BIN" --base-opt speed --repo collatz_400k --pairs 1 --no-c --no-aa >/dev/null 2>&1; then
    echo "FAIL: a round against a different base should not reuse the store"
    exit 1
fi
# Every stored observation carries the four standard errors after its other fields, whoever recorded it.
awk -F'|' 'NF != 36 { bad = 1 } END { exit bad }' "$DATA_DIR/round/observations.log"
awk -F'|' 'NF != 36 { bad = 1 } END { exit bad }' "$DATA_DIR/observations.log"
echo "PASS: round measured candidate vs base locally and pinned its store to the base"

echo "=== 15. A change to one benchmark among many is reported as a targeted win, its mirror as a canary ==="
# A hand-written store: eight benchmarks with identical code, and three candidates whose compile
# times differ from main only by noise, except that codegen on bench_3 is 45% faster for the first
# and 82% slower for the second. A fourth candidate is about 60% faster at codegen on every benchmark.
WINS_DIR="$DATA_DIR/wins"
mkdir -p "$WINS_DIR"
{
    echo "VARIANT|0|main|main|tier2|-|roc|roc|-|-|auto|speed"
    echo "VARIANT|1|one-win|try|tier1|-|e2e|roc|-|-|auto|speed"
    echo "VARIANT|2|one-loss|try|tier1|-|e2e|roc|-|-|auto|speed"
    echo "VARIANT|3|no-change|try|tier1|-|e2e|roc|-|-|auto|speed"
    echo "VARIANT|4|all-win|try|tier1|-|e2e|roc|-|-|auto|speed"
} > "$WINS_DIR/variants.log"
echo "WORKER|0|local|0|all-cloud-sandbox|e2e|-" > "$WINS_DIR/workers.log"
: > "$WINS_DIR/repos.log"
: > "$WINS_DIR/observations.log"
# obs <variant> <repo> <frontend log ratio> <codegen log ratio>, each with a 1% standard error
obs() {
    echo "OBS|1|$1|0|$2|0|$3|$4|0.000000|0.000000|0|hash|0.000000|1|0|0|0|0|0|0|0|100.000|1000|0.000|0|1000|2000|0|0|1000|1000|0|0.010000|0.010000|0.000000|0.000000" >> "$WINS_DIR/observations.log"
}
for p in 0 1 2 3 4 5 6 7; do
    echo "REPO|$p|bench_$p|general|public|1.000|0||benchmarks/none" >> "$WINS_DIR/repos.log"
    noise="0.00$p"
    obs 3 "$p" "$noise" "-0.002"
    obs 4 "$p" "$noise" "-0.9$p"
    if [ "$p" -eq 3 ]; then
        obs 1 "$p" "0.002" "-0.600"
        obs 2 "$p" "-0.001" "0.600"
    else
        obs 1 "$p" "-0.004" "$noise"
        obs 2 "$p" "0.003" "-$noise"
    fi
done
obs 0 0 "0.004" "-0.005"
obs 0 4 "-0.006" "0.004"
obs 0 7 "0.002" "0.003"

set +e
WIN_OUT="$("$RB" --data-dir "$WINS_DIR" pr status 1)"
WIN_EXIT=$?
LOSS_OUT="$("$RB" --data-dir "$WINS_DIR" pr status 2)"
LOSS_EXIT=$?
SAME_OUT="$("$RB" --data-dir "$WINS_DIR" pr status 3)"
ALL_OUT="$("$RB" --data-dir "$WINS_DIR" pr status 4)"
set -e
echo "$WIN_OUT"
echo "$WIN_OUT" | grep -q "^VERDICT: .*  +  TARGETED WIN$"
echo "$WIN_OUT" | grep -q "^  + repo=bench_3  metric=codegen_ct  -"
echo "$WIN_OUT" | grep -q "^CANARY ALERTS: none$"
echo "$WIN_OUT" | grep -q "^  roc-bench repro 1 --repo bench_3$"
# The typical change stays at none: the one benchmark does not move it.
echo "$WIN_OUT" | grep -q "^TYPICAL CHANGE PER METRIC"
echo "$WIN_OUT" | grep -q "^  codegen_ct   [-+ ]0\.[0-9]% "
if [ "$(echo "$WIN_OUT" | grep -c "^  + repo=")" -ne 1 ]; then
    echo "FAIL: exactly one targeted win was expected"
    exit 1
fi
if [ "$WIN_EXIT" -ne 0 ] && [ "$WIN_EXIT" -ne 2 ]; then
    echo "FAIL: a targeted win must not change the exit code to an alert, got $WIN_EXIT"
    exit 1
fi
echo "$LOSS_OUT" | grep -q "^  ! repo=bench_3  metric=codegen_ct  +"
echo "$LOSS_OUT" | grep -q "^TARGETED WINS: none$"
if [ "$LOSS_EXIT" -ne 3 ]; then
    echo "FAIL: expected exit 3 for the canary, got $LOSS_EXIT"
    exit 1
fi
echo "$SAME_OUT" | grep -q "^TARGETED WINS: none$"
echo "$SAME_OUT" | grep -q "^CANARY ALERTS: none$"
# A change every benchmark shares is the typical change: it reads as the measured one
# (log ratios -0.90 to -0.97, so -59% to -62%), and no benchmark stands apart.
echo "$ALL_OUT" | grep -q "^  codegen_ct   -6[0-2]\.[0-9]% "
echo "$ALL_OUT" | grep -q "^TARGETED WINS: none$"
echo "$ALL_OUT" | grep -q "^CANARY ALERTS: none$"
echo "PASS: a one-benchmark win is listed, a one-benchmark loss alerts, noise does neither, and a shared win is the typical change"

echo "=== 16. A verdict covers the instruction sets the store has workers for ==="
# A hand-written store with one arm64 worker: a candidate whose code grew (so its effect on x86
# cannot be inferred) and whose runtime is 10% better on every benchmark.
SCOPE_DIR="$DATA_DIR/scope"
mkdir -p "$SCOPE_DIR"
{
    echo "VARIANT|0|main|main|tier2|-|roc|roc|-|-|auto|speed"
    echo "VARIANT|1|faster|try|tier1|-|e2e|roc|-|-|auto|speed"
} > "$SCOPE_DIR/variants.log"
echo "WORKER|0|local|0|all-cloud-sandbox|e2e|-" > "$SCOPE_DIR/workers.log"
: > "$SCOPE_DIR/repos.log"
: > "$SCOPE_DIR/observations.log"
# run <variant> <repo> <runtime log ratio> <.text log ratio> <same code>
run() {
    echo "OBS|1|$1|0|$2|0|0.001000|0.002000|$3|0.000000|0|hash|$4|$5|0|0|0|0|0|0|0|100.000|1000|50.000|4000|1000|2000|0|0|1000|1000|0|0.010000|0.010000|0.010000|0.000000" >> "$SCOPE_DIR/observations.log"
}
for p in 0 1 2 3 4 5 6 7; do
    echo "REPO|$p|bench_$p|general|public|1.000|0||benchmarks/none" >> "$SCOPE_DIR/repos.log"
    run 1 "$p" "-0.10$p" "0.020000" 0
done
run 0 0 "0.004000" "0.000000" 1
run 0 4 "-0.005000" "0.000000" 1
run 0 7 "0.003000" "0.000000" 1

set +e
ARM_OUT="$("$RB" --data-dir "$SCOPE_DIR" pr status 1)"
ARM_EXIT=$?
set -e
echo "$ARM_OUT"
echo "$ARM_OUT" | grep -q "^REGIME:       BOUNDARY"
echo "$ARM_OUT" | grep -q "^SCOPE:        arm64 only"
echo "$ARM_OUT" | grep -q "^VERDICT:      EXPANSION (P="
echo "$ARM_OUT" | grep -q "^  x86_rt       not measured$"
echo "$ARM_OUT" | grep -q "^  arm64_rt     -9\.[0-9]% "
if [ "$ARM_EXIT" -ne 0 ]; then
    echo "FAIL: expected a verdict (exit 0) from a store with arm64 workers only, got $ARM_EXIT"
    exit 1
fi
# The same measurements in a store that also has an x86 worker wait for it.
echo "WORKER|1|x86-node|1|public-signed|e2e|-" >> "$SCOPE_DIR/workers.log"
set +e
BOTH_OUT="$("$RB" --data-dir "$SCOPE_DIR" pr status 1)"
BOTH_EXIT=$?
set -e
echo "$BOTH_OUT" | grep -q "^SCOPE:        arm64 and x86"
echo "$BOTH_OUT" | grep -q "^VERDICT:      COLLECTING"
if [ "$BOTH_EXIT" -ne 2 ]; then
    echo "FAIL: expected exit 2 while the store's x86 worker has measured nothing, got $BOTH_EXIT"
    exit 1
fi
echo "PASS: an arm64-only store gives an arm64 verdict, and a store with an x86 worker waits for x86"

echo "=== 17. A fleet: jobs are spread over the benchmarks, and \`try --wait\` waits for the verdict ==="
# A second coordinator whose one worker is this script: it takes each job and answers with a
# made-up result (noise of at most 1%, identical code), so nothing is built or run.
FLEET_PORT=$((PORT + 1))
FLEET_URL="http://127.0.0.1:$FLEET_PORT"
FLEET_DIR="$DATA_DIR/fleet"
FLEET_REPOS=12
# Enough jobs for five runs of the candidate on every benchmark, well past the verdict.
FLEET_JOBS=70
mkdir -p "$FLEET_DIR"
"$RB" --data-dir "$FLEET_DIR" --web-dir "$ROOT/web" --roc-bin "$ROC_BIN" \
    coordinator start --host 127.0.0.1 --port "$FLEET_PORT" >"$FLEET_DIR/coord.log" 2>&1 &
FLEET_PID=$!
trap 'kill "$FLEET_PID" 2>/dev/null || true; cleanup' EXIT
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    if curl -sf "$FLEET_URL/api/health" >/dev/null; then break; fi
    sleep 0.2
done
curl -sf -X POST "$FLEET_URL/api/workers/register" --data-binary "WORKER|stand-in|0|all-cloud-sandbox|e2e|-" >/dev/null
p=0
while [ "$p" -lt "$FLEET_REPOS" ]; do
    curl -sf -X POST "$FLEET_URL/api/repos/register" --data-binary "REPO|bench_$p|general|public|1.000|0||benchmarks/none" >/dev/null
    p=$((p + 1))
done

( set +e
  "$RB" --url "$FLEET_URL" --allow-debug-compiler try spread --compiler "$ROC_BIN" --local-only \
      --wait --poll-secs 1 --wait-secs 90 >"$FLEET_DIR/try.out" 2>&1
  echo "$?" >"$FLEET_DIR/try.exit" ) &
TRY_PID=$!
# Let `try` register its variant and report that nothing has run yet.
sleep 2

: >"$FLEET_DIR/candidate_jobs.txt"
i=0
while [ "$i" -lt "$FLEET_JOBS" ]; do
    i=$((i + 1))
    job="$(curl -sf -X POST "$FLEET_URL/api/jobs/poll" --data-binary "POLL|0")"
    case "$job" in
        JOB\|*) ;;
        *) echo "FAIL: the stand-in worker was refused a job: $job"; exit 1 ;;
    esac
    lid="$(echo "$job" | cut -d'|' -f2)"
    x="$(echo "$job" | cut -d'|' -f3)"
    xref="$(echo "$job" | cut -d'|' -f4)"
    repo="$(echo "$job" | cut -d'|' -f5)"
    [ "$x" != "$xref" ] && echo "$repo" >>"$FLEET_DIR/candidate_jobs.txt"
    y="$(echo "$i" | awk '{ printf "%.6f", (($1 * 7919) % 21 - 10) / 1000 }')"
    curl -sf -X POST "$FLEET_URL/api/jobs/submit" --data-binary \
        "RESULT|$lid|$x|$xref|$repo|0|$y|$y|$y|0.000000|0|hash|0.000000|1|-|0|0|0|0|0|0|0|100|1000|50|4000|1000|2000|0|0|1000|1000|0|0.010000|0.010000|0.010000|0.000000" >/dev/null
    sleep 0.1
done
wait "$TRY_PID"
cat "$FLEET_DIR/try.out"

if [ "$(cat "$FLEET_DIR/try.exit")" != "0" ]; then
    echo "FAIL: \`try --wait\` should have waited for a verdict and exited 0, got $(cat "$FLEET_DIR/try.exit")"
    exit 1
fi
grep -q "^waiting \[0s\]: 0 paired observations on 0 of $FLEET_REPOS benchmarks" "$FLEET_DIR/try.out"
grep -q "^VERDICT:      NO-OP (P=" "$FLEET_DIR/try.out"
grep -q "^RUNS:  .* on $FLEET_REPOS of $FLEET_REPOS benchmarks$" "$FLEET_DIR/try.out"
# The worker went on taking jobs after the verdict. Every benchmark was run, and none was
# given more than two runs beyond the least-run one.
COVERED="$(sort -u "$FLEET_DIR/candidate_jobs.txt" | wc -l | tr -d ' ')"
MOST="$(sort "$FLEET_DIR/candidate_jobs.txt" | uniq -c | sort -rn | head -1 | awk '{print $1}')"
LEAST="$(sort "$FLEET_DIR/candidate_jobs.txt" | uniq -c | sort -n | head -1 | awk '{print $1}')"
if [ "$COVERED" -ne "$FLEET_REPOS" ] || [ "$((MOST - LEAST))" -gt 2 ]; then
    echo "FAIL: candidate jobs covered $COVERED of $FLEET_REPOS benchmarks, between $LEAST and $MOST runs each"
    sort "$FLEET_DIR/candidate_jobs.txt" | uniq -c
    exit 1
fi
kill "$FLEET_PID" 2>/dev/null || true
echo "PASS: candidate jobs covered all $FLEET_REPOS benchmarks ($LEAST to $MOST runs each) and \`try --wait\` returned the verdict"

echo ""
echo "ALL END-TO-END TESTS PASSED!"
