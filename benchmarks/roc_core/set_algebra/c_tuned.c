#include <stdint.h>
#include <stdio.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

// 512-bit bitset representation (8 x uint64_t) for domain [0..511]
typedef struct {
    uint64_t w[8];
} BitSet512;

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n_groups = 64;
    const uint64_t n_queries = 900ULL + extra * 30ULL;

    BitSet512 groups[64] = {0};
    uint64_t rng = 0x9e3779b97f4a7c15ULL + extra * 1009ULL;
    uint64_t keys_sum = 0, vals_len_sum = 0;
    for (size_t g = 0; g < n_groups; g++) {
        size_t cnt = 96 + (g & 31);
        for (size_t i = 0; i < cnt; i++) {
            rng = lcg_next(rng);
            uint64_t x = (rng >> 20) & 511ULL;
            groups[g].w[x >> 6] |= (1ULL << (x & 63));
        }
        keys_sum += g;
        for (int k = 0; k < 8; k++) vals_len_sum += (uint64_t)__builtin_popcountll(groups[g].w[k]);
    }

    const uint64_t even_mask = 0x5555555555555555ULL;
    uint64_t union_sum = 0, inter_sum = 0, diff_sum = 0, elem_sum = 0;
    for (uint64_t q = 0; q < n_queries; q++) {
        rng = lcg_next(rng);
        size_t ga = (size_t)((rng >> 16) & 63ULL);
        size_t gb = (size_t)((rng >> 24) & 63ULL);
        size_t gc = (size_t)((rng >> 32) & 63ULL);

        for (int k = 0; k < 8; k++) {
            uint64_t a = groups[ga].w[k];
            uint64_t b = groups[gb].w[k];
            uint64_t c = groups[gc].w[k];
            uint64_t u = a | b;
            uint64_t ei = (u & c) & even_mask;
            uint64_t d = a & ~c;
            union_sum += (uint64_t)__builtin_popcountll(u);
            inter_sum += (uint64_t)__builtin_popcountll(ei);
            diff_sum += (uint64_t)__builtin_popcountll(d);
            uint64_t base = (uint64_t)k * 64ULL;
            while (ei) {
                unsigned bit = (unsigned)__builtin_ctzll(ei);
                elem_sum += base + bit;
                ei &= ei - 1;
            }
        }
    }

    printf("set_algebra=%llu:%llu:%llu:%zu:%llu:%llu:%llu:%llu\n",
           (unsigned long long)n_queries,
           (unsigned long long)keys_sum,
           (unsigned long long)vals_len_sum,
           n_groups,
           (unsigned long long)union_sum,
           (unsigned long long)inter_sum,
           (unsigned long long)diff_sum,
           (unsigned long long)elem_sum);
    return 0;
}
