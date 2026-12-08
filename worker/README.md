# roc-bench Cloudflare Worker Coordinator

Runs the `roc-bench` Coordinator globally on Cloudflare Workers using:

- **Embedded SQLite Durable Object (`CoordinatorDO`)**: single-writer strongly consistent store for observations, leases, variants, repos, workers, events, and active milestone.
- **Pure-Roc Manifold Engine (`src/engine.wasm`, ~305 KB)**: compiled straight from `engine_wasm.roc` + `sim/EngineCore.roc` via `roc build --target=wasm32 --opt=speed` — exact byte-for-byte parity with the native engine.
- **Cloudflare Static Assets**: serves `../web/index.html` at `/` and cached `/snapshot.txt` / `/snapshot_data.js`.
- **Optional Cloudflare R2 (`ARCHIVE`)**: zero-egress archive for append-only `evidence.log` + `snapshot.txt` backups and signed `ReleaseFast` compiler binaries (`/api/artifacts/<blake3>`).

## Rebuild `engine.wasm`

```bash
cd worker
./build-wasm.sh
```

## Local Verification (no Cloudflare account required)

```bash
cd worker
node ./test_local.mjs
```

## Prebuilt Compiler Binaries (Cloudflare R2, \$0 egress)

The Worker binds `ARCHIVE` (`roc-bench-archive` R2 bucket) with a 14-day lifecycle rule expiring `artifacts/try/` drafts while keeping `artifacts/keep/` (`main` and promoted PRs).

```bash
export ROC_BENCH_URL="https://roc-bench-coordinator.<your-subdomain>.workers.dev"

# Save admin/upload tokens once (~/.config/roc-bench/credentials, mode 0600)
./roc-bench auth set --admin "$ADMIN_TOKEN" --upload "$UPLOAD_TOKEN"

# Publish a ReleaseFast main binary (zstd-compressed, 32 MiB multipart, BLAKE3-deduped)
./roc-bench bin publish main --compiler ../roc/zig-out/bin/roc

# List published binaries
./roc-bench bin ls

# Any agent or worker fetches & verifies automatically (~5s cold, <0.5s cached):
MAIN_ROC=$(./roc-bench bin path main)
./roc-bench repro --compiler ./zig-out/bin/roc --repo collatz_400k
```

## Deploy to Cloudflare

1. Install Wrangler & sign in:
   ```bash
   cd worker
   npm install
   npx wrangler login
   ```
2. (Optional) Create an R2 bucket for log backups & signed compiler binaries, and uncomment `[[r2_buckets]]` in `wrangler.toml`:
   ```bash
   npx wrangler r2 bucket create roc-bench-archive
   ```
3. (Optional) Set an admin bearer token for `/api/variants/approve`, `/api/milestone/set`, and `PUT /api/artifacts/*`:
   ```bash
   npx wrangler secret put ADMIN_TOKEN
   ```
4. Deploy:
   ```bash
   npx wrangler deploy
   ```
5. Point any `roc-bench` CLI or worker at the deployed URL:
   ```bash
   export ROC_BENCH_URL="https://roc-bench-coordinator.<your-subdomain>.workers.dev"
   ./roc-bench gaps
   ```

> **Plan note:** Workers Free caps CPU time at 10 ms/request, which is fine for small logs and cached reads, while **Workers Paid (\$5/mo)** raises the limit to 30 s/request and includes Durable Objects SQLite + 10M requests/month.
