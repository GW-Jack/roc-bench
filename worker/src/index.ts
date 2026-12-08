/// Cloudflare Worker entrypoint for the roc-bench Coordinator.
/// - Routes `/api/artifacts/{upload/*, <target>/<blake3>}` directly to Cloudflare R2 (`ARCHIVE`)
///   with zero-egress immutable downloads and 32 MiB multipart uploads (no 100 MB body limit).
/// - Routes `/api/*`, `/snapshot.txt`, and `/snapshot_data.js` to the single global `CoordinatorDO`.
/// - Serves the read-only milestone website (`../web/index.html`) via Cloudflare Static Assets (`ASSETS`).

import engineWasm from "./engine.wasm";
import { CoordinatorDOBase, type CoordinatorEnv } from "./coordinator_do";

export class CoordinatorDO extends CoordinatorDOBase {
  constructor(ctx: DurableObjectState, env: CoordinatorEnv) {
    super(ctx, env, engineWasm);
  }
}

function isHexHash(s: string): boolean {
  return /^[0-9a-f]{16,128}$/.test(s);
}

function isValidTarget(s: string): boolean {
  return /^[a-z0-9_-]{3,32}$/.test(s);
}

function isValidR2Key(key: string): boolean {
  return /^artifacts\/(keep|try)\/[a-z0-9_-]{3,32}\/[0-9a-f]{16,128}$/.test(key);
}

function checkAuth(req: Request, env: CoordinatorEnv, requireAdmin: boolean): boolean {
  const admin = env.ADMIN_TOKEN;
  const uploader = env.UPLOAD_TOKEN;
  const auth = req.headers.get("authorization") ?? "";
  if (requireAdmin) {
    if (!admin || admin.length === 0) return true;
    return auth === `Bearer ${admin}`;
  }
  if ((!admin || admin.length === 0) && (!uploader || uploader.length === 0)) return true;
  if (admin && auth === `Bearer ${admin}`) return true;
  if (uploader && auth === `Bearer ${uploader}`) return true;
  return false;
}

