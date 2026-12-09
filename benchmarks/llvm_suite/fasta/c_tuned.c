#include <stdint.h>
#include <stdio.h>

static uint64_t gen_lookup(size_t n, const uint8_t *syms, const double *probs, size_t len,
                           uint64_t *seed, uint64_t chk) {
    /* Exact 139968-entry lookup table for O(1) random nucleotide mapping. */
    uint8_t lut[139968];
    for (uint32_t s = 0; s < 139968; s++) {
        double r = (double)s / 139968.0;
        size_t j = 0;
        while (j + 1 < len && r >= probs[j]) j++;
        lut[s] = syms[j];
    }
    uint32_t s = (uint32_t)(*seed);
    for (size_t i = 0; i < n; i++) {
        s = (s * 3877U + 29573U) % 139968U;
        chk = chk * 131ULL + (uint64_t)lut[s];
    }
    *seed = (uint64_t)s;
    return chk;
}

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 400000 + extra * 1000;

    static const uint8_t iub_syms[15] = {97, 99, 103, 116, 66, 68, 72, 75, 77, 78, 82, 83, 86, 87, 89};
    static const double iub_probs[15] = {
        0.27, 0.39, 0.51, 0.78, 0.80, 0.82, 0.84, 0.86, 0.88, 0.90, 0.92, 0.94, 0.96, 0.98, 1.00
    };
    static const uint8_t homo_syms[4] = {97, 99, 103, 116};
    static const double homo_probs[4] = {
        0.3029549426680, 0.5009432431601, 0.6984903427055, 1.0000000000000
    };

    uint64_t seed = 42, chk = 0;
    chk = gen_lookup(3 * n, iub_syms, iub_probs, 15, &seed, chk);
    chk = gen_lookup(5 * n, homo_syms, homo_probs, 4, &seed, chk);
    printf("fasta=%zu:%llu:%llu\n", 8 * n, (unsigned long long)seed, (unsigned long long)chk);
    return 0;
}
