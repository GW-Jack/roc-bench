#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t v = 30000 + (size_t)extra * 1000;

    // CSR flat storage (tuned C representation)
    uint32_t *row_ptr = (uint32_t *)malloc((v + 1) * sizeof(uint32_t));
    uint32_t *edges = (uint32_t *)malloc(v * 12 * sizeof(uint32_t));
    if (!row_ptr || !edges) return 1;

    uint64_t state = 0x5566778899aabbcdULL + extra * 7919ULL;
    uint32_t pos = 0;
    row_ptr[0] = 0;
    for (size_t u = 0; u < v; u++) {
        size_t deg = 4 + ((u * 7 + 3) % 9);
        for (size_t d = 0; d < deg; d++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            uint64_t w = (state >> 20) % v;
            if (((u + w) % 3ULL) != 0) edges[pos++] = (uint32_t)w;
        }
        row_ptr[u + 1] = pos;
    }

    uint64_t * restrict scores = (uint64_t *)malloc(v * sizeof(uint64_t));
    uint64_t * restrict next = (uint64_t *)malloc(v * sizeof(uint64_t));
    if (!scores || !next) return 1;
    for (size_t i = 0; i < v; i++) scores[i] = (i % 97) + 1;

    for (uint64_t round = 0; round < 8; round++) {
        for (size_t u = 0; u < v; u++) {
            uint32_t s = row_ptr[u], e = row_ptr[u + 1];
            uint64_t acc = scores[u];
            for (uint32_t k = s; k < e; k++) acc += scores[edges[k]];
            next[u] = (acc / (uint64_t)(e - s + 1)) + ((u + round) % 5);
        }
        uint64_t *sw = scores; scores = next; next = sw;
    }

    uint64_t sum = 0, chk = 0;
    for (size_t i = 0; i < v; i++) {
        sum += scores[i];
        chk = chk * 131ULL + scores[i];
    }

    printf("nested_graph_adj=%zu:%u:%llu:%llu\n",
           v, pos, (unsigned long long)sum, (unsigned long long)chk);
    free(next); free(scores); free(edges); free(row_ptr);
    return 0;
}
