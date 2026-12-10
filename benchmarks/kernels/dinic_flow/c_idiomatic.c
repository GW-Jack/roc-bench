#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    int32_t *head;
    uint32_t *to;
    int64_t *cap;
    int32_t *nxt;
    size_t m;
} Net;

static void add_edge(Net *net, uint32_t u, uint32_t v, int64_t c) {
    int32_t e1 = (int32_t)(net->m++);
    net->to[e1] = v;
    net->cap[e1] = c;
    net->nxt[e1] = net->head[u];
    net->head[u] = e1;

    int32_t e2 = (int32_t)(net->m++);
    net->to[e2] = u;
    net->cap[e2] = 0;
    net->nxt[e2] = net->head[v];
    net->head[v] = e2;
}

static int64_t dfs_push(Net *net, uint32_t u, uint32_t sink, int64_t flow,
                        const int32_t *level, int32_t *ptr) {
    if (u == sink || flow == 0) return flow;
    for (int32_t e = ptr[u]; e >= 0; e = net->nxt[e]) {
        ptr[u] = e;
        uint32_t v = net->to[e];
        int64_t c = net->cap[e];
        if (c > 0 && level[v] == level[u] + 1) {
            int64_t lim = flow < c ? flow : c;
            int64_t pushed = dfs_push(net, v, sink, lim, level, ptr);
            if (pushed > 0) {
                net->cap[e] -= pushed;
                net->cap[e ^ 1] += pushed;
                return pushed;
            }
        }
        ptr[u] = net->nxt[e];
    }
    return 0;
}

static int64_t solve_dinic(Net *net, size_t v_cnt, uint32_t src, uint32_t sink) {
    int32_t *level = (int32_t *)malloc(v_cnt * sizeof(int32_t));
    int32_t *ptr = (int32_t *)malloc(v_cnt * sizeof(int32_t));
    uint32_t *q = (uint32_t *)malloc(v_cnt * sizeof(uint32_t));
    if (!level || !ptr || !q) exit(1);

    int64_t total = 0;
    for (;;) {
        for (size_t i = 0; i < v_cnt; i++) level[i] = -1;
        level[src] = 0;
        q[0] = src;
        size_t qh = 0, qt = 1;
        while (qh < qt) {
            uint32_t u = q[qh++];
            for (int32_t e = net->head[u]; e >= 0; e = net->nxt[e]) {
                if (net->cap[e] > 0) {
                    uint32_t w = net->to[e];
                    if (level[w] < 0) {
                        level[w] = level[u] + 1;
                        q[qt++] = w;
                    }
                }
            }
        }
        if (level[sink] < 0) break;
        for (size_t i = 0; i < v_cnt; i++) ptr[i] = net->head[i];
        for (;;) {
            int64_t pushed = dfs_push(net, src, sink, 1000000000LL, level, ptr);
            if (pushed == 0) break;
            total += pushed;
        }
    }

    free(q); free(ptr); free(level);
    return total;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t reps = 20 + extra;
    const size_t layers = 14, width = 24;
    const size_t v_cnt = 2 + layers * width;
    const uint32_t sink = (uint32_t)(v_cnt - 1);
    const size_t max_e = v_cnt * 12;

    Net net;
    net.head = (int32_t *)malloc(v_cnt * sizeof(int32_t));
    net.to = (uint32_t *)malloc(max_e * sizeof(uint32_t));
    net.cap = (int64_t *)malloc(max_e * sizeof(int64_t));
    net.nxt = (int32_t *)malloc(max_e * sizeof(int32_t));
    if (!net.head || !net.to || !net.cap || !net.nxt) return 1;

    uint64_t state = 0xabcdef0123456789ULL + extra * 7919ULL;
    int64_t total_flow = 0;
    uint64_t chk = 0;

    for (uint64_t r = 0; r < reps; r++) {
        for (size_t i = 0; i < v_cnt; i++) net.head[i] = -1;
        net.m = 0;

        for (size_t j0 = 0; j0 < width; j0++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            int64_t c = (int64_t)(((state >> 24) % 80ULL) + 20);
            add_edge(&net, 0, (uint32_t)(1 + j0), c);
        }
        for (size_t l = 0; l < layers - 1; l++) {
            for (size_t i = 0; i < width; i++) {
                uint32_t u = (uint32_t)(1 + l * width + i);
                for (size_t k = 0; k < 3; k++) {
                    state = state * 6364136223846793005ULL + 1442695040888963407ULL;
                    size_t j = (i + (size_t)((state >> 24) % 5ULL)) % width;
                    int64_t c = (int64_t)(((state >> 16) % 50ULL) + 5);
                    add_edge(&net, u, (uint32_t)(1 + (l + 1) * width + j), c);
                }
                state = state * 6364136223846793005ULL + 1442695040888963407ULL;
                int64_t c_lat = (int64_t)(((state >> 24) % 30ULL) + 1);
                add_edge(&net, u, (uint32_t)(1 + l * width + ((i + 1) % width)), c_lat);
            }
        }
        for (size_t jl = 0; jl < width; jl++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            int64_t c = (int64_t)(((state >> 24) % 80ULL) + 20);
            add_edge(&net, (uint32_t)(1 + (layers - 1) * width + jl), sink, c);
        }

        int64_t f = solve_dinic(&net, v_cnt, 0, sink);
        total_flow += f;
        chk = chk * 131ULL + (uint64_t)f;
    }

    printf("dinic_flow=%llu:%lld:%llu\n",
           (unsigned long long)reps, (long long)total_flow, (unsigned long long)chk);
    free(net.nxt); free(net.cap); free(net.to); free(net.head);
    return 0;
}
