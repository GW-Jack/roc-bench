#!/usr/bin/env node
/// Local end-to-end verification of `CoordinatorDOBase` + real `engine.wasm` + real SQLite (`node:sqlite`),
/// plus byte-for-byte parity check against the native `.cache/roc-bench-engine` binary.

import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import cp from "node:child_process";
import { DatabaseSync } from "node:sqlite";
import { fileURLToPath } from "node:url";
import { CoordinatorDOBase } from "./src/coordinator_do.ts";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(__dirname, "..");
const wasmBytes = fs.readFileSync(path.join(__dirname, "src", "engine.wasm"));
const wasmMod = new WebAssembly.Module(wasmBytes);

// Wrap Node's built-in SQLite to match Cloudflare Durable Objects `ctx.storage.sql` API
function createSqlStorage() {
  const db = new DatabaseSync(":memory:");
  return {
    exec(query, ...bindings) {
      if (bindings.length === 0 && query.includes(";") && query.trim().split(";").filter(Boolean).length > 1) {
        db.exec(query);
        return {
          [Symbol.iterator]: function* () {},
          one() { return {}; },
          toArray() { return []; },
        };
      }
      const stmt = db.prepare(query);
      const upper = query.trim().toUpperCase();
      if (upper.startsWith("SELECT") || upper.startsWith("PRAGMA")) {
        const rows = stmt.all(...bindings);
        return {
          [Symbol.iterator]: function* () { yield* rows; },
          one() {
            if (rows.length === 0) throw new Error("Expected 1 row, got 0");
            return rows[0];
          },
          toArray() { return rows; },
        };
      }
      stmt.run(...bindings);
      return {
        [Symbol.iterator]: function* () {},
        one() { return {}; },
        toArray() { return []; },
      };
    },
  };
}

// In-memory R2 bucket stub to verify automated evidence & snapshot backup writes
const r2Store = new Map();
const r2Bucket = {
  async put(key, value) {
    r2Store.set(key, String(value));
  },
  async get(key) {
    if (!r2Store.has(key)) return null;
    return { body: r2Store.get(key), httpEtag: `"${key}"` };
  },
  async delete(keys) {
    for (const key of [keys].flat()) r2Store.delete(key);
  },
};

const pending = [];
const ctx = {
  storage: { sql: createSqlStorage() },
  waitUntil(p) { pending.push(p); },
};
const env = {
  ARCHIVE: r2Bucket,
  ADMIN_TOKEN: "test-secret",
  UPLOAD_TOKEN: "upload-secret",
  DEFAULT_ROC_BIN: "roc",
};

const coord = new CoordinatorDOBase(ctx, env, wasmMod);
const uploadHdr = { authorization: "Bearer upload-secret" };
const adminHdr = { authorization: "Bearer test-secret" };

async function call(method, urlPath, body, headers = {}) {
  const req = new Request(`https://roc-bench.example${urlPath}`, {
    method,
    body: body !== undefined ? body : undefined,
    headers,
  });
  const resp = await coord.fetch(req);
  return {
    status: resp.status,
    text: await resp.text(),
    exitCode: Number(resp.headers.get("x-exit-code") ?? "0"),
  };
}

