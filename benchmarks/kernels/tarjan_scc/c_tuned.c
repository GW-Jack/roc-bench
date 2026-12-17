#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    uint32_t disc;
    uint32_t low;
} NodeMeta;

typedef struct {
    uint32_t u;
    uint32_t ei;
} Frame;

static void run_tarjan(const uint32_t * restrict edges, size_t v,
                       uint64_t *out_num, uint64_t *out_max, uint64_t *out_sum_sq) {
    NodeMeta *meta = (NodeMeta *)calloc(v, sizeof(NodeMeta));
    uint8_t *on_stk = (uint8_t *)calloc(v, sizeof(uint8_t));
    uint32_t *tar_stk = (uint32_t *)malloc(v * sizeof(uint32_t));
    Frame *dfs = (Frame *)malloc((v + 1) * sizeof(Frame));
    if (!meta || !on_stk || !tar_stk || !dfs) exit(1);

    uint32_t timer = 0;
    size_t tar_top = 0;
    uint64_t num_sccs = 0, max_scc = 0, sum_sq = 0;

    for (size_t start = 0; start < v; start++) {
        if (meta[start].disc != 0) continue;
        timer++;
        meta[start].disc = meta[start].low = timer;
        tar_stk[tar_top++] = (uint32_t)start;
        on_stk[start] = 1;
        dfs[0] = (Frame){(uint32_t)start, 0};
        size_t dfs_top = 1;

        while (dfs_top > 0) {
            Frame *f = &dfs[dfs_top - 1];
            uint32_t cur = f->u;
            uint32_t ei = f->ei;
            if (ei < 4) {
                f->ei = ei + 1;
                uint32_t nxt = edges[(size_t)cur * 4 + ei];
                uint32_t dn = meta[nxt].disc;
                if (dn == 0) {
                    timer++;
                    meta[nxt].disc = meta[nxt].low = timer;
                    tar_stk[tar_top++] = nxt;
                    on_stk[nxt] = 1;
                    dfs[dfs_top++] = (Frame){nxt, 0};
                } else if (on_stk[nxt]) {
                    if (dn < meta[cur].low) meta[cur].low = dn;
                }
            } else {
                dfs_top--;
                uint32_t lc = meta[cur].low;
                if (dfs_top > 0) {
                    uint32_t par = dfs[dfs_top - 1].u;
                    if (lc < meta[par].low) meta[par].low = lc;
                }
                if (lc == meta[cur].disc) {
                    uint64_t sz = 0;
                    uint32_t w;
                    do {
                        w = tar_stk[--tar_top];
                        on_stk[w] = 0;
                        sz++;
                    } while (w != cur);
                    num_sccs++;
                    if (sz > max_scc) max_scc = sz;
                    sum_sq += sz * sz;
                }
            }
        }
    }

    *out_num = num_sccs;
    *out_max = max_scc;
    *out_sum_sq = sum_sq;
    free(dfs); free(tar_stk); free(on_stk); free(meta);
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t v = 320000 + (size_t)extra * 4000;

    uint32_t *edges = (uint32_t *)malloc(v * 4 * sizeof(uint32_t));
    if (!edges) return 1;

    uint64_t state = 0x3141592653589791ULL + extra * 7919ULL;
    for (size_t u = 0; u < v; u++) {
        for (size_t d = 0; d < 4; d++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            uint64_t r = (state >> 24) % 100ULL;
            size_t dst;
            if (r < 70) {
                size_t off = (size_t)((state >> 16) % 33ULL);
                dst = (u + v + off - 16) % v;
            } else {
                dst = (size_t)((state >> 16) % v);
            }
            edges[u * 4 + d] = (uint32_t)dst;
        }
    }

    uint64_t num_sccs, max_scc, sum_sq;
    run_tarjan(edges, v, &num_sccs, &max_scc, &sum_sq);

    printf("tarjan_scc=%zu:%llu:%llu:%llu\n",
           v, (unsigned long long)num_sccs, (unsigned long long)max_scc, (unsigned long long)sum_sq);
    free(edges);
    return 0;
}
