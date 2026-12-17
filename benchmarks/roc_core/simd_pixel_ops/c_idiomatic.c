#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint8_t *gen_frame(uint64_t n_bytes, uint64_t seed) {
    uint8_t *buf = (uint8_t *)malloc(n_bytes);
    if (!buf) abort();
    uint64_t rng = seed;
    for (uint64_t i = 0; i < n_bytes; i++) {
        rng = rng * 6364136223846793005ULL + 1442695040888963407ULL;
        buf[i] = (uint8_t)(rng >> 56);
    }
    return buf;
}

static inline uint16_t sat_add16(uint16_t a, uint16_t b) {
    uint32_t s = (uint32_t)a + (uint32_t)b;
    return s > 65535u ? 65535u : (uint16_t)s;
}

static inline uint16_t sat_sub16(uint16_t a, uint16_t b) {
    return a > b ? (uint16_t)(a - b) : 0u;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    uint64_t n_blocks = 16384ULL;
    uint64_t n_bytes = n_blocks * 16ULL;
    uint64_t reps = 80ULL + extra * 2ULL;

    uint8_t *frame_a = gen_frame(n_bytes, 0x123456789abcdef0ULL ^ extra);
    uint8_t *frame_b = gen_frame(n_bytes, 0xfedcba9876543211ULL + extra);
    uint8_t *out = (uint8_t *)calloc(n_bytes, 1);
    if (!out) abort();

    static const int16_t w16[8] = {3, -1, 5, -2, 3, -1, 5, -2};
    static const uint32_t mul32[4] = {0x9e3779b1u, 0x85ebca77u, 0xc2b2ae3du, 0x27d4eb2fu};
    static const uint64_t add64[2] = {0x9e3779b97f4a7c15ULL, 0xbf58476d1ce4e5b9ULL};

    uint64_t sad_total = 0;
    int64_t dot_total = 0;
    uint32_t h32[4] = {0x13579bdfu, 0x13579bdfu, 0x13579bdfu, 0x13579bdfu};
    uint64_t h64[2] = {0x2468ace013579bdfULL, 0x2468ace013579bdfULL};

    for (uint64_t r = 0; r < reps; r++) {
        for (uint64_t blk = 0; blk < n_blocks; blk++) {
            uint64_t off = blk * 16ULL;
            uint16_t lo[8];
            uint8_t packed[16];
            for (int k = 0; k < 16; k++) {
                uint8_t a = frame_a[off + k];
                uint8_t b = frame_b[off + k];
                int d = (int)a - (int)b;
                sad_total += (uint64_t)(d < 0 ? -d : d);
                uint8_t avg = (uint8_t)(((uint32_t)a + (uint32_t)b + 1u) >> 1);
                uint16_t v = (uint16_t)(sat_sub16(sat_add16((uint16_t)(a * 3u), b), avg) >> 2);
                if (k < 8) lo[k] = v;
                packed[k] = v > 255u ? 255u : (uint8_t)v;
                out[off + k] = packed[k];
            }
            for (int j = 0; j < 4; j++) {
                int32_t dp = (int32_t)(int16_t)lo[2 * j] * (int32_t)w16[2 * j]
                           + (int32_t)(int16_t)lo[2 * j + 1] * (int32_t)w16[2 * j + 1];
                dot_total += (int64_t)dp;
            }
            uint32_t u32v[4];
            memcpy(u32v, packed, 16);
            for (int j = 0; j < 4; j++) {
                h32[j] = ((h32[j] ^ u32v[j]) * mul32[j]) + (u32v[j] >> 11);
            }
            uint64_t u64v[2];
            memcpy(u64v, h32, 16);
            for (int j = 0; j < 2; j++) {
                h64[j] = ((h64[j] + u64v[j]) ^ (u64v[j] >> 19)) + add64[j];
            }
        }
    }

    uint64_t out_sum = 0;
    for (uint64_t i = 0; i < n_bytes; i++) out_sum += out[i];
    uint64_t sum32 = (uint64_t)h32[0] + h32[1] + h32[2] + h32[3];
    uint64_t digest = (h64[0] + h64[1]) ^ sum32;
    printf("simd_pixel_ops=%llu:%lld:%llu:%llu\n",
           (unsigned long long)sad_total, (long long)dot_total,
           (unsigned long long)out_sum, (unsigned long long)digest);
    free(frame_a);
    free(frame_b);
    free(out);
    return 0;
}