// 1. Health & Security fail-closed / auth checks
{
  const r = await call("GET", "/api/health");
  assert.equal(r.status, 200);
  assert.equal(r.text.trim(), "OK|roc-bench-coordinator-v1|opt");

  // Unauthenticated writes must be rejected with 401
  assert.equal((await call("POST", "/api/workers/register", "WORKER|anon|0|public-signed||-")).status, 401);
  assert.equal((await call("POST", "/api/repos/register", "REPO|anon|general|public|1.0|0||.")).status, 401);
  assert.equal((await call("POST", "/api/variants/register", "VARIANT|anon|try|tier2|-|u|roc|-|-|auto")).status, 401);

  // Fail-closed when ADMIN_TOKEN and UPLOAD_TOKEN are both unset
  const noTokDo = new CoordinatorDOBase({ storage: { sql: createSqlStorage() }, waitUntil() {} }, { DEFAULT_ROC_BIN: "roc" }, wasmMod);
  const noTokResp = await noTokDo.fetch(new Request("https://roc-bench.example/api/variants/register", { method: "POST", body: "VARIANT|x|try|tier1|-|u|roc|-|-|auto" }));
  assert.equal(noTokResp.status, 401, "missing tokens must fail closed");

  // Caller-supplied artifact: compiler_path and wire injection must be rejected
  assert.equal(
    (await call("POST", "/api/variants/register", "VARIANT|evil|try|tier2|-|u|artifact:arm64-macos:deadbeef:zstd|-|-|auto", uploadHdr)).status,
    400,
  );
  assert.equal(
    (await call("POST", "/api/repos/register", "REPO|evil;;CMD|general|public|1.0|0||.", uploadHdr)).status,
    400,
  );
}

// 2. Register workers (volunteer public-signed + cloud all-cloud-sandbox)
{
  const w0 = await call("POST", "/api/workers/register", "WORKER|volunteer-node|0|public-signed||pub0", uploadHdr);
  assert.equal(w0.text.trim(), "OK|0");
  const w1 = await call("POST", "/api/workers/register", "WORKER|cloud-sandbox|0|all-cloud-sandbox|jack|pub1", uploadHdr);
  assert.equal(w1.text.trim(), "OK|1");
  // Duplicate worker registration must be idempotent
  const w1Dup = await call("POST", "/api/workers/register", "WORKER|cloud-sandbox|0|all-cloud-sandbox|jack|pub1", uploadHdr);
  assert.equal(w1Dup.text.trim(), "OK|1");
  // An x86 worker that never reports: with it in the fleet, a verdict has to answer for x86 too.
  const w2 = await call("POST", "/api/workers/register", "WORKER|x86-node|1|public-signed||pub2", uploadHdr);
  assert.equal(w2.text.trim(), "OK|2");
}

// 3. Register repos (2 public + 1 private)
{
  const r0 = await call("POST", "/api/repos/register", "REPO|collatz_400k|int/branch|public|1.0|1||benchmarks/beat_c/collatz_400k", uploadHdr);
  assert.ok(r0.text.startsWith("OK|0|"));
  // Duplicate repo registration must be idempotent
  const r0Dup = await call("POST", "/api/repos/register", "REPO|collatz_400k|int/branch|public|1.0|1||benchmarks/beat_c/collatz_400k", uploadHdr);
  assert.ok(r0Dup.text.startsWith("OK|0|"));
  const r1 = await call("POST", "/api/repos/register", "REPO|sieve_2m|arr/strided|public|1.0|1||benchmarks/beat_c/sieve_2m", uploadHdr);
  assert.ok(r1.text.startsWith("OK|1|"));
  const r2 = await call("POST", "/api/repos/register", "REPO|binary_trees|adt/arc|private|1.0|1|cloud-sandbox|private", uploadHdr);
  assert.ok(r2.text.startsWith("OK|2|"));
}

// 4. Register Tier-1 monotone win & Stage 2 boundary PR (even if caller requests tier2, forced to tier1!)
{
  const v1 = await call("POST", "/api/variants/register", "VARIANT|monotone-arc-win|try|tier2|-|jack|roc-cand|blake3-1|forged-sig|monotone", uploadHdr);
  assert.equal(v1.text.trim(), "OK|1");
  const logsPre = await call("GET", "/api/export/logs");
  assert.ok(logsPre.text.includes("VARIANT|1|monotone-arc-win|try|tier1|-|jack|roc-cand|blake3-1|-|monotone|speed"), "trust must be forced to tier1 on register");
  const v2 = await call("POST", "/api/variants/register", "VARIANT|boundary-regalloc|try|tier1|-|jack|roc-cand2|blake3-2|-|boundary", uploadHdr);
  assert.equal(v2.text.trim(), "OK|2");
}

