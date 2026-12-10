#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t count_direct(const uint8_t * restrict seq, size_t n, unsigned k,
                             uint64_t query, uint64_t *out_uniq) {
    const size_t sz = 1ULL << (2 * k);
    uint32_t *counts = (uint32_t *)calloc(sz, sizeof(uint32_t));
    if (!counts) exit(1);
    const uint32_t mask = (uint32_t)(sz - 1);
    uint32_t key = 0;
    for (size_t i = 0; i + 1 < k && i < n; i++) {
        key = ((key << 2) | seq[i]) & mask;
    }
    for (size_t i = k - 1; i < n; i++) {
        key = ((key << 2) | seq[i]) & mask;
        counts[key]++;
    }
    uint64_t uniq = 0;
    for (size_t i = 0; i < sz; i++) {
        if (counts[i]) uniq++;
    }
    uint64_t target = counts[query];
    *out_uniq = uniq;
    free(counts);
    return target;
}

static uint64_t pack_bases(const uint8_t *b, size_t len) {
    uint64_t acc = 0;
    for (size_t i = 0; i < len; i++) acc = (acc << 2) | b[i];
    return acc;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 250000 + (size_t)extra * 5000;

    uint8_t *seq = (uint8_t *)malloc(n);
    if (!seq) return 1;
    uint64_t state = 0x1337beefcafe0001ULL + extra * 9973ULL;
    for (size_t i = 0; i < n; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        uint64_t r = (state >> 24) % 100ULL;
        seq[i] = r < 30 ? 0 : (r < 50 ? 1 : (r < 70 ? 2 : 3));
    }

    uint64_t u1, u2, u3, u4, u6, u10;
    const uint8_t q1[] = {0};
    const uint8_t q2[] = {1, 2};
    const uint8_t q3[] = {2, 2, 3};
    const uint8_t q4[] = {2, 2, 3, 0};
    const uint8_t q6[] = {2, 2, 3, 0, 3, 3};
    const uint8_t q10[] = {2, 2, 3, 0, 3, 3, 3, 3, 0, 0};

    uint64_t c1 = count_direct(seq, n, 1, pack_bases(q1, 1), &u1);
    uint64_t c2 = count_direct(seq, n, 2, pack_bases(q2, 2), &u2);
    uint64_t c3 = count_direct(seq, n, 3, pack_bases(q3, 3), &u3);
    uint64_t c4 = count_direct(seq, n, 4, pack_bases(q4, 4), &u4);
    uint64_t c6 = count_direct(seq, n, 6, pack_bases(q6, 6), &u6);
    uint64_t c10 = count_direct(seq, n, 10, pack_bases(q10, 10), &u10);

    printf("k_nucleotide=%zu:%llu:%llu:%llu:%llu:%llu:%llu:%llu\n",
           n,
           (unsigned long long)c1, (unsigned long long)c2,
           (unsigned long long)c3, (unsigned long long)c4,
           (unsigned long long)c6, (unsigned long long)c10,
           (unsigned long long)u10);
    free(seq);
    return 0;
}
