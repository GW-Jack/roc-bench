#include <stdint.h>
#include <stdio.h>

typedef __int128 i128;

#define DEC_SCALE 1000000000000000000LL

// Tuned C: exact integer rational scaling for known fixed rates (no 256-bit div)
int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n_txs = 1250000 + extra * 25000;
    const size_t n_accts = 64;

    const i128 D1000 = (i128)1000 * (i128)DEC_SCALE;
    i128 accts[64];
    for (size_t i = 0; i < n_accts; i++) accts[i] = D1000;

    uint64_t state = 0x9876543210fedcb1ULL + extra * 7919ULL;
    for (uint64_t i = 0; i < n_txs; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        uint64_t kind = (state >> 24) & 7ULL;
        size_t a = (size_t)((state >> 16) & 63ULL);
        size_t b = (size_t)((state >> 8) & 63ULL);
        uint64_t amt_u = ((state >> 32) % 500ULL) + 1;
        i128 amt = (i128)amt_u * (i128)(DEC_SCALE / 10);

        switch (kind) {
            case 0: accts[a] += amt; break;
            case 1: { i128 v = amt / 2; if (accts[a] >= v) accts[a] -= v; break; }
            case 2: {
                i128 v = amt / 4;
                if (a != b && accts[a] >= v) { accts[a] -= v; accts[b] += v; }
                break;
            }
            case 3: accts[a] -= (accts[a] * 25) / 10000; break;
            case 4: accts[a] += (accts[a] * 15) / 10000; break;
            case 5: accts[a] += (accts[a] * 5) / 10000; break;
            case 6: accts[a] += amt / 20; break;
            default:
                if (accts[a] > D1000) accts[a] -= (accts[a] - D1000) / 1000;
                break;
        }
    }

    i128 total = 0;
    for (size_t i = 0; i < n_accts; i++) total += accts[i];
    double as_f64 = (double)total / (double)DEC_SCALE;
    printf("ledger_dec=%.6f\n", as_f64);
    return 0;
}
