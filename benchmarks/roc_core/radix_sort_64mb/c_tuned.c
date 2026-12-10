#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

// Single histogram scan computing all 4 8-bit histograms at once, then 4 scatter passes
int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 4000000 + (size_t)extra * 100000;

    uint64_t *restrict a = (uint64_t *)malloc(n * sizeof(uint64_t));
    uint64_t *restrict b = (uint64_t *)malloc(n * sizeof(uint64_t));

    size_t h0[256] = {0}, h1[256] = {0}, h2[256] = {0}, h3[256] = {0};
    uint64_t rng = 0xfeedfacecafebeefULL + extra * 10007ULL;
    for (size_t i = 0; i < n; i++) {
        rng = lcg_next(rng);
        uint64_t v = rng >> 32;
        a[i] = v;
        h0[v & 255u]++;
        h1[(v >> 8) & 255u]++;
        h2[(v >> 16) & 255u]++;
        h3[(v >> 24) & 255u]++;
    }

    size_t s0 = 0, s1 = 0, s2 = 0, s3 = 0;
    for (size_t k = 0; k < 256; k++) {
        size_t c0 = h0[k]; h0[k] = s0; s0 += c0;
        size_t c1 = h1[k]; h1[k] = s1; s1 += c1;
        size_t c2 = h2[k]; h2[k] = s2; s2 += c2;
        size_t c3 = h3[k]; h3[k] = s3; s3 += c3;
    }

    for (size_t i = 0; i < n; i++) { uint64_t v = a[i]; b[h0[v & 255u]++] = v; }
    for (size_t i = 0; i < n; i++) { uint64_t v = b[i]; a[h1[(v >> 8) & 255u]++] = v; }
    for (size_t i = 0; i < n; i++) { uint64_t v = a[i]; b[h2[(v >> 16) & 255u]++] = v; }
    for (size_t i = 0; i < n; i++) { uint64_t v = b[i]; a[h3[(v >> 24) & 255u]++] = v; }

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