// 5. Verify admin auth guard on /api/variants/approve
{
  const unauth = await call("POST", "/api/variants/approve", "APPROVE|1|sig-maint");
  assert.equal(unauth.status, 401);
  const uploadOnly = await call("POST", "/api/variants/approve", "APPROVE|1|sig-maint", uploadHdr);
  assert.equal(uploadOnly.status, 401, "upload token must not be allowed to approve variants");
  const auth = await call("POST", "/api/variants/approve", "APPROVE|1|sig-maint", adminHdr);
  assert.equal(auth.status, 200);
  assert.equal(auth.text.trim(), "OK|approved");
}

// 6. Poll leases & submit calibrated A/A, C anchors, and paired runs
for (let i = 0; i < 3; i++) {
  const poll = await call("POST", "/api/jobs/poll", "POLL|1", uploadHdr);
  assert.ok(poll.text.startsWith("JOB|"), `expected JOB, got ${poll.text}`);
  const jp = poll.text.trim().split("|");
  const lid = jp[1];
  const p = jp[4];
  const sub = await call("POST", "/api/jobs/submit", `RESULT|${lid}|0|0|${p}|1|0.005|-0.005|0.003|0.0|0|hash-aa|0.0|1|sig-aa-${i}`, uploadHdr);
  assert.equal(sub.text.trim(), "OK|recorded");
}
await call("POST", "/api/jobs/submit", "RESULT|0|0|0|0|1|0|0|0.10|0.05|1|hash-c0|0|0|sig-c0", uploadHdr);
await call("POST", "/api/jobs/submit", "RESULT|0|0|0|1|1|0|0|0.25|0.10|1|hash-c1|0|0|sig-c1", uploadHdr);
await call("POST", "/api/jobs/submit", "RESULT|0|0|0|2|1|0|0|1.10|0.50|1|hash-c2|0|0|sig-c2", uploadHdr);

await call("POST", "/api/jobs/submit", "RESULT|0|1|0|0|1|0.02|0.04|-0.16|-0.06|0|hash-m0|-0.02|0|sig-m0", uploadHdr);
await call("POST", "/api/jobs/submit", "RESULT|0|1|0|1|1|0.02|0.035|-0.17|-0.05|0|hash-m1|-0.015|0|sig-m1", uploadHdr);
await call("POST", "/api/jobs/submit", "RESULT|0|1|0|2|1|0.02|0.045|-0.15|-0.07|0|hash-m2|-0.01|0|sig-m2", uploadHdr);

await call("POST", "/api/jobs/submit", "RESULT|0|2|0|0|1|0.00|0.01|-0.09|0.00|0|hash-b0|0.00|0|sig-b0", uploadHdr);
await call("POST", "/api/jobs/submit", "RESULT|0|2|0|1|1|0.00|0.01|-0.10|0.00|0|hash-b1|0.00|0|sig-b1", uploadHdr);
await call("POST", "/api/jobs/submit", "RESULT|0|2|0|2|1|0.00|0.01|-0.08|0.00|0|hash-b2|0.00|0|sig-b2", uploadHdr);

// 6b. Verify Ed25519 worker signature verification on /api/jobs/submit
{
  const kp = await crypto.subtle.generateKey({ name: "Ed25519" }, true, ["sign", "verify"]);
  const rawPub = new Uint8Array(await crypto.subtle.exportKey("raw", kp.publicKey));
  const pubHex = [...rawPub].map((b) => b.toString(16).padStart(2, "0")).join("");
  const regW = await call("POST", "/api/workers/register", `WORKER|signed-worker|0|public-signed||${pubHex}`, uploadHdr);
  assert.equal(regW.status, 200);
  const swid = regW.text.trim().split("|")[1];

  // Unsigned or bad signature must be rejected with 401
  const badSub = await call("POST", "/api/jobs/submit", `RESULT|0|0|0|0|${swid}|0|0|0|0|0|hash-s|0|1|-`, uploadHdr);
  assert.equal(badSub.status, 401, "missing Ed25519 worker signature must be rejected");

  // Valid Ed25519 signature over lid|x|x_ref|p|m|hash must succeed
  const signMsg = `0|0|0|0|${swid}|hash-s`;
  const sigBuf = new Uint8Array(await crypto.subtle.sign("Ed25519", kp.privateKey, new TextEncoder().encode(signMsg)));
  const sigHex = [...sigBuf].map((b) => b.toString(16).padStart(2, "0")).join("");
  const okSub = await call("POST", "/api/jobs/submit", `RESULT|0|0|0|0|${swid}|0|0|0|0|0|hash-s|0|1|${sigHex}`, uploadHdr);
  assert.equal(okSub.status, 200);
  assert.equal(okSub.text.trim(), "OK|recorded");
}

