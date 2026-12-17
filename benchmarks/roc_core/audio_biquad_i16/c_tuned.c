#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline int16_t clamp_i16(int32_t v) {
    return (int16_t)(v > 32767 ? 32767 : (v < -32768 ? -32768 : v));
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t samples = 1572864 + (size_t)extra * 32768;
    const size_t dim = 384;
    const uint64_t iters = 432ULL + extra * 16ULL;

    int32_t x1 = 0, x2 = 0, y1 = 0, y2 = 0;
    int64_t energy = 0;
    uint16_t crc = 0xFFFFu;
    uint64_t s = 0x1122334455667789ULL + extra * 101ULL;
    for (size_t i = 0; i < samples; i++) {
        s = s * 6364136223846793005ULL + 1442695040888963407ULL;
        int32_t x0 = (int32_t)((s >> 32) % 40001ULL) - 20000;
        int32_t acc = 2048 * x0 + 4096 * x1 + 2048 * x2 + 9830 * y1 - 1638 * y2;
        int16_t out_s = clamp_i16(acc >> 14);
        int32_t y0 = (int32_t)out_s;
        x2 = x1; x1 = x0; y2 = y1; y1 = y0;
        energy += (int64_t)y0;
        crc = (uint16_t)(((uint16_t)(crc * 33u) ^ (uint16_t)out_s) + 17u);
    }

    int8_t *restrict weights = (int8_t *)malloc(dim * dim * sizeof(int8_t));
    int8_t *restrict act = (int8_t *)malloc(dim * sizeof(int8_t));
    int8_t *restrict next_act = (int8_t *)malloc(dim * sizeof(int8_t));
    s = 0x9988776655443321ULL + extra * 211ULL;
    for (size_t i = 0; i < dim * dim; i++) {
        s = s * 6364136223846793005ULL + 1442695040888963407ULL;
        weights[i] = (int8_t)((int32_t)((s >> 40) % 255ULL) - 127);
    }
    for (size_t i = 0; i < dim; i++) {
        s = s * 6364136223846793005ULL + 1442695040888963407ULL;
        act[i] = (int8_t)((int32_t)((s >> 40) % 255ULL) - 127);
    }

    int64_t qsum = 0;
    for (uint64_t it = 0; it < iters; it++) {
        for (size_t r = 0; r < dim; r++) {
            const int8_t *restrict row = weights + r * dim;
            int32_t dot0 = 0, dot1 = 0, dot2 = 0, dot3 = 0;
            for (size_t c = 0; c < dim; c += 4) {
                dot0 += (int32_t)row[c] * (int32_t)act[c];
                dot1 += (int32_t)row[c + 1] * (int32_t)act[c + 1];
                dot2 += (int32_t)row[c + 2] * (int32_t)act[c + 2];
                dot3 += (int32_t)row[c + 3] * (int32_t)act[c + 3];
            }
            int32_t dot = dot0 + dot1 + dot2 + dot3;
            qsum += (int64_t)dot;
            int32_t q = dot >> 9;
            next_act[r] = (int8_t)(q > 127 ? 127 : (q < -127 ? -127 : q));
        }
        int8_t *tmp = act; act = next_act; next_act = tmp;
    }

    printf("audio_biquad_i16=%zu:%llu:%lld:%u:%lld\n",
           samples,
           (unsigned long long)iters,
           (long long)energy,
           (unsigned)crc,
           (long long)qsum);

    free(weights);
    free(act);
    free(next_act);
    return 0;
}
