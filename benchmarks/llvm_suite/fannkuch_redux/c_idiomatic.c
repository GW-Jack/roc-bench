#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 10;
    const uint64_t limit = 3628800ULL - (uint64_t)extra * 1000ULL;

    uint64_t *perm = (uint64_t *)malloc(n * sizeof(uint64_t));
    uint64_t *perm1 = (uint64_t *)malloc(n * sizeof(uint64_t));
    uint64_t *count = (uint64_t *)malloc(n * sizeof(uint64_t));
    if (!perm || !perm1 || !count) return 1;

    for (size_t i = 0; i < n; i++) {
        perm[i] = i;
        perm1[i] = i;
        count[i] = i + 1;
    }

    uint64_t max_flips = 0;
    int64_t checksum = 0;
    uint64_t perm_count = 0;
    size_t r = n;

    while (perm_count < limit) {
        while (r != 1) {
            count[r - 1] = r;
            r--;
        }
        for (size_t i = 0; i < n; i++) perm[i] = perm1[i];

        uint64_t flips = 0;
        uint64_t k = perm[0];
        while (k != 0) {
            size_t lo = 0, hi = (size_t)k;
            while (lo < hi) {
                uint64_t t = perm[lo];
                perm[lo] = perm[hi];
                perm[hi] = t;
                lo++;
                hi--;
            }
            flips++;
            k = perm[0];
        }

        if (flips > max_flips) max_flips = flips;
        if ((perm_count & 1ULL) == 0) checksum += (int64_t)flips;
        else checksum -= (int64_t)flips;
        perm_count++;

        int done = 0;
        for (;;) {
            if (r == n) {
                done = 1;
                break;
            }
            uint64_t perm0 = perm1[0];
            for (size_t j = 0; j < r; j++) perm1[j] = perm1[j + 1];
            perm1[r] = perm0;
            count[r]--;
            if (count[r] > 0) break;
            r++;
        }
        if (done) break;
    }

    printf("fannkuch=%lld:%llu\n", (long long)checksum, (unsigned long long)max_flips);
    free(perm);
    free(perm1);
    free(count);
    return 0;
}
