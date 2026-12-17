#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    uint64_t ts;
    uint64_t group;
    int64_t value;
    bool ok;
} Sample;

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 600000 + (size_t)extra * 20000;

    Sample *samples = (Sample *)malloc(n * sizeof(Sample));
    uint64_t s = 0x27d4eb2f165667b1ULL + extra * 997ULL;
    for (size_t i = 0; i < n; i++) {
        s = s * 6364136223846793005ULL + 1442695040888963407ULL;
        samples[i].ts = (uint64_t)i;
        samples[i].group = (s >> 16) % 64ULL;
        samples[i].value = (int64_t)((s >> 24) % 4001ULL) - 2000;
        samples[i].ok = ((s >> 40) % 5ULL) != 0;
    }

    // Query 1: keep_if -> map -> with_index -> drop_first(10) -> step_by(2) -> take_first(35000) -> fold
    uint64_t q1 = 0;
    uint64_t idx = 0, taken = 0;
    for (size_t i = 0; i < n && taken < 35000; i++) {
        if (samples[i].ok && samples[i].value > -1200) {
            int64_t v = samples[i].value * 3 + (int64_t)samples[i].group * 5;
            if (idx >= 10 && ((idx - 10) % 2) == 0) {
                q1 += (uint64_t)v + (idx % 13ULL);
                taken++;
            }
            idx++;
        }
    }

    // Query 2: group-by sum
    int64_t groups[64] = {0};
    bool present[64] = {false};
    for (size_t i = 0; i < n; i++) {
        if (samples[i].ok) {
            uint64_t g = samples[i].group;
            groups[g] += samples[i].value;
            present[g] = true;
        }
    }

    size_t g_len = 0;
    uint64_t q3 = 0;
    for (size_t g = 0; g < 64; g++) {
        if (present[g]) {
            g_len++;
            if (groups[g] != 0) {
                q3 += (uint64_t)groups[g] * (uint64_t)(g + 1);
            }
        }
    }

    printf("iter_analytics=%zu:%lld:%zu:%lld\n",
           n,
           (long long)(int64_t)q1,
           g_len,
           (long long)(int64_t)q3);
    free(samples);
    return 0;
}
