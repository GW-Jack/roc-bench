#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

static void radix_pass(const uint64_t *src, uint64_t *dst, size_t n, unsigned shift) {
    size_t counts[256] = {0};
    for (size_t i = 0; i < n; i++) {
        counts[(src[i] >> shift) & 255u]++;
    }
    size_t off[256];
    size_t sum = 0;
    for (size_t b = 0; b < 256; b++) {
        off[b] = sum;
        sum += counts[b];
    }
    for (size_t i = 0; i < n; i++) {
        uint64_t v = src[i];
        dst[off[(v >> shift) & 255u]++] = v;
    }
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 4000000 + (size_t)extra * 100000;

    uint64_t *a = (uint64_t *)malloc(n * sizeof(uint64_t));
    uint64_t *b = (uint64_t *)malloc(n * sizeof(uint64_t));

    uint64_t rng = 0xfeedfacecafebeefULL + extra * 10007ULL;
    for (size_t i = 0; i < n; i++) {
        rng = lcg_next(rng);
        a[i] = rng >> 32;
    }

    radix_pass(a, b, n, 0);
    radix_pass(b, a, n, 8);
    radix_pass(a, b, n, 16);
    radix_pass(b, a, n, 24);

    uint64_t sorted_ok = 1, prev = 0, chk = 0;
    for (size_t k = 0; k < n; k++) {
        uint64_t v = a[k];
        if (k > 0 && v < prev) sorted_ok = 0;
        prev = v;
        if ((k & 1023) == 0) chk = chk * 131ULL + v;
    }

    printf("radix_sort_64mb=%zu:%llu:%llu:%llu:%llu\n",
           n,
           (unsigned long long)sorted_ok,
           (unsigned long long)a[0],
           (unsigned long long)a[n - 1],
           (unsigned long long)chk);

    free(a);
    free(b);
    return 0;
}