await Promise.all(pending);

// 7. Query Stage 1 MONOTONE (must resolve EXPANSION with exit 0) & Stage 2 BOUNDARY (must guard COLLECTING with exit 2)
{
  const s1 = await call("POST", "/api/query", "CMD|pr-status|1|");
  assert.equal(s1.exitCode, 0, `expected exit 0 for monotone win, got ${s1.exitCode}:\n${s1.text}`);
  assert.ok(s1.text.includes("REGIME:       MONOTONE"));
  assert.ok(s1.text.includes("VERDICT:      EXPANSION"));

  const s2 = await call("POST", "/api/query", "CMD|pr-status|2|");
  assert.equal(s2.exitCode, 2, `expected exit 2 for boundary cross-arch guard, got ${s2.exitCode}:\n${s2.text}`);
  assert.ok(s2.text.includes("REGIME:       BOUNDARY"));
  assert.ok(s2.text.includes("VERDICT:      COLLECTING"));
  assert.ok(s2.text.includes("SCOPE:        arm64 and x86"));
}

// 8. Verify live /snapshot.txt, R2 backup archive, and portable log export (including worker_sig!)
{
  const snap1 = await call("GET", "/snapshot.txt");
  await Promise.all(pending);
  const snap2 = await call("GET", "/snapshot.txt"); // cache hit
  assert.equal(snap1.text, snap2.text);
  assert.ok(snap1.text.includes("FORMAT|roc-bench-snapshot-v1"));
  assert.ok(snap1.text.includes("monotone-arc-win"));

  assert.ok(r2Store.has("backups/evidence.log"), "R2 evidence.log backup missing");
  assert.ok(r2Store.has("backups/snapshot.txt"), "R2 snapshot.txt backup missing");
  assert.ok(r2Store.get("backups/evidence.log").includes("|sig-m2"), "worker_sig not preserved in evidence backup");

  const logs = await call("GET", "/api/export/logs");
  assert.equal(logs.text, r2Store.get("backups/evidence.log"));
}

// 8b. Verify per-target artifact register, resolve (by main / id / name / git_sha), list, and job poll resolution
{
  const unauthMain = await call("POST", "/api/artifacts/register", "ARTIFACT|0|arm64-macos|abcdef0123456789abcdef0123456789|0e3bb199|zstd|72500000|-");
  assert.equal(unauthMain.status, 401, "main artifact publish must require admin token");

  const regMain = await call(
    "POST",
    "/api/artifacts/register",
    "ARTIFACT|0|arm64-macos|abcdef0123456789abcdef0123456789|0e3bb199|zstd|72500000|-",
    { authorization: "Bearer test-secret" },
  );
  assert.equal(regMain.status, 200);
  assert.equal(regMain.text.trim(), "OK|0|arm64-macos|abcdef0123456789abcdef0123456789");

  const resMain = await call("GET", "/api/artifacts/resolve?ref=main&target=arm64-macos");
  assert.equal(resMain.status, 200);
  assert.ok(resMain.text.includes("ARTIFACT|0|main|arm64-macos|abcdef0123456789abcdef0123456789|0e3bb199|zstd|72500000|-|/api/artifacts/arm64-macos/abcdef0123456789abcdef0123456789"));

  const resSha = await call("GET", "/api/artifacts/resolve?ref=0e3bb1&target=arm64-macos");
  assert.equal(resSha.status, 200);
  assert.ok(resSha.text.includes("|0|main|"));

  const ls = await call("GET", "/api/artifacts/list");
  assert.equal(ls.status, 200);
  assert.ok(ls.text.includes("abcdef0123456789abcdef0123456789"));
}

