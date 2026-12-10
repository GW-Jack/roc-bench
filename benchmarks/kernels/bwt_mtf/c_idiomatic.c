#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static const uint8_t *g_blk = NULL;
static size_t g_m = 0;

static int cmp_rot(const void *pa, const void *pb) {
    size_t a = *(const size_t *)pa;
    size_t b = *(const size_t *)pb;
    if (a == b) return 0;
    for (size_t k = 0; k < g_m; k++) {
        uint8_t ca = g_blk[(a + k) % g_m];
        uint8_t cb = g_blk[(b + k) % g_m];
        if (ca != cb) return ca < cb ? -1 : 1;
    }
    return a < b ? -1 : 1;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t blocks = 80 + extra * 2;
    const size_t m = 1024;
    g_m = m;

    uint8_t blk[1024], last_col[1024], mtf[1024], lcol2[1024], dec[1024];
    size_t rots[1024], ranks[1024];

    uint64_t state = 0x9988776655443321ULL + extra * 4099ULL;
    uint64_t matched = 0;
    uint64_t mtf_zeros = 0;
    uint64_t chk = 0;

    for (uint64_t b = 0; b < blocks; b++) {
        for (size_t i = 0; i < m; i++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            uint64_t r = (state >> 24) & 255ULL;
            if (r < 150 && i >= 16) {
                size_t back = 4 + (size_t)((state >> 16) % 12ULL);
                blk[i] = blk[i - back];
            } else {
                blk[i] = (uint8_t)(r % 16ULL);
            }
        }

        for (size_t i = 0; i < m; i++) rots[i] = i;
        g_blk = blk;
        qsort(rots, m, sizeof(size_t), cmp_rot);

        size_t primary = 0;
        for (size_t i = 0; i < m; i++) {
            size_t idx = rots[i];
            if (idx == 0) primary = i;
            last_col[i] = blk[idx == 0 ? m - 1 : idx - 1];
        }

        uint8_t alpha[16];
        for (size_t i = 0; i < 16; i++) alpha[i] = (uint8_t)i;
        for (size_t i = 0; i < m; i++) {
            uint8_t sym = last_col[i];
            size_t pos = 0;
            while (pos < 16 && alpha[pos] != sym) pos++;
            if (pos == 0) mtf_zeros++;
            mtf[i] = (uint8_t)pos;
            for (size_t sh = pos; sh > 0; sh--) alpha[sh] = alpha[sh - 1];
            alpha[0] = sym;
        }

        for (size_t i = 0; i < 16; i++) alpha[i] = (uint8_t)i;
        for (size_t i = 0; i < m; i++) {
            size_t pos = mtf[i];
            uint8_t sym = alpha[pos];
            lcol2[i] = sym;
            for (size_t sh = pos; sh > 0; sh--) alpha[sh] = alpha[sh - 1];
            alpha[0] = sym;
        }

        size_t counts[16] = {0}, starts[16] = {0};
        for (size_t i = 0; i < m; i++) {
            uint8_t sym = lcol2[i];
            ranks[i] = counts[sym]++;
        }
        size_t tot = 0;
        for (size_t c = 0; c < 16; c++) {
            starts[c] = tot;
            tot += counts[c];
        }

        size_t row = primary;
        for (size_t k = m; k > 0; k--) {
            uint8_t sym = lcol2[row];
            dec[k - 1] = sym;
            row = starts[sym] + ranks[row];
        }

        for (size_t i = 0; i < m; i++) {
            if (dec[i] == blk[i]) matched++;
            chk = chk * 131ULL + dec[i];
        }
    }

    printf("bwt_mtf=%llu:%llu:%llu:%llu\n",
           (unsigned long long)blocks,
           (unsigned long long)matched,
           (unsigned long long)mtf_zeros,
           (unsigned long long)chk);
    return 0;
}
