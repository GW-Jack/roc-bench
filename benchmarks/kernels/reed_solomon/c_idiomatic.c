#include <stdint.h>
#include <stdio.h>
#include <string.h>

static uint8_t gf_exp[512];
static uint8_t gf_log[256];

static inline uint8_t gf_mul(uint8_t a, uint8_t b) {
    if (a == 0 || b == 0) return 0;
    return gf_exp[(size_t)gf_log[a] + (size_t)gf_log[b]];
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t blocks = 5000 + extra * 100;
    const size_t data_len = 223;
    const size_t nsym = 32;
    const size_t cw_len = data_len + nsym;

    uint32_t x = 1;
    for (size_t i = 0; i < 255; i++) {
        gf_exp[i] = (uint8_t)x;
        gf_exp[i + 255] = (uint8_t)x;
        gf_log[x] = (uint8_t)i;
        x <<= 1;
        if (x & 0x100) x ^= 0x11d;
    }
    gf_exp[510] = gf_exp[0];
    gf_exp[511] = gf_exp[1];

    uint8_t gen[33];
    memset(gen, 0, sizeof(gen));
    gen[0] = 1;
    for (size_t deg = 0; deg < nsym; deg++) {
        uint8_t root = gf_exp[deg];
        for (size_t k = deg + 1; k > 0; k--) {
            gen[k] ^= gf_mul(gen[k - 1], root);
        }
    }

    uint8_t cw[255];
    uint8_t parity[32];
    uint64_t state = 0x123456789abcdef1ULL + extra * 65537ULL;
    uint64_t chk = 0;
    uint64_t bad_syndromes = 0;

    for (uint64_t b = 0; b < blocks; b++) {
        memset(parity, 0, sizeof(parity));
        for (size_t m = 0; m < data_len; m++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            uint8_t byte = (uint8_t)((state >> 24) & 0xff);
            cw[m] = byte;
            uint8_t fb = byte ^ parity[0];
            if (fb != 0) {
                for (size_t j = 0; j < nsym - 1; j++) {
                    parity[j] = parity[j + 1] ^ gf_mul(fb, gen[j + 1]);
                }
                parity[nsym - 1] = gf_mul(fb, gen[nsym]);
            } else {
                memmove(parity, parity + 1, nsym - 1);
                parity[nsym - 1] = 0;
            }
        }

        for (size_t t = 0; t < nsym; t++) {
            cw[data_len + t] = parity[t];
            chk = chk * 131ULL + parity[t];
        }

        for (size_t s = 0; s < nsym; s++) {
            uint8_t alpha = gf_exp[s];
            uint8_t acc = 0;
            for (size_t idx = 0; idx < cw_len; idx++) {
                acc = gf_mul(acc, alpha) ^ cw[idx];
            }
            if (acc != 0) bad_syndromes++;
        }
    }

    printf("reed_solomon=%llu:%llu:%llu\n",
           (unsigned long long)blocks,
           (unsigned long long)bad_syndromes,
           (unsigned long long)chk);
    return 0;
}
