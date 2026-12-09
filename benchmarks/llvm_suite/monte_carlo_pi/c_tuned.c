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
    double acc0 = 0.0, acc1 = 0.0;
    for (uint64_t i = 0; i < n; i += 2) {
        s = xorshift64(s);
        uint64_t a0 = s * 2685821657736338717ULL;
        s = xorshift64(s);
        uint64_t a1 = s * 2685821657736338717ULL;
        s = xorshift64(s);
        uint64_t b0 = s * 2685821657736338717ULL;
        s = xorshift64(s);
        uint64_t b1 = s * 2685821657736338717ULL;

        double x0 = (double)(a0 >> 32) * inv, y0 = (double)(uint32_t)a0 * inv;
        double z0 = (double)(a1 >> 32) * inv, w0 = (double)(uint32_t)a1 * inv;
        double r2_0 = x0 * x0 + y0 * y0 + z0 * z0 + w0 * w0;
        if (r2_0 <= 1.0) { hits++; acc0 += sqrt(1.0 - r2_0); }

        double x1 = (double)(b0 >> 32) * inv, y1 = (double)(uint32_t)b0 * inv;
        double z1 = (double)(b1 >> 32) * inv, w1 = (double)(uint32_t)b1 * inv;
        double r2_1 = x1 * x1 + y1 * y1 + z1 * z1 + w1 * w1;
        if (r2_1 <= 1.0) { hits++; acc1 += sqrt(1.0 - r2_1); }
    }

    double est = 32.0 * ((double)hits / (double)n) + ((acc0 + acc1) / (double)n);
    printf("monte_carlo_pi=%.9f\n", est);
    return 0;
}
