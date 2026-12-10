#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef uint32_t u32x4 __attribute__((vector_size(16)));
typedef uint64_t u64x2 __attribute__((vector_size(16)));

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

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    uint64_t n_blocks = 16384ULL;
    uint64_t n_bytes = n_blocks * 16ULL;
    uint64_t reps = 14ULL + extra;

    uint8_t * restrict frame_a = gen_frame(n_bytes, 0x123456789abcdef0ULL ^ extra);
    uint8_t * restrict frame_b = gen_frame(n_bytes, 0xfedcba9876543211ULL + extra);
    uint8_t * restrict out = (uint8_t *)calloc(n_bytes, 1);
    if (!out) abort();

    static const int32_t w16[8] = {3, -1, 5, -2, 3, -1, 5, -2};
    const u32x4 v_mul32 = {0x9e3779b1u, 0x85ebca77u, 0xc2b2ae3du, 0x27d4eb2fu};
    const u64x2 v_add64 = {0x9e3779b97f4a7c15ULL, 0xbf58476d1ce4e5b9ULL};

    uint64_t sad_total = 0;
    int64_t dot_total = 0;
    u32x4 h32 = {0x13579bdfu, 0x13579bdfu, 0x13579bdfu, 0x13579bdfu};
    u64x2 h64 = {0x2468ace013579bdfULL, 0x2468ace013579bdfULL};

    for (uint64_t r = 0; r < reps; r++) {
        for (uint64_t blk = 0; blk < n_blocks; blk++) {
            const uint8_t * restrict pa = frame_a + blk * 16ULL;
            const uint8_t * restrict pb = frame_b + blk * 16ULL;
            uint8_t * restrict po = out + blk * 16ULL;
            uint32_t sad_blk = 0;
            uint16_t lo[8];
            uint8_t packed[16];
            for (int k = 0; k < 16; k++) {
                uint32_t a = pa[k], b = pb[k];
                sad_blk += a > b ? (a - b) : (b - a);
                uint32_t avg = (a + b + 1u) >> 1;
                uint32_t s = a * 3u + b;
                uint32_t v = (s > avg ? (s - avg) : 0u) >> 2;
                if (k < 8) lo[k] = (uint16_t)v;
                uint8_t pv = v > 255u ? 255u : (uint8_t)v;
                packed[k] = pv;
                po[k] = pv;
            }
            sad_total += sad_blk;
            int32_t dp = 0;
            for (int j = 0; j < 8; j++) dp += (int32_t)lo[j] * w16[j];
            dot_total += dp;

            u32x4 u32v;
            memcpy(&u32v, packed, 16);
            h32 = ((h32 ^ u32v) * v_mul32) + (u32v >> 11);
            u64x2 u64v;
            memcpy(&u64v, &h32, 16);
            h64 = ((h64 + u64v) ^ (u64v >> 19)) + v_add64;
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