// 8c. Verify pass-audit submit + query + R2 backup
{
  const unauth = await call("POST", "/api/pass-audit/submit", "PASS_AUDIT|4962c6b3|arm64-macos|binary_trees|box_reuse|MEASURED|42|3|1840000|-1.350000|-0.250000|-0.040000|0.020000|arc_consume_dead_boxes(-2)");
  assert.equal(unauth.status, 401);
  const sub = await call(
    "POST",
    "/api/pass-audit/submit",
    "PASS_AUDIT|4962c6b3|arm64-macos|binary_trees|box_reuse|MEASURED|42|3|1840000|-1.350000|-0.250000|-0.040000|0.020000|arc_consume_dead_boxes(-2)\n",
    { authorization: "Bearer test-secret" },
  );
  assert.equal(sub.status, 200);
  assert.equal(sub.text.trim(), "OK|1");
  const list = await call("GET", "/api/pass-audit/list?repo=binary_trees");
  assert.equal(list.status, 200);
  assert.ok(list.text.includes("PASS_AUDIT|4962c6b3|arm64-macos|binary_trees|box_reuse|MEASURED|42|3|1840000|-1.350000"));
}

// 9. Verify swappable milestone updates cached snapshot
{
  const ms = await call(
    "POST",
    "/api/milestone/set",
    "MILESTONE|beat-tuned-c|Beat Tuned C Across the Board|0.90",
    { authorization: "Bearer test-secret" },
  );
  assert.equal(ms.text.trim(), "OK|updated");
  const snap = await call("GET", "/snapshot.txt");
  assert.ok(snap.text.includes("Beat Tuned C Across the Board"));
}

// 9a. Opt levels: a variant keeps the one it was registered with, an unknown one is refused,
// workers are told both sides of a job, and main's is fixed once something is measured against it.
{
  const v = await call("POST", "/api/variants/register", "VARIANT|native-try|try|tier1|-|jack|roc-cand3|blake3-3|-|auto|native", uploadHdr);
  assert.ok(v.text.startsWith("OK|"));
  const bad = await call("POST", "/api/variants/register", "VARIANT|bad|try|tier1|-|jack|roc|b|-|auto|fastest", uploadHdr);
  assert.equal(bad.status, 400);
  const logs = await call("GET", "/api/export/logs");
  assert.ok(logs.text.split("\n").some((l) => l.startsWith("VARIANT|") && l.includes("|native-try|") && l.endsWith("|native")));
  assert.ok(logs.text.split("\n").some((l) => l.startsWith("VARIANT|0|main|") && l.endsWith("|speed")));
  const poll = await call("POST", "/api/jobs/poll", "POLL|1", uploadHdr);
  assert.ok(poll.text.startsWith("JOB|"), `expected JOB, got ${poll.text}`);
  const job = poll.text.trim().split("|");
  assert.equal(job.length, 16, `a JOB carries the opt level of both compilers: ${poll.text}`);
  assert.ok(["speed", "native"].includes(job[14]) && ["speed", "native"].includes(job[15]));
  const fixed = await call(
    "POST",
    "/api/artifacts/register",
    "ARTIFACT|0|arm64-macos|abcdef0123456789abcdef0123456789|0e3bb199|zstd|72500000|-|native",
    adminHdr,
  );
  assert.equal(fixed.status, 409, "main's opt level must not change once observations exist");
}

