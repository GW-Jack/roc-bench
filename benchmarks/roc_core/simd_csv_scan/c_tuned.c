#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef uint8_t u8x16 __attribute__((vector_size(16)));

static inline uint16_t vec_bitmask(u8x16 m) {
    uint16_t mask = 0;
    for (int k = 0; k < 16; k++) {
        mask |= (uint16_t)(((m[k] >> 7) & 1u) << k);
    }
    return mask;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    uint64_t n_blocks = 131072ULL + extra * 1024ULL;
    uint64_t n_bytes = n_blocks * 16ULL;

    static const char alphabet[32] = "0123456789abcdef,:\"\n xyz_+-*/=;|";
    static const uint8_t lut[16] = {3, 7, 1, 11, 5, 13, 2, 17, 4, 19, 6, 23, 8, 29, 9, 31};
    static const u8x16 v_ref = {65, 66, 67, 68, 69, 70, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57};
    const u8x16 v_comma = (u8x16){44,44,44,44,44,44,44,44,44,44,44,44,44,44,44,44};
    const u8x16 v_nl    = (u8x16){10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10};
    const u8x16 v_quote = (u8x16){34,34,34,34,34,34,34,34,34,34,34,34,34,34,34,34};
    const u8x16 v_colon = (u8x16){58,58,58,58,58,58,58,58,58,58,58,58,58,58,58,58};
    const u8x16 v_a     = (u8x16){97,97,97,97,97,97,97,97,97,97,97,97,97,97,97,97};
    const u8x16 v_z     = (u8x16){122,122,122,122,122,122,122,122,122,122,122,122,122,122,122,122};
    const u8x16 v_32    = (u8x16){32,32,32,32,32,32,32,32,32,32,32,32,32,32,32,32};

    uint8_t *buf = (uint8_t *)malloc(n_bytes);
    if (!buf) abort();
    uint64_t rng = 0x9e3779b97f4a7c15ULL;
    for (uint64_t i = 0; i < n_bytes; i++) {
        rng = rng * 6364136223846793005ULL + 1442695040888963407ULL;
        buf[i] = (uint8_t)alphabet[rng >> 59];
    }

    uint64_t commas = 0, newlines = 0, quotes = 0, struct_hash = 0, cls_sum = 0, sad_sum = 0;
    for (uint64_t rep = 0; rep < 6; rep++) {
        for (uint64_t blk = 0; blk < n_blocks; blk++) {
            u8x16 v;
            memcpy(&v, buf + blk * 16ULL, 16);
            u8x16 mc = (u8x16)(v == v_comma);
            u8x16 mn = (u8x16)(v == v_nl);
            u8x16 mq = (u8x16)(v == v_quote);
            u8x16 mcol = (u8x16)(v == v_colon);
            uint16_t bm_c = vec_bitmask(mc);
            uint16_t bm_n = vec_bitmask(mn);
            uint16_t bm_q = vec_bitmask(mq);
            uint16_t bm_s = vec_bitmask(mc | mn | mq | mcol);
            commas += (uint64_t)__builtin_popcount(bm_c);
            newlines += (uint64_t)__builtin_popcount(bm_n);
            quotes += (uint64_t)__builtin_popcount(bm_q);
            struct_hash ^= ((uint64_t)bm_s * (blk + 1ULL)) + ((uint64_t)bm_c << 17);

            u8x16 is_lo = (u8x16)((v >= v_a) & (v <= v_z));
            u8x16 up = (is_lo & (v - v_32)) | (~is_lo & v);
            uint32_t csum = 0, ssum = 0;
            for (int k = 0; k < 16; k++) {
                csum += lut[v[k] & 0x0Fu];
                int d = (int)up[k] - (int)v_ref[k];
                ssum += (uint32_t)(d < 0 ? -d : d);
            }
            cls_sum += csum;
            sad_sum += ssum;
        }
    }

    printf("simd_csv_scan=%llu:%llu:%llu:%llu:%llu:%llu\n",
           (unsigned long long)commas, (unsigned long long)newlines,
           (unsigned long long)quotes, (unsigned long long)struct_hash,
           (unsigned long long)cls_sum, (unsigned long long)sad_sum);
    free(buf);
    return 0;
}
