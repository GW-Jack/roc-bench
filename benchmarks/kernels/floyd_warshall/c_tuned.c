#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void floyd_kernel(int64_t * restrict dist, size_t n) {
    for (size_t k = 0; k < n; k++) {
        const int64_t * restrict k_ptr = dist + k * n;
        for (size_t i = 0; i < n; i++) {
            int64_t * restrict i_ptr = dist + i * n;
            const int64_t dik = i_ptr[k];
            for (size_t j = 0; j < n; j++) {
                const int64_t cand = dik + k_ptr[j];
                const int64_t cur = i_ptr[j];
                i_ptr[j] = cand < cur ? cand : cur;
            }
        }
    }
}

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 384 + extra * 8;
    const size_t total = n * n;

    int64_t *dist = (int64_t *)malloc(total * sizeof(int64_t));
    if (!dist) return 1;

    for (size_t i = 0; i < n; i++) {
        for (size_t j = 0; j < n; j++) {
            int64_t v;
            if (i == j) {
                v = 0;
            } else if ((i + j) % 13 == 0 || (i + j) % 7 == 0 || (i + j) % 11 == 0) {
                v = 999;
            } else {
                v = (int64_t)((i * j) % 7 + 1);
            }
            dist[i * n + j] = v;
        }
    }

    floyd_kernel(dist, n);

    int64_t sum = 0;
    uint64_t chk = 0;
    for (size_t idx = 0; idx < total; idx++) {
        int64_t v = dist[idx];
        sum += v;
        chk = chk * 131ULL + (uint64_t)v;
    }

    printf("floyd_warshall=%zu:%lld:%llu\n", n, (long long)sum, (unsigned long long)chk);
    free(dist);
    return 0;
}
