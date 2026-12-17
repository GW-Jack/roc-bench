/// Single-writer Durable Object Coordinator backed by embedded SQLite + pure-Roc `engine.wasm`.
/// Implements 100% of the bespoke zero-JSON pipe-delimited wire protocol in `src/coordinator.zig`,
/// plus snapshot caching and optional Cloudflare R2 backup archival.

import { runWasmEngine, type EngineResult } from "./engine.ts";

export interface CoordinatorEnv {
  COORDINATOR: DurableObjectNamespace;
  ASSETS?: Fetcher;
  ARCHIVE?: R2Bucket;
  ADMIN_TOKEN?: string;
  UPLOAD_TOKEN?: string;
  DEFAULT_ROC_BIN?: string;
  DEV_NO_AUTH?: string;
}

const ALLOWED_TARGETS = new Set(["arm64-macos", "x86_64-macos", "x86_64-linux", "arm64-linux"]);

function isSafeWireField(s: string): boolean {
  return !/[|\n\r\0]/.test(s) && !s.includes(";;");
}

function escapeSqlLike(s: string): string {
  return s.replace(/[\\%_]/g, (ch) => `\\${ch}`);
}

function escapeJsTemplateLiteral(s: string): string {
  return s.replace(/\\/g, "\\\\").replace(/`/g, "\\`").replace(/\$\{/g, "\\${");
}

function hexToBytes(hex: string): Uint8Array | null {
  if (hex.length % 2 !== 0 || !/^[0-9a-fA-F]+$/.test(hex)) return null;
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = Number.parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  }
  return out;
}

async function timingSafeEqualStr(a: string, b: string): Promise<boolean> {
  const enc = new TextEncoder();
  const [ha, hb] = await Promise.all([
    crypto.subtle.digest("SHA-256", enc.encode(a)),
    crypto.subtle.digest("SHA-256", enc.encode(b)),
  ]);
  const ba = new Uint8Array(ha);
  const bb = new Uint8Array(hb);
  let diff = 0;
  for (let i = 0; i < ba.length; i++) diff |= ba[i] ^ bb[i];
  return diff === 0;
}

async function verifyEd25519Hex(pubkeyHex: string, msg: string, sigHex: string): Promise<boolean> {
  if (pubkeyHex.length !== 64 || sigHex.length !== 128) return false;
  const pkBytes = hexToBytes(pubkeyHex);
  const sigBytes = hexToBytes(sigHex);
  if (!pkBytes || !sigBytes) return false;
  try {
    const key = await crypto.subtle.importKey("raw", pkBytes, { name: "Ed25519" }, false, ["verify"]);
    return await crypto.subtle.verify("Ed25519", key, sigBytes, new TextEncoder().encode(msg));
  } catch {
    return false;
  }
}

interface ArtifactRow {
  variant_id: number;
  target: string;
  blake3: string;
  git_sha: string;
  encoding: string;
  compressed_bytes: number;
  maintainer_sig: string;
  created_at: number;
}

interface PassAuditRow {
  git_sha: string;
  target: string;
  repo: string;
  pass_name: string;
  status: string;
  visited: number;
  changed: number;
  wall_ns: number;
  delta_rt: number;
  delta_rss: number;
  delta_text: number;
  delta_ct: number;
  enables: string;
  ts: number;
}

interface VariantRow {
  id: number;
  name: string;
  kind: string;
  trust: string;
  parents: string;
  author: string;
  compiler_path: string;
  binary_blake3: string;
  maintainer_sig: string;
  scope: string;
  // The `roc build --opt` level this variant builds benchmarks with. A variant is a compiler
  // binary at one opt level.
  opt: string;
}

const OPT_LEVELS = ["speed", "size", "native", "dev"];
// Rows written before variants carried an opt level were all measured at speed.
const DEFAULT_OPT = "speed";

interface RepoRow {
  id: number;
  name: string;
  archetype: string;
  vis: string;
  cost: number;
  has_c: number;
  owner_worker: string;
  source_path: string;
}

interface WorkerRow {
  id: number;
  name: string;
  arch: number;
  trust: string;
  owner: string;
  pubkey_hex: string;
}

interface ObsRow {
  ts: number;
  x: number;
  x_ref: number;
  p: number;
  m: number;
  y_fe: number;
  y_cg: number;
  y_rt: number;
  y_rss: number;
  is_c_ref: number;
  stdout_blake3: string;
  y_text: number;
  same_code: number;
  worker_sig: string;
  y_bin_size: number;
  y_compile_rss: number;
  y_allocs: number;
  y_alloc_bytes: number;
  y_insns: number;
  y_cycles: number;
  y_branch_misses: number;
  base_ct_ms: number;
  base_compile_rss_kb: number;
  base_rt_ms: number;
  base_rss_kb: number;
  base_text_bytes: number;
  base_bin_bytes: number;
  base_allocs: number;
  base_alloc_bytes: number;
  base_insns: number;
  base_cycles: number;
  base_branch_misses: number;
  // Standard error of each y over the job's pairs; 0 when the worker did not say.
  se_fe: number;
  se_cg: number;
  se_rt: number;
  se_rss: number;
}

interface LeaseRow {
  lease_id: number;
  x: number;
  p: number;
  m: number;
}

interface EventRow {
  ts: number;
  kind: string;
  msg: string;
}

function nowSec(): number {
  return Math.floor(Date.now() / 1000);
}

function parseIntOr(s: string | undefined, fallback: number): number {
  if (!s) return fallback;
  const v = Number.parseInt(s.trim(), 10);
  return Number.isFinite(v) ? v : fallback;
}

function parseFloatOr(s: string | undefined, fallback: number): number {
  if (!s) return fallback;
  const v = Number.parseFloat(s.trim());
  return Number.isFinite(v) ? v : fallback;
}

function targetForArch(arch: number): string {
  if (arch === 0) return "arm64-macos";
  if (arch === 1) return "x86_64-linux";
  if (arch === 2) return "arm64-linux";
  if (arch === 3) return "x86_64-macos";
  return "arm64-macos";
}

function textResp(
  body: string,
  status = 200,
  contentType = "text/plain; charset=utf-8",
  exitCode?: number,
): Response {
  const headers: Record<string, string> = {
    "content-type": contentType,
    "cache-control": "no-cache",
  };
  if (exitCode !== undefined) {
    headers["x-exit-code"] = String(exitCode);
  }
  return new Response(body, { status, headers });
}

export class CoordinatorDOBase {
  private readonly sql: SqlStorage;
  private readonly ctx: DurableObjectState;
  private readonly env: CoordinatorEnv;
  private readonly wasmModule: WebAssembly.Module;
  private initialized = false;
  private cachedSnapshotVersion = -1;
  private cachedSnapshotText = "";
  private stateVersion = 0;

  constructor(ctx: DurableObjectState, env: CoordinatorEnv, wasmModule: WebAssembly.Module) {
    this.ctx = ctx;
    this.env = env;
    this.sql = ctx.storage.sql;
    this.wasmModule = wasmModule;
  }

  private ensureSchema(): void {
    if (this.initialized) return;

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS milestone (
        singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
        id TEXT NOT NULL,
        title TEXT NOT NULL,
        target_ratio REAL NOT NULL
      );
      CREATE TABLE IF NOT EXISTS variants (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        kind TEXT NOT NULL,
        trust TEXT NOT NULL,
        parents TEXT NOT NULL,
        author TEXT NOT NULL,
        compiler_path TEXT NOT NULL,
        binary_blake3 TEXT NOT NULL,
        maintainer_sig TEXT NOT NULL,
        scope TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS repos (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        archetype TEXT NOT NULL,
        vis TEXT NOT NULL,
        cost REAL NOT NULL,
        has_c INTEGER NOT NULL,
        owner_worker TEXT NOT NULL,
        source_path TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS workers (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        arch INTEGER NOT NULL,
        trust TEXT NOT NULL,
        owner TEXT NOT NULL,
        pubkey_hex TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS observations (
        obs_id INTEGER PRIMARY KEY AUTOINCREMENT,
        ts INTEGER NOT NULL,
        x INTEGER NOT NULL,
        x_ref INTEGER NOT NULL,
        p INTEGER NOT NULL,
        m INTEGER NOT NULL,
        y_fe REAL NOT NULL,
        y_cg REAL NOT NULL,
        y_rt REAL NOT NULL,
        y_rss REAL NOT NULL,
        is_c_ref INTEGER NOT NULL,
        stdout_blake3 TEXT NOT NULL,
        y_text REAL NOT NULL,
        same_code INTEGER NOT NULL,
        worker_sig TEXT NOT NULL DEFAULT '-',
        y_bin_size REAL NOT NULL DEFAULT 0.0,
        y_compile_rss REAL NOT NULL DEFAULT 0.0,
        y_allocs REAL NOT NULL DEFAULT 0.0,
        y_alloc_bytes REAL NOT NULL DEFAULT 0.0,
        y_insns REAL NOT NULL DEFAULT 0.0,
        y_cycles REAL NOT NULL DEFAULT 0.0,
        y_branch_misses REAL NOT NULL DEFAULT 0.0,
        base_ct_ms REAL NOT NULL DEFAULT 0.0,
        base_compile_rss_kb INTEGER NOT NULL DEFAULT 0,
        base_rt_ms REAL NOT NULL DEFAULT 0.0,
        base_rss_kb INTEGER NOT NULL DEFAULT 0,
        base_text_bytes INTEGER NOT NULL DEFAULT 0,
        base_bin_bytes INTEGER NOT NULL DEFAULT 0,
        base_allocs INTEGER NOT NULL DEFAULT 0,
        base_alloc_bytes INTEGER NOT NULL DEFAULT 0,
        base_insns INTEGER NOT NULL DEFAULT 0,
        base_cycles INTEGER NOT NULL DEFAULT 0,
        base_branch_misses INTEGER NOT NULL DEFAULT 0
      );
      CREATE TABLE IF NOT EXISTS leases (
        lease_id INTEGER PRIMARY KEY AUTOINCREMENT,
        x INTEGER NOT NULL,
        x_ref INTEGER NOT NULL,
        p INTEGER NOT NULL,
        m INTEGER NOT NULL,
        is_aa INTEGER NOT NULL,
        is_c_ref INTEGER NOT NULL,
        expires_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS events (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        ts INTEGER NOT NULL,
        kind TEXT NOT NULL,
        msg TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS variant_artifacts (
        variant_id INTEGER NOT NULL,
        target TEXT NOT NULL,
        blake3 TEXT NOT NULL,
        git_sha TEXT NOT NULL DEFAULT '-',
        encoding TEXT NOT NULL DEFAULT 'zstd',
        compressed_bytes INTEGER NOT NULL DEFAULT 0,
        maintainer_sig TEXT NOT NULL DEFAULT '-',
        created_at INTEGER NOT NULL,
        PRIMARY KEY (variant_id, target)
      );
      CREATE TABLE IF NOT EXISTS pass_audits (
        git_sha TEXT NOT NULL,
        target TEXT NOT NULL,
        repo TEXT NOT NULL,
        pass_name TEXT NOT NULL,
        status TEXT NOT NULL,
        visited INTEGER NOT NULL,
        changed INTEGER NOT NULL,
        wall_ns INTEGER NOT NULL,
        delta_rt REAL NOT NULL,
        delta_rss REAL NOT NULL,
        delta_text REAL NOT NULL,
        delta_ct REAL NOT NULL,
        enables TEXT NOT NULL DEFAULT '-',
        ts INTEGER NOT NULL,
        PRIMARY KEY (git_sha, target, repo, pass_name)
      );
    `);

    // Safe online column migrations for existing Durable Object SQLite tables
    const extraObsCols: Array<[string, string]> = [
      ["y_bin_size", "REAL NOT NULL DEFAULT 0.0"],
      ["y_compile_rss", "REAL NOT NULL DEFAULT 0.0"],
      ["y_allocs", "REAL NOT NULL DEFAULT 0.0"],
      ["y_alloc_bytes", "REAL NOT NULL DEFAULT 0.0"],
      ["y_insns", "REAL NOT NULL DEFAULT 0.0"],
      ["y_cycles", "REAL NOT NULL DEFAULT 0.0"],
      ["y_branch_misses", "REAL NOT NULL DEFAULT 0.0"],
      ["base_ct_ms", "REAL NOT NULL DEFAULT 0.0"],
      ["base_compile_rss_kb", "INTEGER NOT NULL DEFAULT 0"],
      ["base_rt_ms", "REAL NOT NULL DEFAULT 0.0"],
      ["base_rss_kb", "INTEGER NOT NULL DEFAULT 0"],
      ["base_text_bytes", "INTEGER NOT NULL DEFAULT 0"],
      ["base_bin_bytes", "INTEGER NOT NULL DEFAULT 0"],
      ["base_allocs", "INTEGER NOT NULL DEFAULT 0"],
      ["base_alloc_bytes", "INTEGER NOT NULL DEFAULT 0"],
      ["base_insns", "INTEGER NOT NULL DEFAULT 0"],
      ["base_cycles", "INTEGER NOT NULL DEFAULT 0"],
      ["base_branch_misses", "INTEGER NOT NULL DEFAULT 0"],
      ["se_fe", "REAL NOT NULL DEFAULT 0.0"],
      ["se_cg", "REAL NOT NULL DEFAULT 0.0"],
      ["se_rt", "REAL NOT NULL DEFAULT 0.0"],
      ["se_rss", "REAL NOT NULL DEFAULT 0.0"],
    ];
    const variantCols = new Set(
      [...this.sql.exec<{ name: string }>("PRAGMA table_info(variants)")].map((c) => c.name),
    );
    if (!variantCols.has("opt")) {
      this.sql.exec(`ALTER TABLE variants ADD COLUMN opt TEXT NOT NULL DEFAULT '${DEFAULT_OPT}'`);
    }
    const existingCols = new Set(
      [...this.sql.exec<{ name: string }>("PRAGMA table_info(observations)")].map((c) => c.name),
    );
    for (const [col, decl] of extraObsCols) {
      if (!existingCols.has(col)) {
        this.sql.exec(`ALTER TABLE observations ADD COLUMN ${col} ${decl}`);
      }
    }

    const msCount = this.sql.exec("SELECT COUNT(*) AS c FROM milestone").one();
    if (Number(msCount.c) === 0) {
      this.sql.exec(
        "INSERT INTO milestone (singleton, id, title, target_ratio) VALUES (1, ?, ?, ?)",
        "beat-idiomatic-c",
        "Beat Idiomatic C Across the Board",
        1.0,
      );
    }

    const varCount = this.sql.exec("SELECT COUNT(*) AS c FROM variants").one();
    if (Number(varCount.c) === 0) {
      this.sql.exec(
        `INSERT INTO variants (id, name, kind, trust, parents, author, compiler_path, binary_blake3, maintainer_sig, scope)
         VALUES (0, 'main', 'main', 'tier2', '-', 'roc', ?, '-', '-', 'auto')`,
        this.env.DEFAULT_ROC_BIN ?? "roc",
      );
    }

    this.initialized = true;
  }

  private bumpVersion(): void {
    this.stateVersion += 1;
  }

  private async isAuthorizedAdmin(req: Request): Promise<boolean> {
    const token = this.env.ADMIN_TOKEN ?? "";
    if (token.length === 0) return this.env.DEV_NO_AUTH === "1";
    const auth = req.headers.get("authorization") ?? "";
    return timingSafeEqualStr(auth, `Bearer ${token}`);
  }

  private async isAuthorizedUploader(req: Request): Promise<boolean> {
    if (await this.isAuthorizedAdmin(req)) return true;
    const uploadToken = this.env.UPLOAD_TOKEN ?? "";
    const adminToken = this.env.ADMIN_TOKEN ?? "";
    if (uploadToken.length === 0 && adminToken.length === 0) {
      return this.env.DEV_NO_AUTH === "1";
    }
    const auth = req.headers.get("authorization") ?? "";
    if (uploadToken.length > 0 && (await timingSafeEqualStr(auth, `Bearer ${uploadToken}`))) {
      return true;
    }
    return false;
  }

  private promoteArtifactsInR2(variantId: number): void {
    const bucket = this.env.ARCHIVE;
    if (!bucket) return;
    const rows = [...this.sql.exec<ArtifactRow>("SELECT * FROM variant_artifacts WHERE variant_id = ?", variantId)];
    if (rows.length === 0) return;
    const task = Promise.all(
      rows.map(async (row) => {
        const keepKey = `artifacts/keep/${row.target}/${row.blake3}`;
        const existing = await bucket.head(keepKey);
        if (existing) return;
        const tryKey = `artifacts/try/${row.target}/${row.blake3}`;
        const src = await bucket.get(tryKey);
        if (!src) return;
        const meta = { ...(src.customMetadata ?? {}), tier: "keep", blake3: row.blake3, target: row.target };
        await bucket.put(keepKey, src.body, {
          httpMetadata: src.httpMetadata,
          customMetadata: meta,
        });
      }),
    ).catch((err) => {
      console.error("R2 artifact promotion failed:", err);
    });
    if (typeof this.ctx.waitUntil === "function") {
      this.ctx.waitUntil(task);
    }
  }

  private addEvent(kind: string, msg: string): void {
    this.sql.exec("INSERT INTO events (ts, kind, msg) VALUES (?, ?, ?)", nowSec(), kind, msg);
  }

  private pruneExpiredLeases(): void {
    this.sql.exec("DELETE FROM leases WHERE expires_at <= ?", nowSec());
  }

  private serializeForEngine(cmd: string, arg1: string, arg2: string, extraRecords: string[] = []): string {
    this.pruneExpiredLeases();
    const out: string[] = [];
    out.push(`CMD|${cmd}|${arg1}|${arg2}`);
    out.push(...extraRecords);

    const ms = this.sql.exec("SELECT id, title, target_ratio FROM milestone WHERE singleton = 1").one();
    out.push(`MILESTONE|${ms.id}|${ms.title}|${Number(ms.target_ratio).toFixed(3)}`);

    for (const v of this.sql.exec<VariantRow>("SELECT * FROM variants ORDER BY id ASC")) {
      out.push(`VARIANT|${v.id}|${v.name}|${v.kind}|${v.trust}|${v.parents}|${v.author}|${v.scope}`);
    }
    for (const r of this.sql.exec<RepoRow>("SELECT * FROM repos ORDER BY id ASC")) {
      out.push(`REPO|${r.id}|${r.name}|${r.archetype}|${r.vis}|${Number(r.cost).toFixed(3)}|${r.has_c}|${r.owner_worker}`);
    }
    for (const w of this.sql.exec<WorkerRow>("SELECT * FROM workers ORDER BY id ASC")) {
      out.push(`WORKER|${w.id}|${w.name}|${w.arch}|${w.trust}|${w.owner}`);
    }
    for (const l of this.sql.exec<LeaseRow>("SELECT lease_id, x, p, m FROM leases ORDER BY lease_id ASC")) {
      out.push(`LEASE|${l.x}|${l.p}|${l.m}`);
    }
    for (const o of this.sql.exec<ObsRow>("SELECT * FROM observations ORDER BY obs_id ASC")) {
      out.push(
        `OBS|${o.x}|${o.x_ref}|${o.p}|${o.m}|${Number(o.y_fe).toFixed(6)}|${Number(o.y_cg).toFixed(6)}|${Number(o.y_rt).toFixed(6)}|${Number(o.y_rss).toFixed(6)}|${o.is_c_ref}|${Number(o.y_text).toFixed(6)}|${o.same_code}|${Number(o.y_bin_size ?? 0).toFixed(6)}|${Number(o.y_compile_rss ?? 0).toFixed(6)}|${Number(o.y_allocs ?? 0).toFixed(6)}|${Number(o.y_alloc_bytes ?? 0).toFixed(6)}|${Number(o.y_insns ?? 0).toFixed(6)}|${Number(o.y_cycles ?? 0).toFixed(6)}|${Number(o.se_fe ?? 0).toFixed(6)}|${Number(o.se_cg ?? 0).toFixed(6)}|${Number(o.se_rt ?? 0).toFixed(6)}|${Number(o.se_rss ?? 0).toFixed(6)}`,
      );
    }
    const recentEvents = [...this.sql.exec<EventRow>("SELECT ts, kind, msg FROM events ORDER BY id DESC LIMIT 12")].reverse();
    for (const e of recentEvents) {
      out.push(`EVENT|${e.ts}|${e.kind}|${e.msg}`);
    }
    out.push("END");
    return `${out.join("\n")}\n`;
  }

  private runEngine(cmd: string, arg1 = "", arg2 = "", extraRecords: string[] = []): EngineResult {
    const payload = this.serializeForEngine(cmd, arg1, arg2, extraRecords);
    return runWasmEngine(this.wasmModule, payload);
  }

  // The variants a worker on `target` cannot obtain the compiler of. A variant with published
  // binaries is run from them and from nothing else, so that every machine measures the same
  // compiler; one published for other targets only cannot be measured on this one. A variant
  // with no published binary is a path on its author's own machine.
  private unobtainableRecords(target: string): string[] {
    const rows = this.sql.exec<{ variant_id: number }>(
      `SELECT DISTINCT variant_id FROM variant_artifacts
       WHERE variant_id NOT IN (SELECT variant_id FROM variant_artifacts WHERE target = ?)
       ORDER BY variant_id ASC`,
      target,
    );
    return [...rows].map((r) => `UNOBTAINABLE|${r.variant_id}`);
  }

  private getCachedSnapshot(): string {
    if (this.cachedSnapshotVersion !== this.stateVersion) {
      const er = this.runEngine("export-snapshot");
      this.cachedSnapshotText = er.output;
      this.cachedSnapshotVersion = this.stateVersion;
    }
    return this.cachedSnapshotText;
  }

  private exportPortableLogs(): string {
    const lines: string[] = [];
    const ms = this.sql.exec("SELECT id, title, target_ratio FROM milestone WHERE singleton = 1").one();
    lines.push(`MILESTONE|${ms.id}|${ms.title}|${Number(ms.target_ratio).toFixed(3)}`);
    for (const v of this.sql.exec<VariantRow>("SELECT * FROM variants ORDER BY id ASC")) {
      lines.push(
        `VARIANT|${v.id}|${v.name}|${v.kind}|${v.trust}|${v.parents}|${v.author}|${v.compiler_path}|${v.binary_blake3}|${v.maintainer_sig}|${v.scope}|${v.opt}`,
      );
    }
    for (const r of this.sql.exec<RepoRow>("SELECT * FROM repos ORDER BY id ASC")) {
      lines.push(
        `REPO|${r.id}|${r.name}|${r.archetype}|${r.vis}|${Number(r.cost).toFixed(3)}|${r.has_c}|${r.owner_worker}|${r.source_path}`,
      );
    }
    for (const w of this.sql.exec<WorkerRow>("SELECT * FROM workers ORDER BY id ASC")) {
      lines.push(`WORKER|${w.id}|${w.name}|${w.arch}|${w.trust}|${w.owner}|${w.pubkey_hex}`);
    }
    for (const o of this.sql.exec<ObsRow>("SELECT * FROM observations ORDER BY obs_id ASC")) {
      lines.push(
        `OBS|${o.ts}|${o.x}|${o.x_ref}|${o.p}|${o.m}|${Number(o.y_fe).toFixed(6)}|${Number(o.y_cg).toFixed(6)}|${Number(o.y_rt).toFixed(6)}|${Number(o.y_rss).toFixed(6)}|${o.is_c_ref}|${o.stdout_blake3}|${Number(o.y_text).toFixed(6)}|${o.same_code}|${o.worker_sig}|${Number(o.y_bin_size ?? 0).toFixed(6)}|${Number(o.y_compile_rss ?? 0).toFixed(6)}|${Number(o.y_allocs ?? 0).toFixed(6)}|${Number(o.y_alloc_bytes ?? 0).toFixed(6)}|${Number(o.y_insns ?? 0).toFixed(6)}|${Number(o.y_cycles ?? 0).toFixed(6)}|${Number(o.y_branch_misses ?? 0).toFixed(6)}|${Number(o.base_ct_ms ?? 0).toFixed(3)}|${o.base_compile_rss_kb ?? 0}|${Number(o.base_rt_ms ?? 0).toFixed(3)}|${o.base_rss_kb ?? 0}|${o.base_text_bytes ?? 0}|${o.base_bin_bytes ?? 0}|${o.base_allocs ?? 0}|${o.base_alloc_bytes ?? 0}|${o.base_insns ?? 0}|${o.base_cycles ?? 0}|${o.base_branch_misses ?? 0}|${Number(o.se_fe ?? 0).toFixed(6)}|${Number(o.se_cg ?? 0).toFixed(6)}|${Number(o.se_rt ?? 0).toFixed(6)}|${Number(o.se_rss ?? 0).toFixed(6)}`,
      );
    }
    for (const e of this.sql.exec<EventRow>("SELECT ts, kind, msg FROM events ORDER BY id ASC")) {
      lines.push(`EVENT|${e.ts}|${e.kind}|${e.msg}`);
    }
    return `${lines.join("\n")}\n`;
  }

  private exportPassAudits(): string {
    const lines: string[] = [];
    for (const r of this.sql.exec<PassAuditRow>(
      "SELECT * FROM pass_audits ORDER BY ts DESC, repo ASC, pass_name ASC",
    )) {
      lines.push(
        `PASS_AUDIT|${r.git_sha}|${r.target}|${r.repo}|${r.pass_name}|${r.status}|${r.visited}|${r.changed}|${r.wall_ns}|${Number(r.delta_rt).toFixed(6)}|${Number(r.delta_rss).toFixed(6)}|${Number(r.delta_text).toFixed(6)}|${Number(r.delta_ct).toFixed(6)}|${r.enables}|${r.ts}`,
      );
    }
    return lines.length > 0 ? `${lines.join("\n")}\n` : "";
  }

  private scheduleR2Backup(): void {
    const bucket = this.env.ARCHIVE;
    if (!bucket) return;
    // Never run synchronous WASM `export-snapshot` on every job submit!
    // Back up portable logs & pass audits immediately; snapshot is computed lazily on GET /snapshot.txt.
    const logs = this.exportPortableLogs();
    const passLogs = this.exportPassAudits();
    const writes: Array<Promise<unknown>> = [
      bucket.put("backups/evidence.log", logs, { httpMetadata: { contentType: "text/plain; charset=utf-8" } }),
      bucket.put("backups/pass_audits.log", passLogs, { httpMetadata: { contentType: "text/plain; charset=utf-8" } }),
    ];
    if (this.cachedSnapshotText.length > 0 && this.cachedSnapshotVersion === this.stateVersion) {
      writes.push(
        bucket.put("backups/snapshot.txt", this.cachedSnapshotText, {
          httpMetadata: { contentType: "text/plain; charset=utf-8" },
        }),
      );
    }
    const task = Promise.all(writes).catch((err) => {
      console.error("R2 backup failed:", err);
    });
    if (typeof this.ctx.waitUntil === "function") {
      this.ctx.waitUntil(task);
    }
  }

  async fetch(req: Request): Promise<Response> {
    this.ensureSchema();
    const url = new URL(req.url);
    const path = url.pathname;
    const method = req.method;

    try {
      // 1. Health, Live Snapshot, and Portable Evidence Export
      if (method === "GET" && path === "/api/health") {
        // `|opt` says this coordinator records each variant's opt level and hands it to its workers.
        return textResp("OK|roc-bench-coordinator-v1|opt\n", 200, "text/plain; charset=utf-8", 0);
      }
      if (method === "GET" && path === "/snapshot.txt") {
        const snap = this.getCachedSnapshot();
        if (this.env.ARCHIVE) {
          const p = this.env.ARCHIVE.put("backups/snapshot.txt", snap, {
            httpMetadata: { contentType: "text/plain; charset=utf-8" },
          }).catch(() => {});
          if (typeof this.ctx.waitUntil === "function") this.ctx.waitUntil(p);
        }
        return textResp(snap, 200, "text/plain; charset=utf-8");
      }
      if (method === "GET" && path === "/snapshot_data.js") {
        const snap = escapeJsTemplateLiteral(this.getCachedSnapshot());
        return textResp(`window.ROC_BENCH_SNAPSHOT = \`\n${snap}\`;\n`, 200, "application/javascript; charset=utf-8");
      }
      if (method === "GET" && path === "/api/export/logs") {
        return textResp(this.exportPortableLogs(), 200, "text/plain; charset=utf-8", 0);
      }
      if (method === "GET" && path === "/api/artifacts/resolve") {
        const ref = (url.searchParams.get("ref") ?? "main").trim();
        const target = (url.searchParams.get("target") ?? "arm64-macos").trim();
        let variantId = -1;
        let variantName = "";

        if (ref === "main" || ref === "0") {
          variantId = 0;
          variantName = "main";
        } else if (/^\d+$/.test(ref)) {
          const parsed = Number.parseInt(ref, 10);
          const vr = [...this.sql.exec<VariantRow>("SELECT id, name FROM variants WHERE id = ?", parsed)];
          if (vr.length > 0) {
            variantId = vr[0].id;
            variantName = vr[0].name;
          }
        } else {
          const byName = [...this.sql.exec<VariantRow>("SELECT id, name FROM variants WHERE name = ? ORDER BY id DESC LIMIT 1", ref)];
          if (byName.length > 0) {
            variantId = byName[0].id;
            variantName = byName[0].name;
          } else {
            const bySha = [
              ...this.sql.exec<{ variant_id: number; name: string }>(
                `SELECT a.variant_id, v.name FROM variant_artifacts a
                 JOIN variants v ON v.id = a.variant_id
                 WHERE a.target = ? AND a.git_sha LIKE ? ESCAPE '\\'
                 ORDER BY a.created_at DESC LIMIT 1`,
                target,
                `${escapeSqlLike(ref)}%`,
              ),
            ];
            if (bySha.length > 0) {
              variantId = bySha[0].variant_id;
              variantName = bySha[0].name;
            }
          }
        }

        if (variantId < 0) {
          return textResp(`ERR|variant_not_found|${ref}\n`, 404, "text/plain; charset=utf-8", 1);
        }
        const art = [
          ...this.sql.exec<ArtifactRow>(
            "SELECT * FROM variant_artifacts WHERE variant_id = ? AND target = ?",
            variantId,
            target,
          ),
        ];
        if (art.length === 0) {
          return textResp(`ERR|artifact_not_found|${ref}|${target}\n`, 404, "text/plain; charset=utf-8", 1);
        }
        const a = art[0];
        return textResp(
          `ARTIFACT|${variantId}|${variantName}|${a.target}|${a.blake3}|${a.git_sha}|${a.encoding}|${a.compressed_bytes}|${a.maintainer_sig}|/api/artifacts/${a.target}/${a.blake3}\n`,
          200,
          "text/plain; charset=utf-8",
          0,
        );
      }
      if (method === "GET" && path === "/api/pass-audit/list") {
        const reqSha = (url.searchParams.get("git_sha") ?? "").trim();
        const reqTarget = (url.searchParams.get("target") ?? "").trim();
        const reqRepo = (url.searchParams.get("repo") ?? "").trim();
        const reqPass = (url.searchParams.get("pass") ?? "").trim();

        let gitSha = reqSha;
        if (gitSha.length === 0) {
          const latest = [...this.sql.exec<{ git_sha: string }>("SELECT git_sha FROM pass_audits ORDER BY ts DESC LIMIT 1")];
          gitSha = latest.length > 0 ? latest[0].git_sha : "";
        }
        if (gitSha.length === 0) {
          return textResp("", 200, "text/plain; charset=utf-8", 0);
        }

        const allRows =
          gitSha === "all"
            ? [...this.sql.exec<PassAuditRow>("SELECT * FROM pass_audits ORDER BY repo ASC, pass_name ASC")]
            : [...this.sql.exec<PassAuditRow>("SELECT * FROM pass_audits WHERE git_sha = ? ORDER BY repo ASC, pass_name ASC", gitSha)];

        const out: string[] = [];
        for (const r of allRows) {
          if (reqTarget.length > 0 && r.target !== reqTarget) continue;
          if (reqRepo.length > 0 && r.repo !== reqRepo) continue;
          if (reqPass.length > 0 && r.pass_name !== reqPass) continue;
          out.push(
            `PASS_AUDIT|${r.git_sha}|${r.target}|${r.repo}|${r.pass_name}|${r.status}|${r.visited}|${r.changed}|${r.wall_ns}|${Number(r.delta_rt).toFixed(6)}|${Number(r.delta_rss).toFixed(6)}|${Number(r.delta_text).toFixed(6)}|${Number(r.delta_ct).toFixed(6)}|${r.enables}|${r.ts}`,
          );
        }
        return textResp(out.length > 0 ? `${out.join("\n")}\n` : "", 200, "text/plain; charset=utf-8", 0);
      }
      if (method === "GET" && path === "/api/artifacts/list") {
        const ref = (url.searchParams.get("ref") ?? "").trim();
        let rows: Array<ArtifactRow & { name: string }>;
        if (ref.length === 0) {
          rows = [
            ...this.sql.exec<ArtifactRow & { name: string }>(
              `SELECT a.*, v.name FROM variant_artifacts a
               JOIN variants v ON v.id = a.variant_id
               ORDER BY a.variant_id ASC, a.target ASC`,
            ),
          ];
        } else if (ref === "main" || ref === "0") {
          rows = [
            ...this.sql.exec<ArtifactRow & { name: string }>(
              `SELECT a.*, v.name FROM variant_artifacts a
               JOIN variants v ON v.id = a.variant_id
               WHERE a.variant_id = 0 ORDER BY a.target ASC`,
            ),
          ];
        } else if (/^\d+$/.test(ref)) {
          rows = [
            ...this.sql.exec<ArtifactRow & { name: string }>(
              `SELECT a.*, v.name FROM variant_artifacts a
               JOIN variants v ON v.id = a.variant_id
               WHERE a.variant_id = ? ORDER BY a.target ASC`,
              Number.parseInt(ref, 10),
            ),
          ];
        } else {
          rows = [
            ...this.sql.exec<ArtifactRow & { name: string }>(
              `SELECT a.*, v.name FROM variant_artifacts a
               JOIN variants v ON v.id = a.variant_id
               WHERE v.name = ? OR a.git_sha LIKE ? ESCAPE '\\'
               ORDER BY a.variant_id ASC, a.target ASC`,
              ref,
              `${escapeSqlLike(ref)}%`,
            ),
          ];
        }
        const out = rows.map(
          (a) =>
            `ARTIFACT|${a.variant_id}|${a.name}|${a.target}|${a.blake3}|${a.git_sha}|${a.encoding}|${a.compressed_bytes}|${a.maintainer_sig}|${a.created_at}`,
        );
        return textResp(out.length > 0 ? `${out.join("\n")}\n` : "", 200, "text/plain; charset=utf-8", 0);
      }

      // 2. Bespoke Wire POST APIs (zero JSON)
      if (method === "POST") {
        const body = (await req.text()).trim();
        const parts = body.split("|");

        if (path === "/api/query") {
          const cmd = parts[1] ?? "gaps";
          const a1 = parts[2] ?? "";
          const a2 = parts[3] ?? "";
          const er = this.runEngine(cmd, a1, a2);
          return textResp(er.output, 200, "text/plain; charset=utf-8", er.exitCode);
        }

        if (path === "/api/admin/reset") {
          // Clears what was registered and measured: observations, leases, benchmarks, workers,
          // every variant but main, and those variants' published binaries. With `main`, main
          // too goes back to an unpublished compiler at the default opt level. The milestone,
          // the pass audits and the event log stay. It cannot be undone, so a coordinator with
          // no admin token to ask for refuses it, and anything but `confirm` only counts.
          const token = this.env.ADMIN_TOKEN;
          if (!token || token.length === 0) {
            return textResp("ERR|reset_needs_an_admin_token\n", 403, "text/plain; charset=utf-8", 1);
          }
          if (!(await this.isAuthorizedAdmin(req))) {
            return textResp("ERR|unauthorized\n", 401, "text/plain; charset=utf-8", 1);
          }
          const withMain = parts[2] === "main";
          const binariesGoing = withMain ? "" : "WHERE variant_id != 0";
          const count = (table: string, where = ""): number =>
            Number(this.sql.exec(`SELECT COUNT(*) AS c FROM ${table} ${where}`).one().c);
          const summary =
            `variants=${count("variants", "WHERE id != 0")}|binaries=${count("variant_artifacts", binariesGoing)}` +
            `|repos=${count("repos")}|workers=${count("workers")}|observations=${count("observations")}` +
            `|main=${withMain ? "unpublished" : "kept"}`;
          if (parts[1] !== "confirm") {
            return textResp(`WOULD_RESET|${summary}\n`, 200, "text/plain; charset=utf-8", 0);
          }

          // Collect backup & R2 keys BEFORE deleting SQLite rows, then clear SQLite atomically
          // BEFORE deleting R2 objects (so a partial R2 error never leaves dangling SQLite pointers).
          const preResetLogs = this.exportPortableLogs();
          const staying = new Set(
            [...this.sql.exec<ArtifactRow>(`SELECT * FROM variant_artifacts ${withMain ? "WHERE 0" : "WHERE variant_id = 0"}`)].map(
              (a) => `${a.target}/${a.blake3}`,
            ),
          );
          const keysToDelete: string[] = [];
          const seenKeys = new Set<string>();
          for (const a of this.sql.exec<ArtifactRow>(`SELECT * FROM variant_artifacts ${binariesGoing}`)) {
            const id = `${a.target}/${a.blake3}`;
            if (staying.has(id)) continue;
            for (const k of [`artifacts/keep/${id}`, `artifacts/try/${id}`]) {
              if (!seenKeys.has(k)) {
                seenKeys.add(k);
                keysToDelete.push(k);
              }
            }
          }

          const bucket = this.env.ARCHIVE;
          if (bucket) {
            await bucket.put(`backups/pre-reset-${Date.now()}.log`, preResetLogs, {
              httpMetadata: { contentType: "text/plain; charset=utf-8" },
            });
          }

          this.sql.exec("DELETE FROM observations");
          this.sql.exec("DELETE FROM leases");
          this.sql.exec("DELETE FROM repos");
          this.sql.exec("DELETE FROM workers");
          this.sql.exec(`DELETE FROM variant_artifacts ${binariesGoing}`);
          this.sql.exec("DELETE FROM variants WHERE id != 0");
          if (withMain) {
            this.sql.exec("UPDATE variants SET binary_blake3 = '-', maintainer_sig = '-', opt = ? WHERE id = 0", DEFAULT_OPT);
          }
          this.addEvent("RESET", `Coordinator reset (${summary.replaceAll("|", ", ")})`);
          this.bumpVersion();

          if (bucket && keysToDelete.length > 0) {
            // Chunk R2 delete calls to <= 500 keys per call (R2 max is 1000)
            for (let i = 0; i < keysToDelete.length; i += 500) {
              await bucket.delete(keysToDelete.slice(i, i + 500));
            }
          }

          this.scheduleR2Backup();
          return textResp(`OK|reset|${summary}\n`, 200, "text/plain; charset=utf-8", 0);
        }

        if (path === "/api/variants/register") {
          if (!(await this.isAuthorizedUploader(req))) {
            return textResp("ERR|unauthorized\n", 401, "text/plain; charset=utf-8", 1);
          }
          const name = parts[1] || "unnamed";
          const kind = parts[2] || "try";
          // Unconditionally enforce trust='tier1' & sig='-' on registration;
          // promotion to tier2 MUST go through admin-authenticated /api/variants/approve.
          const trust = "tier1";
          const parents = parts[4] || "-";
          const author = parts[5] || "unknown";
          const compilerPath = parts[6] || this.env.DEFAULT_ROC_BIN || "roc";
          const blake3 = parts[7] || "-";
          const sig = "-";
          const scope = parts[9] || "auto";
          const opt = parts[10] || DEFAULT_OPT;
          if (!OPT_LEVELS.includes(opt)) {
            return textResp(`ERR|unknown_opt|${opt}\n`, 400, "text/plain; charset=utf-8", 1);
          }
          if (compilerPath.startsWith("artifact:")) {
            return textResp("ERR|compiler_path_cannot_be_artifact_spec\n", 400, "text/plain; charset=utf-8", 1);
          }
          if (
            !isSafeWireField(name) || !isSafeWireField(kind) || !isSafeWireField(parents) ||
            !isSafeWireField(author) || !isSafeWireField(compilerPath) || !isSafeWireField(blake3) ||
            !isSafeWireField(scope)
          ) {
            return textResp("ERR|invalid_field\n", 400, "text/plain; charset=utf-8", 1);
          }

          const nextRow = this.sql.exec("SELECT COALESCE(MAX(id), -1) + 1 AS nid FROM variants").one();
          const vid = Number(nextRow.nid);
          this.sql.exec(
            `INSERT INTO variants (id, name, kind, trust, parents, author, compiler_path, binary_blake3, maintainer_sig, scope, opt)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
            vid, name, kind, trust, parents, author, compilerPath, blake3, sig, scope, opt,
          );
          this.addEvent("VARIANT", `Registered ${name} (${kind}, ${trust}, scope=${scope}, opt=${opt}) by ${author}`);
          this.bumpVersion();
          return textResp(`OK|${vid}\n`, 200, "text/plain; charset=utf-8", 0);
        }

        if (path === "/api/variants/approve") {
          if (!(await this.isAuthorizedAdmin(req))) {
            return textResp("ERR|unauthorized\n", 401, "text/plain; charset=utf-8", 1);
          }
          const vid = parseIntOr(parts[1], -1);
          const sig = parts[2] || "-";
          if (!isSafeWireField(sig)) {
            return textResp("ERR|invalid_field\n", 400, "text/plain; charset=utf-8", 1);
          }
          const existing = [...this.sql.exec("SELECT id FROM variants WHERE id = ?", vid)];
          if (existing.length === 0) {
            return textResp("ERR|variant_not_found\n", 404, "text/plain; charset=utf-8", 1);
          }
          this.sql.exec("UPDATE variants SET trust = 'tier2', maintainer_sig = ? WHERE id = ?", sig, vid);
          this.sql.exec("UPDATE variant_artifacts SET maintainer_sig = ? WHERE variant_id = ?", sig, vid);
          this.promoteArtifactsInR2(vid);
          this.addEvent("APPROVE", `Maintainer approved variant #${vid} for Tier-2 volunteer fleet`);
          this.bumpVersion();
          return textResp("OK|approved\n", 200, "text/plain; charset=utf-8", 0);
        }

        if (path === "/api/artifacts/register") {
          const vid = parseIntOr(parts[1], -1);
          const target = parts[2] || "arm64-macos";
          const blake3 = parts[3] || "-";
          const gitSha = parts[4] || "-";
          const encoding = parts[5] || "zstd";
          const compressedBytes = parseIntOr(parts[6], 0);
          const sig = parts[7] || "-";
          const opt = parts[8] || "";

          if (!ALLOWED_TARGETS.has(target) || !/^[0-9a-f]{16,64}$/.test(blake3)) {
            return textResp("ERR|invalid_artifact_params\n", 400, "text/plain; charset=utf-8", 1);
          }
          if (!isSafeWireField(gitSha) || !isSafeWireField(encoding) || !isSafeWireField(sig)) {
            return textResp("ERR|invalid_field\n", 400, "text/plain; charset=utf-8", 1);
          }

          const vRows = [...this.sql.exec<VariantRow>("SELECT * FROM variants WHERE id = ?", vid)];
          if (vRows.length === 0) {
            return textResp("ERR|variant_not_found\n", 404, "text/plain; charset=utf-8", 1);
          }
          const isProtected = vid === 0 || vRows[0].trust === "tier2";
          if (isProtected ? !(await this.isAuthorizedAdmin(req)) : !(await this.isAuthorizedUploader(req))) {
            return textResp("ERR|unauthorized\n", 401, "text/plain; charset=utf-8", 1);
          }
          if (vid === 0 && opt.length > 0 && opt !== vRows[0].opt) {
            if (!OPT_LEVELS.includes(opt)) {
              return textResp(`ERR|unknown_opt|${opt}\n`, 400, "text/plain; charset=utf-8", 1);
            }
            const measured = Number(this.sql.exec("SELECT COUNT(*) AS c FROM observations").one().c);
            if (measured > 0) {
              return textResp(`ERR|main_opt_is_fixed|${vRows[0].opt}\n`, 409, "text/plain; charset=utf-8", 1);
            }
            this.sql.exec("UPDATE variants SET opt = ? WHERE id = 0", opt);
          }

          this.sql.exec(
            `INSERT INTO variant_artifacts (variant_id, target, blake3, git_sha, encoding, compressed_bytes, maintainer_sig, created_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?)
             ON CONFLICT(variant_id, target) DO UPDATE SET
               blake3 = excluded.blake3,
               git_sha = excluded.git_sha,
               encoding = excluded.encoding,
               compressed_bytes = excluded.compressed_bytes,
               maintainer_sig = excluded.maintainer_sig,
               created_at = excluded.created_at`,
            vid, target, blake3, gitSha, encoding, compressedBytes, sig, nowSec(),
          );
          if (vRows[0].binary_blake3 === "-" || vid === 0) {
            this.sql.exec("UPDATE variants SET binary_blake3 = ? WHERE id = ?", blake3, vid);
          }
          const mb = (compressedBytes / (1024 * 1024)).toFixed(1);
          this.addEvent(
            "ARTIFACT",
            `Published ${vRows[0].name} (${target}, ${blake3.slice(0, 12)}, ${mb} MB ${encoding})`,
          );
          this.bumpVersion();
          return textResp(`OK|${vid}|${target}|${blake3}\n`, 200, "text/plain; charset=utf-8", 0);
        }

        if (path === "/api/repos/register") {
          if (!(await this.isAuthorizedUploader(req))) {
            return textResp("ERR|unauthorized\n", 401, "text/plain; charset=utf-8", 1);
          }
          const name = parts[1] || "repo";
          const archetype = parts[2] || "general";
          const vis = parts[3] || "public";
          const cost = parseFloatOr(parts[4], 1.0);
          const hasC = parts[5] === "1" ? 1 : 0;
          const ownerWk = parts[6] || "";
          const srcPath = parts[7] || "";
          if (
            !isSafeWireField(name) || !isSafeWireField(archetype) || !isSafeWireField(vis) ||
            !isSafeWireField(ownerWk) || !isSafeWireField(srcPath)
          ) {
            return textResp("ERR|invalid_field\n", 400, "text/plain; charset=utf-8", 1);
          }

          // Idempotent on duplicate repo name (matches src/store.zig)
          const existing = [...this.sql.exec<RepoRow>("SELECT id FROM repos WHERE name = ? LIMIT 1", name)];
          let rid: number;
          if (existing.length > 0) {
            rid = existing[0].id;
          } else {
            const nextRow = this.sql.exec("SELECT COALESCE(MAX(id), -1) + 1 AS nid FROM repos").one();
            rid = Number(nextRow.nid);
            this.sql.exec(
              `INSERT INTO repos (id, name, archetype, vis, cost, has_c, owner_worker, source_path)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
              rid, name, archetype, vis, cost, hasC, ownerWk, srcPath,
            );
            this.addEvent("REPO", `Onboarded repo ${name} (${archetype}, ${vis})`);
            this.bumpVersion();
          }

          const er = this.runEngine("cold-start", String(rid));
          const probesLine = er.output.trim();
          const probesCsv = probesLine.startsWith("PROBES|") ? probesLine.slice("PROBES|".length) : "";
          return textResp(`OK|${rid}|${probesCsv}\n`, 200, "text/plain; charset=utf-8", 0);
        }

        if (path === "/api/workers/register") {
          if (!(await this.isAuthorizedUploader(req))) {
            return textResp("ERR|unauthorized\n", 401, "text/plain; charset=utf-8", 1);
          }
          const name = parts[1] || "worker";
          const arch = parseIntOr(parts[2], 0);
          const trust = parts[3] || "public-signed";
          const owner = parts[4] || "";
          const pubkey = parts[5] || "-";
          if (
            !isSafeWireField(name) || !isSafeWireField(trust) ||
            !isSafeWireField(owner) || !isSafeWireField(pubkey)
          ) {
            return textResp("ERR|invalid_field\n", 400, "text/plain; charset=utf-8", 1);
          }

          // Idempotent on duplicate worker name (matches src/store.zig)
          const existing = [...this.sql.exec<WorkerRow>("SELECT id FROM workers WHERE name = ? LIMIT 1", name)];
          if (existing.length > 0) {
            return textResp(`OK|${existing[0].id}\n`, 200, "text/plain; charset=utf-8", 0);
          }

          const nextRow = this.sql.exec("SELECT COALESCE(MAX(id), -1) + 1 AS nid FROM workers").one();
          const wid = Number(nextRow.nid);
          this.sql.exec(
            `INSERT INTO workers (id, name, arch, trust, owner, pubkey_hex)
             VALUES (?, ?, ?, ?, ?, ?)`,
            wid, name, arch, trust, owner, pubkey,
          );
          this.addEvent("WORKER", `Worker joined: ${name} (arch=${arch}, ${trust})`);
          this.bumpVersion();
          return textResp(`OK|${wid}\n`, 200, "text/plain; charset=utf-8", 0);
        }

        if (path === "/api/jobs/poll") {
          if (!(await this.isAuthorizedUploader(req))) {
            return textResp("ERR|unauthorized\n", 401, "text/plain; charset=utf-8", 1);
          }
          const widStr = parts[1] || "";
          if (!/^\d+$/.test(widStr)) {
            return textResp("ERR|invalid_worker_id\n", 400, "text/plain; charset=utf-8", 1);
          }
          const wid = Number.parseInt(widStr, 10);
          const wkRows = [...this.sql.exec<WorkerRow>("SELECT * FROM workers WHERE id = ?", wid)];
          const repoCnt = Number(this.sql.exec("SELECT COUNT(*) AS c FROM repos").one().c);
          if (wkRows.length === 0 || repoCnt === 0) {
            return textResp("IDLE|no_repos_or_unknown_worker\n", 200, "text/plain; charset=utf-8", 0);
          }
          const wkTarget = targetForArch(wkRows[0].arch);

          const er = this.runEngine("next-job", widStr, "", this.unobtainableRecords(wkTarget));
          const respLine = er.output.trim();
          if (!respLine.startsWith("JOB|")) {
            return textResp(`${respLine}\n`, 200, "text/plain; charset=utf-8", 0);
          }

          const jp = respLine.split("|");
          const x = parseIntOr(jp[1], 0);
          const xRef = parseIntOr(jp[2], 0);
          const p = parseIntOr(jp[3], 0);
          const isAa = jp[4] === "1" ? 1 : 0;
          const isCRef = jp[5] === "1" ? 1 : 0;
          const reason = jp[6] || "active";

          this.pruneExpiredLeases();
          this.sql.exec(
            `INSERT INTO leases (x, x_ref, p, m, is_aa, is_c_ref, expires_at)
             VALUES (?, ?, ?, ?, ?, ?, ?)`,
            x, xRef, p, wid, isAa, isCRef, nowSec() + 1800,
          );
          const lid = Number(this.sql.exec("SELECT last_insert_rowid() AS lid").one().lid);

          const vx = this.sql.exec<VariantRow>("SELECT * FROM variants WHERE id = ?", x).one();
          const vref = this.sql.exec<VariantRow>("SELECT * FROM variants WHERE id = ?", xRef).one();
          const rp = this.sql.exec<RepoRow>("SELECT * FROM repos WHERE id = ?", p).one();

          const ax = [...this.sql.exec<ArtifactRow>("SELECT * FROM variant_artifacts WHERE variant_id = ? AND target = ?", x, wkTarget)];
          const aref = [...this.sql.exec<ArtifactRow>("SELECT * FROM variant_artifacts WHERE variant_id = ? AND target = ?", xRef, wkTarget)];
          const vxPath = ax.length > 0 ? `artifact:${wkTarget}:${ax[0].blake3}:${ax[0].encoding}` : vx.compiler_path;
          const vrefPath = aref.length > 0 ? `artifact:${wkTarget}:${aref[0].blake3}:${aref[0].encoding}` : vref.compiler_path;
          const vxSig = ax.length > 0 && ax[0].maintainer_sig !== "-" ? ax[0].maintainer_sig : vx.maintainer_sig;
          const vxHash = ax.length > 0 ? ax[0].blake3 : vx.binary_blake3;

          const jobResp = `JOB|${lid}|${x}|${xRef}|${p}|${isAa}|${isCRef}|${reason}|${vxPath}|${vrefPath}|${rp.source_path}|${rp.name}|${vxSig}|${vxHash}|${vx.opt}|${vref.opt}\n`;
          return textResp(jobResp, 200, "text/plain; charset=utf-8", 0);
        }

        if (path === "/api/jobs/submit") {
          if (!(await this.isAuthorizedUploader(req))) {
            return textResp("ERR|unauthorized\n", 401, "text/plain; charset=utf-8", 1);
          }
          const lid = parseIntOr(parts[1], -1);
          const x = parseIntOr(parts[2], -1);
          const xRef = parseIntOr(parts[3], -1);
          const p = parseIntOr(parts[4], -1);
          const m = parseIntOr(parts[5], -1);
          if (lid < 0 || x < 0 || xRef < 0 || p < 0 || m < 0) {
            return textResp("ERR|invalid_result_ids\n", 400, "text/plain; charset=utf-8", 1);
          }
          const yFe = parseFloatOr(parts[6], 0.0);
          const yCg = parseFloatOr(parts[7], 0.0);
          const yRt = parseFloatOr(parts[8], 0.0);
          const yRss = parseFloatOr(parts[9], 0.0);
          const isC = parts[10] === "1" ? 1 : 0;
          const hash = parts[11] || "-";
          const yText = parseFloatOr(parts[12], 0.0);
          const sameCode = parts[13] === "1" ? 1 : 0;
          const workerSig = parts[14] || req.headers.get("x-worker-sig") || "-";
          if (!isSafeWireField(hash) || !isSafeWireField(workerSig)) {
            return textResp("ERR|invalid_field\n", 400, "text/plain; charset=utf-8", 1);
          }

          // Validate referenced worker exists and verify Ed25519 signature if worker registered a 64-hex pubkey
          const wkRows = [...this.sql.exec<WorkerRow>("SELECT * FROM workers WHERE id = ?", m)];
          if (wkRows.length === 0) {
            return textResp("ERR|unknown_worker\n", 400, "text/plain; charset=utf-8", 1);
          }
          const pubkeyHex = wkRows[0].pubkey_hex;
          if (/^[0-9a-fA-F]{64}$/.test(pubkeyHex)) {
            const signMsg = `${lid}|${x}|${xRef}|${p}|${m}|${hash}`;
            const sigOk = await verifyEd25519Hex(pubkeyHex, signMsg, workerSig);
            if (!sigOk) {
              return textResp("ERR|invalid_worker_signature\n", 401, "text/plain; charset=utf-8", 1);
            }
          }

          // If a lease id was given, validate it belongs to this (x, x_ref, p, m) and consume it
          if (lid > 0) {
            const leaseRows = [
              ...this.sql.exec<{ lease_id: number; x: number; x_ref: number; p: number; m: number }>(
                "SELECT lease_id, x, x_ref, p, m FROM leases WHERE lease_id = ?",
                lid,
              ),
            ];
            if (leaseRows.length === 0) {
              return textResp("ERR|lease_not_found\n", 409, "text/plain; charset=utf-8", 1);
            }
            const lr = leaseRows[0];
            if (lr.x !== x || lr.x_ref !== xRef || lr.p !== p || lr.m !== m) {
              return textResp("ERR|lease_mismatch\n", 400, "text/plain; charset=utf-8", 1);
            }
            this.sql.exec("DELETE FROM leases WHERE lease_id = ?", lid);
          }

          const yBinSize = parseFloatOr(parts[15], 0.0);
          const yCompileRss = parseFloatOr(parts[16], 0.0);
          const yAllocs = parseFloatOr(parts[17], 0.0);
          const yAllocBytes = parseFloatOr(parts[18], 0.0);
          const yInsns = parseFloatOr(parts[19], 0.0);
          const yCycles = parseFloatOr(parts[20], 0.0);
          const yBranchMisses = parseFloatOr(parts[21], 0.0);
          const baseCtMs = parseFloatOr(parts[22], 0.0);
          const baseCompileRssKb = parseIntOr(parts[23], 0);
          const baseRtMs = parseFloatOr(parts[24], 0.0);
          const baseRssKb = parseIntOr(parts[25], 0);
          const baseTextBytes = parseIntOr(parts[26], 0);
          const baseBinBytes = parseIntOr(parts[27], 0);
          const baseAllocs = parseIntOr(parts[28], 0);
          const baseAllocBytes = parseIntOr(parts[29], 0);
          const baseInsns = parseIntOr(parts[30], 0);
          const baseCycles = parseIntOr(parts[31], 0);
          const baseBranchMisses = parseIntOr(parts[32], 0);
          // Absent from a worker that predates them, which reads as "not said".
          const seFe = Math.max(0, parseFloatOr(parts[33], 0.0));
          const seCg = Math.max(0, parseFloatOr(parts[34], 0.0));
          const seRt = Math.max(0, parseFloatOr(parts[35], 0.0));
          const seRss = Math.max(0, parseFloatOr(parts[36], 0.0));

          this.sql.exec(
            `INSERT INTO observations (
               ts, x, x_ref, p, m, y_fe, y_cg, y_rt, y_rss, is_c_ref, stdout_blake3, y_text, same_code, worker_sig,
               y_bin_size, y_compile_rss, y_allocs, y_alloc_bytes, y_insns, y_cycles, y_branch_misses,
               base_ct_ms, base_compile_rss_kb, base_rt_ms, base_rss_kb, base_text_bytes, base_bin_bytes,
               base_allocs, base_alloc_bytes, base_insns, base_cycles, base_branch_misses,
               se_fe, se_cg, se_rt, se_rss
             ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
            nowSec(), x, xRef, p, m, yFe, yCg, yRt, yRss, isC, hash, yText, sameCode, workerSig,
            yBinSize, yCompileRss, yAllocs, yAllocBytes, yInsns, yCycles, yBranchMisses,
            baseCtMs, baseCompileRssKb, baseRtMs, baseRssKb, baseTextBytes, baseBinBytes,
            baseAllocs, baseAllocBytes, baseInsns, baseCycles, baseBranchMisses,
            seFe, seCg, seRt, seRss,
          );
          this.bumpVersion();
          this.scheduleR2Backup();
          return textResp("OK|recorded\n", 200, "text/plain; charset=utf-8", 0);
        }

        if (path === "/api/jobs/miscompile") {
          if (!(await this.isAuthorizedUploader(req))) {
            return textResp("ERR|unauthorized\n", 401, "text/plain; charset=utf-8", 1);
          }
          const lid = parseIntOr(parts[1], 0);
          const x = parseIntOr(parts[2], 0);
          const p = parseIntOr(parts[3], 0);
          const m = parseIntOr(parts[4], 0);
          const detail = parts[5] || "stdout blake3 mismatch";
          if (!isSafeWireField(detail)) {
            return textResp("ERR|invalid_field\n", 400, "text/plain; charset=utf-8", 1);
          }
          if (lid > 0) {
            this.sql.exec("DELETE FROM leases WHERE lease_id = ?", lid);
          }
          this.addEvent("MISCOMPILE", `MISCOMPILE on variant #${x}, repo #${p}, worker #${m}: ${detail}`);
          this.bumpVersion();
          return textResp("OK|alerted\n", 200, "text/plain; charset=utf-8", 0);
        }

        if (path === "/api/pass-audit/submit") {
          if (!(await this.isAuthorizedUploader(req))) {
            return textResp("ERR|unauthorized\n", 401, "text/plain; charset=utf-8", 1);
          }
          const lines = body.split("\n");
          let count = 0;
          const ts = nowSec();
          for (const raw of lines) {
            const trimmed = raw.trim();
            if (!trimmed.startsWith("PASS_AUDIT|")) continue;
            const fp = trimmed.split("|");
            const gitSha = fp[1] || "-";
            const target = fp[2] || "arm64-macos";
            const repo = fp[3] || "-";
            const passName = fp[4] || "-";
            const status = fp[5] || "NO_FIRE";
            const visited = parseIntOr(fp[6], 0);
            const changed = parseIntOr(fp[7], 0);
            const wallNs = parseIntOr(fp[8], 0);
            const deltaRt = parseFloatOr(fp[9], 0.0);
            const deltaRss = parseFloatOr(fp[10], 0.0);
            const deltaText = parseFloatOr(fp[11], 0.0);
            const deltaCt = parseFloatOr(fp[12], 0.0);
            const enables = fp[13] || "-";
            if (!isSafeWireField(gitSha) || !isSafeWireField(target) || !isSafeWireField(repo) || !isSafeWireField(passName) || !isSafeWireField(status) || !isSafeWireField(enables)) {
              continue;
            }
            this.sql.exec(
              `INSERT INTO pass_audits (git_sha, target, repo, pass_name, status, visited, changed, wall_ns, delta_rt, delta_rss, delta_text, delta_ct, enables, ts)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
               ON CONFLICT(git_sha, target, repo, pass_name) DO UPDATE SET
                 status = excluded.status,
                 visited = excluded.visited,
                 changed = excluded.changed,
                 wall_ns = excluded.wall_ns,
                 delta_rt = excluded.delta_rt,
                 delta_rss = excluded.delta_rss,
                 delta_text = excluded.delta_text,
                 delta_ct = excluded.delta_ct,
                 enables = excluded.enables,
                 ts = excluded.ts`,
              gitSha, target, repo, passName, status, visited, changed, wallNs, deltaRt, deltaRss, deltaText, deltaCt, enables, ts,
            );
            count += 1;
          }
          if (count > 0) {
            this.addEvent("PASS_AUDIT", `Recorded ${count} compiler pass-ablation entries`);
            this.bumpVersion();
            this.scheduleR2Backup();
          }
          return textResp(`OK|${count}\n`, 200, "text/plain; charset=utf-8", 0);
        }

        if (path === "/api/milestone/set") {
          if (!(await this.isAuthorizedAdmin(req))) {
            return textResp("ERR|unauthorized\n", 401, "text/plain; charset=utf-8", 1);
          }
          const id = parts[1] || "beat-idiomatic-c";
          const title = parts[2] || "Beat Idiomatic C Across the Board";
          const ratio = parseFloatOr(parts[3], 1.0);
          if (!isSafeWireField(id) || !isSafeWireField(title) || !Number.isFinite(ratio) || ratio <= 0) {
            return textResp("ERR|invalid_milestone\n", 400, "text/plain; charset=utf-8", 1);
          }
          this.sql.exec(
            "UPDATE milestone SET id = ?, title = ?, target_ratio = ? WHERE singleton = 1",
            id, title, ratio,
          );
          this.addEvent("MILESTONE", `Active milestone changed to '${title}' (target <= ${ratio.toFixed(2)}x C)`);
          this.bumpVersion();
          this.scheduleR2Backup();
          return textResp("OK|updated\n", 200, "text/plain; charset=utf-8", 0);
        }
      }

      return textResp("ERR|not_found\n", 404, "text/plain; charset=utf-8", 1);
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      return textResp(`ERR|${msg}\n`, 500, "text/plain; charset=utf-8", 1);
    }
  }
}
