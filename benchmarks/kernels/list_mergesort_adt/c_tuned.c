#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void mergesort_arr(int64_t * restrict a, int64_t * restrict tmp, size_t n) {
    for (size_t width = 1; width < n; width *= 2) {
        for (size_t lo = 0; lo < n; lo += 2 * width) {
            size_t mid = lo + width < n ? lo + width : n;
            size_t hi = lo + 2 * width < n ? lo + 2 * width : n;
            size_t i = lo, j = mid, k = lo;
            while (i < mid && j < hi) {
                if (a[i] <= a[j]) tmp[k++] = a[i++];
                else tmp[k++] = a[j++];
            }
            while (i < mid) tmp[k++] = a[i++];
            while (j < hi) tmp[k++] = a[j++];
        }
        for (size_t i = 0; i < n; i++) a[i] = tmp[i];
    }
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t rounds = 30 + extra;
    const size_t chunk = 4096;

    int64_t buf[4096];
    int64_t tmp[4096];

    uint64_t state = 0x1020304050607081ULL + extra * 6151ULL;
    uint64_t total_kept = 0;
    uint64_t sorted_rounds = 0;
    uint64_t chk = 0;

    for (uint64_t r = 0; r < rounds; r++) {
        size_t m = 0;
        for (size_t i = 0; i < chunk; i++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            int64_t v = ((int64_t)((state >> 20) % 100000ULL) - 50000) * 3 + 1;
            if (v % 5 != 0) buf[m++] = v;
        }
        mergesort_arr(buf, tmp, m);

        int64_t prev = -999999999LL;
        bool ok = true;
        for (size_t i = 0; i < m; i++) {
            if (buf[i] < prev) ok = false;
            prev = buf[i];
            total_kept++;
            chk = chk * 131ULL + (uint64_t)buf[i];
        }
        if (ok) sorted_rounds++;
    }

    printf("list_mergesort_adt=%llu:%llu:%llu:%llu\n",
           (unsigned long long)rounds,
           (unsigned long long)total_kept,
           (unsigned long long)sorted_rounds,
           (unsigned long long)chk);
    return 0;
}
