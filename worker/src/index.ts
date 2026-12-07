/// Cloudflare Worker entrypoint for the roc-bench Coordinator.
/// - Routes `/api/*`, `/snapshot.txt`, and `/snapshot_data.js` to the single global `CoordinatorDO`.
/// - Routes `/api/artifacts/<blake3>` directly to Cloudflare R2 (`ARCHIVE`) for zero-egress compiler binaries.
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

export default {
  async fetch(req: Request, env: CoordinatorEnv): Promise<Response> {
    const url = new URL(req.url);
    const path = url.pathname;

    // Zero-egress R2 artifact store for signed ReleaseFast compiler binaries
    if (path.startsWith("/api/artifacts/")) {
      const key = path.slice("/api/artifacts/".length);
      if (!isHexHash(key)) {
        return new Response("ERR|invalid_artifact_hash\n", { status: 400 });
      }
      if (!env.ARCHIVE) {
        return new Response("ERR|r2_archive_not_configured\n", { status: 501 });
      }
      if (req.method === "GET") {
        const obj = await env.ARCHIVE.get(`artifacts/${key}`);
        if (!obj) return new Response("ERR|artifact_not_found\n", { status: 404 });
        return new Response(obj.body, {
          status: 200,
          headers: {
            "content-type": "application/octet-stream",
            "etag": obj.httpEtag,
            "cache-control": "public, max-age=31536000, immutable",
          },
        });
      }
      if (req.method === "PUT") {
        const token = env.ADMIN_TOKEN;
        if (token && req.headers.get("authorization") !== `Bearer ${token}`) {
          return new Response("ERR|unauthorized\n", { status: 401 });
        }
        await env.ARCHIVE.put(`artifacts/${key}`, req.body);
        return new Response(`OK|stored|artifacts/${key}\n`, {
          status: 200,
          headers: { "content-type": "text/plain; charset=utf-8", "x-exit-code": "0" },
        });
      }
      return new Response("ERR|method_not_allowed\n", { status: 405 });
    }

    // Coordinator API & dynamic snapshot routes -> single strongly-consistent Durable Object
    if (path.startsWith("/api/") || path === "/snapshot.txt" || path === "/snapshot_data.js") {
      const id = env.COORDINATOR.idFromName("global");
      const stub = env.COORDINATOR.get(id);
      return stub.fetch(req);
    }

    // Static read-only milestone website (`web/index.html`)
    if (env.ASSETS) {
      return env.ASSETS.fetch(req);
    }

    return new Response("ERR|not_found\n", { status: 404 });
  },
};