// 9a2. A variant with published binaries is measured only where one of them runs. Main is
// published for arm64-macos alone here, so an x86_64-linux worker gets no job, and gets one
// once main is published for its target.
{
  const reg = await call("POST", "/api/workers/register", "WORKER|linux-x64|1|all-cloud-sandbox|jack|-", uploadHdr);
  const wid = reg.text.trim().split("|")[1];
  const none = await call("POST", "/api/jobs/poll", `POLL|${wid}`, uploadHdr);
  assert.equal(none.text.trim(), "IDLE|no_binary_of_main_for_this_worker");
  const pub = await call(
    "POST",
    "/api/artifacts/register",
    "ARTIFACT|0|x86_64-linux|1111111111111111aaaaaaaaaaaaaaaa|0e3bb199|zstd|72500000|-",
    adminHdr,
  );
  assert.equal(pub.status, 200);
  const some = await call("POST", "/api/jobs/poll", `POLL|${wid}`, uploadHdr);
  assert.ok(some.text.startsWith("JOB|"), `expected JOB, got ${some.text}`);
  assert.ok(some.text.includes("|artifact:x86_64-linux:1111111111111111aaaaaaaaaaaaaaaa:zstd|"));
}

// 9b. A worker's standard errors over its pairs are stored, exported, and handed to the engine
{
  const tail = "|0.011000|0.022000|0.033000|0.044000";
  const zeros = Array(18).fill("0").join("|");
  const sub = await call("POST", "/api/jobs/submit", `RESULT|0|2|0|0|1|0.00|0.01|-0.09|0.00|0|hash-se|0.00|0|sig-se|${zeros}${tail}`, uploadHdr);
  assert.equal(sub.text.trim(), "OK|recorded");
  const forEngine = coord["serializeForEngine"]("gaps", "", "").split("\n").filter((l) => l.startsWith("OBS|"));
  assert.ok(forEngine[forEngine.length - 1].endsWith(tail), `engine OBS line lacks the standard errors: ${forEngine[forEngine.length - 1]}`);
  assert.ok(forEngine[0].endsWith("|0.000000|0.000000|0.000000|0.000000"), "a result without standard errors must read as zeros");
  const logs = await call("GET", "/api/export/logs");
  const exported = logs.text.split("\n").find((l) => l.includes("|sig-se|"));
  assert.ok(exported && exported.endsWith(tail), `exported OBS line lacks the standard errors: ${exported}`);
}

// 10. Byte-for-byte parity check against native `.cache/roc-bench-engine`
const nativeBin = path.join(rootDir, ".cache", "roc-bench-engine");
if (fs.existsSync(nativeBin)) {
  const gapsWasm = await call("POST", "/api/query", "CMD|gaps||");
  // Build identical stream for native binary
  const payload = coord["serializeForEngine"]("gaps", "", "");
  const packed = payload.split("\n").map((l) => l.trim()).filter((l) => l && l !== "END").join(";;") + "\n";
  const nativeRaw = cp.execFileSync(nativeBin, { input: packed, encoding: "utf8" });
  const nativeClean = nativeRaw
    .split("\n")
    .filter((l) => l !== "__ACK__" && !l.startsWith("__EXIT__:"))
    .join("\n");
  assert.equal(gapsWasm.text, nativeClean, "Native vs WASM gaps output mismatch!");
  console.log("PASS: Exact byte-for-byte native === WASM parity verified on CoordinatorDO `gaps`!");
}

