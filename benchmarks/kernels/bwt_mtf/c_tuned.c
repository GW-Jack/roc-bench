#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// Doubling prefix-rank suffix/rotation sort (O(m log m) radix-counting sort)
static void sort_rotations_doubling(const uint8_t * restrict blk, size_t m, size_t * restrict sa) {
    size_t rank[1024], tmp_rank[1024], tmp_sa[1024], cnt[1025];
    size_t alpha = 16;
    for (size_t i = 0; i < alpha; i++) cnt[i] = 0;
    for (size_t i = 0; i < m; i++) cnt[blk[i]]++;
    for (size_t i = 1; i < alpha; i++) cnt[i] += cnt[i - 1];
    for (size_t i = m; i > 0; i--) sa[--cnt[blk[i - 1]]] = i - 1;

    rank[sa[0]] = 0;
    size_t classes = 1;
    for (size_t i = 1; i < m; i++) {
        if (blk[sa[i]] != blk[sa[i - 1]]) classes++;
        rank[sa[i]] = classes - 1;
    }

    for (size_t h = 1; h < m && classes < m; h <<= 1) {
        for (size_t i = 0; i < m; i++) {
            size_t p = sa[i] + m - h;
            if (p >= m) p -= m;
            tmp_sa[i] = p;
        }
        for (size_t i = 0; i < classes; i++) cnt[i] = 0;
        for (size_t i = 0; i < m; i++) cnt[rank[tmp_sa[i]]]++;
        for (size_t i = 1; i < classes; i++) cnt[i] += cnt[i - 1];
        for (size_t i = m; i > 0; i--) sa[--cnt[rank[tmp_sa[i - 1]]]] = tmp_sa[i - 1];

        tmp_rank[sa[0]] = 0;
        size_t new_classes = 1;
        for (size_t i = 1; i < m; i++) {
            size_t a = sa[i], b = sa[i - 1];
            size_t a2 = a + h; if (a2 >= m) a2 -= m;
            size_t b2 = b + h; if (b2 >= m) b2 -= m;
            if (rank[a] != rank[b] || rank[a2] != rank[b2]) new_classes++;
            tmp_rank[a] = new_classes - 1;
        }
        memcpy(rank, tmp_rank, m * sizeof(size_t));
        classes = new_classes;
    }
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t blocks = 80 + extra * 2;
    const size_t m = 1024;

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

        sort_rotations_doubling(blk, m, rots);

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
            while (alpha[pos] != sym) pos++;
            mtf_zeros += (pos == 0);
            mtf[i] = (uint8_t)pos;
            memmove(alpha + 1, alpha, pos);
            alpha[0] = sym;
        }

        for (size_t i = 0; i < 16; i++) alpha[i] = (uint8_t)i;
        for (size_t i = 0; i < m; i++) {
            size_t pos = mtf[i];
            uint8_t sym = alpha[pos];
            lcol2[i] = sym;
            memmove(alpha + 1, alpha, pos);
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
            matched += (dec[i] == blk[i]);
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
