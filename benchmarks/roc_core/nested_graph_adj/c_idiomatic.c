#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    uint64_t *data;
    size_t len;
} Adj;

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t v = 30000 + (size_t)extra * 1000;

    Adj *graph = (Adj *)malloc(v * sizeof(Adj));
    Adj *filtered = (Adj *)malloc(v * sizeof(Adj));
    if (!graph || !filtered) return 1;

    uint64_t state = 0x5566778899aabbcdULL + extra * 7919ULL;
    for (size_t u = 0; u < v; u++) {
        size_t deg = 4 + ((u * 7 + 3) % 9);
        graph[u].data = (uint64_t *)malloc(deg * sizeof(uint64_t));
        if (!graph[u].data) return 1;
        graph[u].len = deg;
        for (size_t d = 0; d < deg; d++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            graph[u].data[d] = (state >> 20) % v;
        }
    }

    uint64_t kept_edges = 0;
    for (size_t u = 0; u < v; u++) {
        size_t deg = graph[u].len;
        filtered[u].data = (uint64_t *)malloc(deg * sizeof(uint64_t));
        if (!filtered[u].data) return 1;
        size_t k = 0;
        for (size_t d = 0; d < deg; d++) {
            uint64_t w = graph[u].data[d];
            if (((u + w) % 3ULL) != 0) filtered[u].data[k++] = w;
        }
        filtered[u].len = k;
        kept_edges += k;
    }

    uint64_t *scores = (uint64_t *)malloc(v * sizeof(uint64_t));
    uint64_t *next = (uint64_t *)malloc(v * sizeof(uint64_t));
    if (!scores || !next) return 1;
    for (size_t i = 0; i < v; i++) scores[i] = (i % 97) + 1;

    for (uint64_t round = 0; round < 8; round++) {
        for (size_t u = 0; u < v; u++) {
            size_t deg = filtered[u].len;
            uint64_t acc = scores[u];
            const uint64_t *nbrs = filtered[u].data;
            for (size_t k = 0; k < deg; k++) acc += scores[nbrs[k]];
            next[u] = (acc / (deg + 1)) + ((u + round) % 5);
        }
        uint64_t *sw = scores; scores = next; next = sw;
    }

    uint64_t sum = 0, chk = 0;
    for (size_t i = 0; i < v; i++) {
        sum += scores[i];
        chk = chk * 131ULL + scores[i];
    }

    printf("nested_graph_adj=%zu:%llu:%llu:%llu\n",
           v, (unsigned long long)kept_edges, (unsigned long long)sum, (unsigned long long)chk);

    free(next); free(scores);
    for (size_t u = 0; u < v; u++) { free(filtered[u].data); free(graph[u].data); }
    free(filtered); free(graph);
    return 0;
}
