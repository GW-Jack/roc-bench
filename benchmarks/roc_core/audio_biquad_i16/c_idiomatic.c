#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline int16_t clamp_i16(int32_t v) {
    if (v > 32767) return 32767;
    if (v < -32768) return -32768;
    return (int16_t)v;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t samples = 1572864 + (size_t)extra * 32768;
    const size_t dim = 384;
    const uint64_t iters = 432ULL + extra * 16ULL;

    // Stage 1: I16 biquad filter
    int16_t *pcm = (int16_t *)malloc(samples * sizeof(int16_t));
    uint64_t s = 0x1122334455667789ULL + extra * 101ULL;
    for (size_t i = 0; i < samples; i++) {
        s = s * 6364136223846793005ULL + 1442695040888963407ULL;
        pcm[i] = (int16_t)((int32_t)((s >> 32) % 40001ULL) - 20000);
    }

    int32_t x1 = 0, x2 = 0, y1 = 0, y2 = 0;
    int64_t energy = 0;
    uint16_t crc = 0xFFFFu;
    for (size_t i = 0; i < samples; i++) {
        int32_t x0 = (int32_t)pcm[i];
        int32_t acc = 2048 * x0 + 4096 * x1 + 2048 * x2 + 9830 * y1 - 1638 * y2;
        int16_t out_s = clamp_i16(acc >> 14);
        int32_t y0 = (int32_t)out_s;
        x2 = x1; x1 = x0; y2 = y1; y1 = y0;
        energy += (int64_t)y0;
        crc = (uint16_t)(((uint16_t)(crc * 33u) ^ (uint16_t)out_s) + 17u);
    }
    free(pcm);

    // Stage 2: I8 quantized GEMV
    int8_t *weights = (int8_t *)malloc(dim * dim * sizeof(int8_t));
    int8_t *act = (int8_t *)malloc(dim * sizeof(int8_t));
    int8_t *next_act = (int8_t *)malloc(dim * sizeof(int8_t));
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
            const int8_t *row = weights + r * dim;
            int32_t dot = 0;
            for (size_t c = 0; c < dim; c++) {
                dot += (int32_t)row[c] * (int32_t)act[c];
            }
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