// 11. Reset. It needs the admin token, only counts unless confirmed, clears what was registered
// and measured, and keeps main and its binaries unless told to unpublish main too.
{
  const admin = { authorization: "Bearer test-secret" };
  const linesOf = async (tag) => (await call("GET", "/api/export/logs")).text.split("\n").filter((l) => l.startsWith(`${tag}|`));

  // A candidate with two binaries: one of its own, and one that is also main's.
  const reg = await call("POST", "/api/variants/register", "VARIANT|doomed|try|tier1|-|jack|roc|b3|-|auto|speed", uploadHdr);
  const vid = reg.text.trim().split("|")[1];
  const own = "2222222222222222bbbbbbbbbbbbbbbb";
  const mains = "abcdef0123456789abcdef0123456789";
  assert.equal((await call("POST", "/api/artifacts/register", `ARTIFACT|${vid}|arm64-linux|${own}|sha|zstd|1|-`, admin)).status, 200);
  assert.equal((await call("POST", "/api/artifacts/register", `ARTIFACT|${vid}|arm64-macos|${mains}|sha|zstd|1|-`, admin)).status, 200);
  r2Store.set(`artifacts/try/arm64-linux/${own}`, "binary");
  r2Store.set(`artifacts/keep/arm64-macos/${mains}`, "binary");

  assert.equal((await call("POST", "/api/admin/reset", "RESET|confirm")).status, 401);
  const before = (await call("GET", "/api/export/logs")).text;
  const dry = await call("POST", "/api/admin/reset", "RESET|dry-run", admin);
  assert.ok(/^WOULD_RESET\|variants=[1-9]\d*\|binaries=[1-9]\d*\|repos=[1-9]\d*\|workers=[1-9]\d*\|observations=[1-9]\d*\|main=kept$/.test(dry.text.trim()), dry.text);
  assert.equal((await call("GET", "/api/export/logs")).text, before, "a dry run must change nothing");

  const done = await call("POST", "/api/admin/reset", "RESET|confirm", admin);
  assert.equal(done.text.trim(), dry.text.trim().replace("WOULD_RESET", "OK|reset"));
  for (const tag of ["REPO", "WORKER", "OBS"]) assert.equal((await linesOf(tag)).length, 0, `${tag} records survived a reset`);
  const variants = await linesOf("VARIANT");
  assert.equal(variants.length, 1);
  assert.ok(variants[0].startsWith("VARIANT|0|main|") && !variants[0].includes("|-|-|auto|"), "main keeps its published binary");
  assert.ok(!r2Store.has(`artifacts/try/arm64-linux/${own}`), "a removed variant's binary must leave R2");
  assert.ok(r2Store.has(`artifacts/keep/arm64-macos/${mains}`), "a binary main also published must stay");
  assert.ok([...r2Store.keys()].some((k) => k.startsWith("backups/pre-reset-")), "the store is backed up before it is cleared");
  assert.equal((await call("GET", "/api/artifacts/resolve?ref=main&target=arm64-macos")).status, 200);
  assert.equal((await call("POST", "/api/variants/register", "VARIANT|next|try|tier1|-|jack|roc|b3|-|auto|speed", uploadHdr)).text.trim(), "OK|1");

  const all = await call("POST", "/api/admin/reset", "RESET|confirm|main", admin);
  assert.ok(all.text.trim().endsWith("|main=unpublished"), all.text);
  assert.ok(!r2Store.has(`artifacts/keep/arm64-macos/${mains}`), "unpublishing main removes its binary from R2");
  assert.equal((await call("GET", "/api/artifacts/resolve?ref=main&target=arm64-macos")).status, 404);
  assert.ok((await linesOf("VARIANT"))[0].endsWith("|-|-|auto|speed"), "main is unpublished and back at the default opt level");
  // Nothing is measured against main now, so its opt level can be stated again.
  const restated = await call("POST", "/api/artifacts/register", `ARTIFACT|0|arm64-macos|${mains}|sha|zstd|1|-|native`, admin);
  assert.equal(restated.status, 200);
  assert.ok((await linesOf("VARIANT"))[0].endsWith("|native"));

  // A coordinator with no admin token configured has nobody to ask, and refuses.
  const open = new CoordinatorDOBase({ storage: { sql: createSqlStorage() }, waitUntil() {} }, { DEFAULT_ROC_BIN: "roc" }, wasmMod);
  const refused = await open.fetch(new Request("https://roc-bench.example/api/admin/reset", { method: "POST", body: "RESET|confirm" }));
  assert.equal(refused.status, 403);
}

console.log("ALL CLOUDFLARE WORKER COORDINATOR TESTS PASSED!");
