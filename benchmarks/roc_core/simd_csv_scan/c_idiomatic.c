#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t popcnt16(uint16_t x) {
    return (uint64_t)__builtin_popcount((unsigned int)x);
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    uint64_t n_blocks = 131072ULL + extra * 1024ULL;
    uint64_t n_bytes = n_blocks * 16ULL;

    static const char alphabet[32] = "0123456789abcdef,:\"\n xyz_+-*/=;|";
    static const uint8_t lut[16] = {3, 7, 1, 11, 5, 13, 2, 17, 4, 19, 6, 23, 8, 29, 9, 31};
    static const uint8_t ref[16] = {65, 66, 67, 68, 69, 70, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57};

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
            const uint8_t *p = buf + blk * 16ULL;
            uint16_t bm_comma = 0, bm_nl = 0, bm_quote = 0, bm_struct = 0;
            uint64_t csum = 0, ssum = 0;
            for (int k = 0; k < 16; k++) {
                uint8_t b = p[k];
                uint16_t bit = (uint16_t)(1u << k);
                if (b == ',') { bm_comma |= bit; bm_struct |= bit; }
                if (b == '\n') { bm_nl |= bit; bm_struct |= bit; }
                if (b == '"') { bm_quote |= bit; bm_struct |= bit; }
                if (b == ':') { bm_struct |= bit; }
                csum += lut[b & 0x0Fu];
                uint8_t up = (b >= 'a' && b <= 'z') ? (uint8_t)(b - 32u) : b;
                int diff = (int)up - (int)ref[k];
                ssum += (uint64_t)(diff < 0 ? -diff : diff);
            }
            commas += popcnt16(bm_comma);
            newlines += popcnt16(bm_nl);
            quotes += popcnt16(bm_quote);
            struct_hash ^= ((uint64_t)bm_struct * (blk + 1ULL)) + ((uint64_t)bm_comma << 17);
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
