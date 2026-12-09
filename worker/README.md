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

# Publish a ReleaseFast main binary (zstd-compressed, 32 MiB multipart, BLAKE3-deduped).
# This also states the opt level the fleet builds benchmarks with for main (default speed).
./roc-bench --opt native bin publish main --compiler ../roc/zig-out/bin/roc

# A binary is for the target of the machine that publishes it. Publish main, and each
# variant (by id), once from a machine of every target that should measure it:
./roc-bench bin publish main --compiler /path/to/linux/roc    # run on a Linux worker
./roc-bench bin publish 7 --compiler /path/to/linux/roc

# List published binaries
./roc-bench bin ls

# Any agent or worker fetches & verifies automatically (~5s cold, <0.5s cached):
MAIN_ROC=$(./roc-bench bin path main)
./roc-bench repro --compiler ./zig-out/bin/roc --repo collatz_400k
```

A variant with published binaries is run from them and from nothing else, so every machine
measures the same compiler: a worker is not offered a variant that has no binary for its
target (`IDLE|no_binary_of_main_for_this_worker` when that variant is `main`). A variant with
no published binary at all (`try --local-only`) is a path on its author's own machine.

## Reset

Nothing registered with the coordinator or measured through it can be removed one at a time.
`coordinator reset` clears it all: measurements, benchmarks, workers, every variant but
`main`, and those variants' binaries in R2. `main`, its binaries, the milestone, the pass
audits and the event log stay; with `--main`, `main` too goes back to an unpublished compiler
at `speed`, which is how to give a coordinator a different `main`.

```bash
./roc-bench coordinator reset           # counts what would go, changes nothing
./roc-bench coordinator reset --yes     # does it; it cannot be undone
```

It needs the admin token, and a coordinator deployed without one refuses it. The store's
portable log is written to `backups/pre-reset-<time>.log` in R2 first.

## Workers

A worker needs a checkout of this repository, since benchmarks are registered by their path
in it, and runs from its root:

```bash
./roc-bench worker init --name my-box --trust all-cloud-sandbox
./roc-bench worker start --worker-id <id> --max-jobs 50 --pairs 5
```

On Linux it also needs `clang` with the C library's development files (`libc6-dev` or
`glibc-devel`), `ar`, `zstd` and GNU `/usr/bin/time`. Benchmarks are built for the glibc
target and linked against the machine's own C library, the one their C baselines link.
Hardware counters are read with `perf stat` where it is permitted and reported as zero
where it is not.

## Run the Coordinator Locally

`wrangler dev --local` runs this Worker, its Durable Object and an R2 bucket on one machine,
with nothing deployed. It is how to try a fleet of several machines, or a virtual machine,
before deploying:

```bash
cd worker
npx wrangler dev --local --port 8787 --var ADMIN_TOKEN:dev-admin --var UPLOAD_TOKEN:dev-upload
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
