#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t v = 320000 + (size_t)extra * 4000;
    const size_t deg = 4;

    uint32_t *edges = (uint32_t *)malloc(v * deg * sizeof(uint32_t));
    uint32_t *disc = (uint32_t *)calloc(v, sizeof(uint32_t));
    uint32_t *low = (uint32_t *)calloc(v, sizeof(uint32_t));
    uint8_t *on_stk = (uint8_t *)calloc(v, sizeof(uint8_t));
    uint32_t *tar_stk = (uint32_t *)malloc(v * sizeof(uint32_t));
    uint32_t *dfs_u = (uint32_t *)malloc((v + 1) * sizeof(uint32_t));
    uint32_t *dfs_ei = (uint32_t *)malloc((v + 1) * sizeof(uint32_t));
    if (!edges || !disc || !low || !on_stk || !tar_stk || !dfs_u || !dfs_ei) return 1;

    uint64_t state = 0x3141592653589791ULL + extra * 7919ULL;
    for (size_t u = 0; u < v; u++) {
        for (size_t d = 0; d < deg; d++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            uint64_t r = (state >> 24) % 100ULL;
            size_t dst;
            if (r < 70) {
                size_t off = (size_t)((state >> 16) % 33ULL);
                dst = (u + v + off - 16) % v;
            } else {
                dst = (size_t)((state >> 16) % v);
            }
            edges[u * deg + d] = (uint32_t)dst;
        }
    }

    uint32_t timer = 0;
    size_t tar_top = 0;
    uint64_t num_sccs = 0, max_scc = 0, sum_sq = 0;

    for (size_t start = 0; start < v; start++) {
        if (disc[start] != 0) continue;
        timer++;
        disc[start] = low[start] = timer;
        tar_stk[tar_top++] = (uint32_t)start;
        on_stk[start] = 1;

        dfs_u[0] = (uint32_t)start;
        dfs_ei[0] = 0;
        size_t dfs_top = 1;

        while (dfs_top > 0) {
            uint32_t cur = dfs_u[dfs_top - 1];
            uint32_t ei = dfs_ei[dfs_top - 1];
            if (ei < deg) {
                dfs_ei[dfs_top - 1] = ei + 1;
                uint32_t nxt = edges[(size_t)cur * deg + ei];
                uint32_t dn = disc[nxt];
                if (dn == 0) {
                    timer++;
                    disc[nxt] = low[nxt] = timer;
                    tar_stk[tar_top++] = nxt;
                    on_stk[nxt] = 1;
                    dfs_u[dfs_top] = nxt;
                    dfs_ei[dfs_top] = 0;
                    dfs_top++;
                } else if (on_stk[nxt]) {
                    if (dn < low[cur]) low[cur] = dn;
                }
            } else {
                dfs_top--;
                uint32_t lc = low[cur];
                if (dfs_top > 0) {
                    uint32_t par = dfs_u[dfs_top - 1];
                    if (lc < low[par]) low[par] = lc;
                }
                if (lc == disc[cur]) {
                    uint64_t sz = 0;
                    for (;;) {
                        uint32_t w = tar_stk[--tar_top];
                        on_stk[w] = 0;
                        sz++;
                        if (w == cur) break;
                    }
                    num_sccs++;
                    if (sz > max_scc) max_scc = sz;
                    sum_sq += sz * sz;
                }
            }
        }
    }

    printf("tarjan_scc=%zu:%llu:%llu:%llu\n",
           v, (unsigned long long)num_sccs, (unsigned long long)max_scc, (unsigned long long)sum_sq);
    free(dfs_ei); free(dfs_u); free(tar_stk); free(on_stk); free(low); free(disc); free(edges);
    return 0;
}