export default {
  async fetch(req: Request, env: CoordinatorEnv): Promise<Response> {
    const url = new URL(req.url);
    const path = url.pathname;

    // 1. Artifact metadata routes live in CoordinatorDO SQLite
    if (
      path === "/api/artifacts/register" ||
      path === "/api/artifacts/resolve" ||
      path === "/api/artifacts/list"
    ) {
      const id = env.COORDINATOR.idFromName("global");
      return env.COORDINATOR.get(id).fetch(req);
    }

    // 2. Zero-egress R2 multipart upload routes (handles arbitrarily large binaries safely)
    if (path === "/api/artifacts/upload/start" && req.method === "POST") {
      if (!env.ARCHIVE) return new Response("ERR|r2_archive_not_configured\n", { status: 501 });
      const body = (await req.text()).trim();
      const parts = body.split("|");
      const tier = parts[1] === "keep" ? "keep" : "try";
      const target = parts[2] ?? "";
      const blake3 = parts[3] ?? "";
      const encoding = parts[4] === "gzip" ? "gzip" : "zstd";
      if (!isValidTarget(target) || !isHexHash(blake3)) {
        return new Response("ERR|invalid_artifact_params\n", { status: 400 });
      }
      if (!checkAuth(req, env, tier === "keep")) {
        return new Response("ERR|unauthorized\n", { status: 401 });
      }
      const r2Key = `artifacts/${tier}/${target}/${blake3}`;
      const mpu = await env.ARCHIVE.createMultipartUpload(r2Key, {
        httpMetadata: { contentType: "application/octet-stream" },
        customMetadata: { encoding, blake3, target, tier },
      });
      return new Response(`OK|${mpu.uploadId}|${r2Key}\n`, {
        status: 200,
        headers: { "content-type": "text/plain; charset=utf-8", "x-exit-code": "0" },
      });
    }

    if (path === "/api/artifacts/upload/part" && req.method === "PUT") {
      if (!env.ARCHIVE) return new Response("ERR|r2_archive_not_configured\n", { status: 501 });
      const key = url.searchParams.get("key") ?? "";
      const uploadId = url.searchParams.get("uploadId") ?? "";
      const partNumber = Number.parseInt(url.searchParams.get("partNumber") ?? "0", 10);
      if (!isValidR2Key(key) || !uploadId || !Number.isFinite(partNumber) || partNumber < 1) {
        return new Response("ERR|invalid_part_params\n", { status: 400 });
      }
      const isKeep = key.startsWith("artifacts/keep/");
      if (!checkAuth(req, env, isKeep)) {
        return new Response("ERR|unauthorized\n", { status: 401 });
      }
      if (!req.body) {
        return new Response("ERR|empty_part_body\n", { status: 400 });
      }
      const mpu = env.ARCHIVE.resumeMultipartUpload(key, uploadId);
      const uploaded = await mpu.uploadPart(partNumber, req.body);
      return new Response(`OK|${uploaded.partNumber}|${uploaded.etag}\n`, {
        status: 200,
        headers: { "content-type": "text/plain; charset=utf-8", "x-exit-code": "0" },
      });
    }

    if (path === "/api/artifacts/upload/complete" && req.method === "POST") {
      if (!env.ARCHIVE) return new Response("ERR|r2_archive_not_configured\n", { status: 501 });
      const body = (await req.text()).trim();
      const parts = body.split("|");
      const key = parts[1] ?? "";
      const uploadId = parts[2] ?? "";
      const etagCsv = parts[3] ?? "";
      if (!isValidR2Key(key) || !uploadId || !etagCsv) {
        return new Response("ERR|invalid_complete_params\n", { status: 400 });
      }
      const isKeep = key.startsWith("artifacts/keep/");
      if (!checkAuth(req, env, isKeep)) {
        return new Response("ERR|unauthorized\n", { status: 401 });
      }
      const uploadedParts: R2UploadedPart[] = etagCsv
        .split(",")
        .filter((s) => s.length > 0)
        .map((entry) => {
          const sep = entry.indexOf(":");
          return {
            partNumber: Number.parseInt(entry.slice(0, sep), 10),
            etag: entry.slice(sep + 1),
          };
        });
      const mpu = env.ARCHIVE.resumeMultipartUpload(key, uploadId);
      await mpu.complete(uploadedParts);
      return new Response(`OK|${key}\n`, {
        status: 200,
        headers: { "content-type": "text/plain; charset=utf-8", "x-exit-code": "0" },
      });
    }

    // 3. Direct R2 artifact download / existence check: /api/artifacts/<target>/<blake3>
    if (path.startsWith("/api/artifacts/")) {
      if (!env.ARCHIVE) return new Response("ERR|r2_archive_not_configured\n", { status: 501 });
      const rest = path.slice("/api/artifacts/".length).split("/");
      if (rest.length !== 2 || !isValidTarget(rest[0]) || !isHexHash(rest[1])) {
        return new Response("ERR|invalid_artifact_path\n", { status: 400 });
      }
      const [target, blake3] = rest;
      const keepKey = `artifacts/keep/${target}/${blake3}`;
      const tryKey = `artifacts/try/${target}/${blake3}`;

      if (req.method === "HEAD") {
        const meta = (await env.ARCHIVE.head(keepKey)) ?? (await env.ARCHIVE.head(tryKey));
        if (!meta) return new Response(null, { status: 404 });
        return new Response(null, {
          status: 200,
          headers: {
            "content-length": String(meta.size),
            "x-encoding": meta.customMetadata?.encoding ?? "zstd",
            "x-blake3": blake3,
            "etag": meta.httpEtag,
          },
        });
      }

      if (req.method === "GET") {
        const obj = (await env.ARCHIVE.get(keepKey)) ?? (await env.ARCHIVE.get(tryKey));
        if (!obj) return new Response("ERR|artifact_not_found\n", { status: 404 });
        return new Response(obj.body, {
          status: 200,
          headers: {
            "content-type": "application/octet-stream",
            "content-length": String(obj.size),
            "x-encoding": obj.customMetadata?.encoding ?? "zstd",
            "x-blake3": blake3,
            "etag": obj.httpEtag,
            "cache-control": "public, max-age=31536000, immutable",
          },
        });
      }

      if (req.method === "PUT") {
        const tier = url.searchParams.get("tier") === "keep" ? "keep" : "try";
        const encoding = url.searchParams.get("encoding") === "gzip" ? "gzip" : "zstd";
        if (!checkAuth(req, env, tier === "keep")) {
          return new Response("ERR|unauthorized\n", { status: 401 });
        }
        const r2Key = `artifacts/${tier}/${target}/${blake3}`;
        await env.ARCHIVE.put(r2Key, req.body, {
          httpMetadata: { contentType: "application/octet-stream" },
          customMetadata: { encoding, blake3, target, tier },
        });
        return new Response(`OK|stored|${r2Key}\n`, {
          status: 200,
          headers: { "content-type": "text/plain; charset=utf-8", "x-exit-code": "0" },
        });
      }

      return new Response("ERR|method_not_allowed\n", { status: 405 });
    }

    // 4. Coordinator API & dynamic snapshot routes -> single strongly-consistent Durable Object
    if (path.startsWith("/api/") || path === "/snapshot.txt" || path === "/snapshot_data.js") {
      const id = env.COORDINATOR.idFromName("global");
      const stub = env.COORDINATOR.get(id);
      return stub.fetch(req);
    }

    // 5. Static read-only milestone website (`web/index.html`)
    if (env.ASSETS) {
      return env.ASSETS.fetch(req);
    }

    return new Response("ERR|not_found\n", { status: 404 });
  },
};
