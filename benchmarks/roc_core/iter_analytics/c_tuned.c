#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 600000 + (size_t)extra * 20000;

    uint64_t s = 0x27d4eb2f165667b1ULL + extra * 997ULL;
    uint64_t q1 = 0, idx = 0, taken = 0;
    int64_t groups[64] = {0};
    uint64_t present_mask = 0;

    for (size_t i = 0; i < n; i++) {
        s = s * 6364136223846793005ULL + 1442695040888963407ULL;
        uint64_t group = (s >> 16) & 63ULL;
        int64_t value = (int64_t)((s >> 24) % 4001ULL) - 2000;
        if (((s >> 40) % 5ULL) != 0) {
            groups[group] += value;
            present_mask |= (1ULL << group);
            if (taken < 35000 && value > -1200) {
                if (idx >= 10 && ((idx - 10) & 1ULL) == 0) {
                    int64_t v = value * 3 + (int64_t)group * 5;
                    q1 += (uint64_t)v + (idx % 13ULL);
                    taken++;
                }
                idx++;
            }
        }
    }

    size_t g_len = 0;
    uint64_t q3 = 0;
    for (size_t g = 0; g < 64; g++) {
        if ((present_mask >> g) & 1ULL) {
            g_len++;
            if (groups[g] != 0) q3 += (uint64_t)groups[g] * (uint64_t)(g + 1);
        }
    }

    printf("iter_analytics=%zu:%lld:%zu:%lld\n",
           n,
           (long long)(int64_t)q1,
           g_len,
           (long long)(int64_t)q3);
    return 0;
}
