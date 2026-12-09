#include <math.h>
#include <stdint.h>
#include <stdio.h>

static inline uint64_t xorshift64(uint64_t s) {
    s ^= s >> 12;
    s ^= s << 25;
    s ^= s >> 27;
    return s;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n = 12000000ULL + extra * 250000ULL;
    const double inv = 1.0 / 4294967296.0;

    uint64_t s = 0x9e3779b97f4a7c15ULL + extra * 65537ULL;
    uint64_t hits = 0;
    double acc = 0.0;
    for (uint64_t i = 0; i < n; i++) {
        s = xorshift64(s);
        uint64_t u0 = s * 2685821657736338717ULL;
        double x = (double)(u0 >> 32) * inv;
        double y = (double)(u0 & 0xffffffffULL) * inv;
        s = xorshift64(s);
        uint64_t u1 = s * 2685821657736338717ULL;
        double z = (double)(u1 >> 32) * inv;
        double w = (double)(u1 & 0xffffffffULL) * inv;
        double r2 = x * x + y * y + z * z + w * w;
        if (r2 <= 1.0) {
            hits++;
            acc += sqrt(1.0 - r2);
        }
    }

    double est = 32.0 * ((double)hits / (double)n) + (acc / (double)n);
    printf("monte_carlo_pi=%.9f\n", est);
    return 0;
}
