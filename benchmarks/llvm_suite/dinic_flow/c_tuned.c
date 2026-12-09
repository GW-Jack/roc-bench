#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    int32_t to;
    int32_t nxt;
    int32_t cap;
} Edge;

typedef struct {
    int32_t head[512];
    Edge edges[4096];
    int32_t m;
} FastNet;

static inline void add_edge(FastNet *net, int32_t u, int32_t v, int32_t c) {
    int32_t e1 = net->m++;
    net->edges[e1] = (Edge){v, net->head[u], c};
    net->head[u] = e1;
    int32_t e2 = net->m++;
    net->edges[e2] = (Edge){u, net->head[v], 0};
    net->head[v] = e2;
}

static int32_t dfs_push(FastNet * restrict net, int32_t u, int32_t sink, int32_t flow,
                        const int32_t * restrict level, int32_t * restrict ptr) {
    if (u == sink || flow == 0) return flow;
    int32_t total_pushed = 0;
    for (int32_t e = ptr[u]; e >= 0; e = net->edges[e].nxt) {
        ptr[u] = e;
        int32_t c = net->edges[e].cap;
        int32_t v = net->edges[e].to;
        if (c > 0 && level[v] == level[u] + 1) {
            int32_t lim = (flow - total_pushed) < c ? (flow - total_pushed) : c;
            int32_t pushed = dfs_push(net, v, sink, lim, level, ptr);
            if (pushed > 0) {
                net->edges[e].cap -= pushed;
                net->edges[e ^ 1].cap += pushed;
                total_pushed += pushed;
                if (total_pushed == flow) return total_pushed;
            }
        }
    }
    ptr[u] = -1;
    return total_pushed;
}

static int64_t solve_dinic(FastNet *net, int32_t v_cnt, int32_t src, int32_t sink) {
    int32_t level[512], ptr[512], q[512];
    int64_t total = 0;
    for (;;) {
        for (int32_t i = 0; i < v_cnt; i++) level[i] = -1;
        level[src] = 0;
        q[0] = src;
        int32_t qh = 0, qt = 1;
        while (qh < qt) {
            int32_t u = q[qh++];
            int32_t lu = level[u] + 1;
            for (int32_t e = net->head[u]; e >= 0; e = net->edges[e].nxt) {
                if (net->edges[e].cap > 0) {
                    int32_t w = net->edges[e].to;
                    if (level[w] < 0) {
                        level[w] = lu;
                        q[qt++] = w;
                    }
                }
            }
        }
        if (level[sink] < 0) break;
        memcpy(ptr, net->head, (size_t)v_cnt * sizeof(int32_t));
        total += dfs_push(net, src, sink, 1000000000, level, ptr);
    }
    return total;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t reps = 20 + extra;
    const size_t layers = 14, width = 24;
    const int32_t v_cnt = (int32_t)(2 + layers * width);
    const int32_t sink = v_cnt - 1;

    FastNet net;
    uint64_t state = 0xabcdef0123456789ULL + extra * 7919ULL;
    int64_t total_flow = 0;
    uint64_t chk = 0;

    for (uint64_t r = 0; r < reps; r++) {
        for (int32_t i = 0; i < v_cnt; i++) net.head[i] = -1;
        net.m = 0;

        for (size_t j0 = 0; j0 < width; j0++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            int32_t c = (int32_t)(((state >> 24) % 80ULL) + 20);
            add_edge(&net, 0, (int32_t)(1 + j0), c);
        }
        for (size_t l = 0; l < layers - 1; l++) {
            for (size_t i = 0; i < width; i++) {
                int32_t u = (int32_t)(1 + l * width + i);
                for (size_t k = 0; k < 3; k++) {
                    state = state * 6364136223846793005ULL + 1442695040888963407ULL;
                    size_t j = (i + (size_t)((state >> 24) % 5ULL)) % width;
                    int32_t c = (int32_t)(((state >> 16) % 50ULL) + 5);
                    add_edge(&net, u, (int32_t)(1 + (l + 1) * width + j), c);
                }
                state = state * 6364136223846793005ULL + 1442695040888963407ULL;
                int32_t c_lat = (int32_t)(((state >> 24) % 30ULL) + 1);
                add_edge(&net, u, (int32_t)(1 + l * width + ((i + 1) % width)), c_lat);
            }
        }
        for (size_t jl = 0; jl < width; jl++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            int32_t c = (int32_t)(((state >> 24) % 80ULL) + 20);
            add_edge(&net, (int32_t)(1 + (layers - 1) * width + jl), sink, c);
        }

        int64_t f = solve_dinic(&net, v_cnt, 0, sink);
        total_flow += f;
        chk = chk * 131ULL + (uint64_t)f;
    }

    printf("dinic_flow=%llu:%lld:%llu\n",
           (unsigned long long)reps, (long long)total_flow, (unsigned long long)chk);
    return 0;
}
