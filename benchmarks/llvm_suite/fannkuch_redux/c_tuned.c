#include <stdint.h>
#include <stdio.h>
#include <string.h>

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    enum { N = 10 };
    const uint64_t limit = 3628800ULL - (uint64_t)extra * 1000ULL;

    uint8_t perm[N], perm1[N], count[N];
    for (int i = 0; i < N; i++) {
        perm1[i] = (uint8_t)i;
        count[i] = (uint8_t)(i + 1);
    }

    uint64_t max_flips = 0;
    int64_t checksum = 0;
    uint64_t perm_count = 0;
    int r = N;

    while (perm_count < limit) {
        while (r != 1) {
            count[r - 1] = (uint8_t)r;
            r--;
        }

        uint8_t k = perm1[0];
        uint64_t flips = 0;
        if (k != 0) {
            memcpy(perm, perm1, N);
            do {
                int lo = 0, hi = (int)k;
                do {
                    uint8_t t = perm[lo];
                    perm[lo] = perm[hi];
                    perm[hi] = t;
                    lo++;
                    hi--;
                } while (lo < hi);
                flips++;
                k = perm[0];
            } while (k != 0);
        }

        if (flips > max_flips) max_flips = flips;
        checksum += (perm_count & 1ULL) ? -(int64_t)flips : (int64_t)flips;
        perm_count++;

        for (;;) {
            if (r == N) goto done;
            uint8_t perm0 = perm1[0];
            for (int j = 0; j < r; j++) perm1[j] = perm1[j + 1];
            perm1[r] = perm0;
            if (--count[r] > 0) break;
            r++;
        }
    }
done:
    printf("fannkuch=%lld:%llu\n", (long long)checksum, (unsigned long long)max_flips);
    return 0;
}
