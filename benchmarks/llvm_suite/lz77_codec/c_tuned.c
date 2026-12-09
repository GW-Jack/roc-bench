#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static inline size_t hash3(const uint8_t *p) {
    return ((((size_t)p[0] << 8) ^ ((size_t)p[1] << 4) ^ (size_t)p[2]) & 4095U);
}

static size_t lz77_encode(const uint8_t * restrict src, size_t n, uint8_t * restrict enc) {
    uint32_t head[4096];
    memset(head, 0, sizeof(head));
    size_t enc_len = 0;
    size_t pos = 0;
    while (pos < n) {
        size_t mlen = 0;
        size_t mdist = 0;
        if (pos + 4 <= n) {
            size_t h = hash3(src + pos);
            uint32_t prev = head[h];
            head[h] = (uint32_t)(pos + 1);
            if (prev > 0) {
                size_t cand = prev - 1;
                size_t dist = pos - cand;
                if (dist >= 1 && dist <= 4095) {
                    size_t lim = n - pos;
                    if (lim > 34) lim = 34;
                    const uint8_t *a = src + cand;
                    const uint8_t *b = src + pos;
                    size_t m = 0;
                    while (m + 8 <= lim) {
                        uint64_t va, vb;
                        memcpy(&va, a + m, 8);
                        memcpy(&vb, b + m, 8);
                        uint64_t diff = va ^ vb;
                        if (diff != 0) {
                            m += (size_t)(__builtin_ctzll(diff) >> 3);
                            goto done_match;
                        }
                        m += 8;
                    }
                    while (m < lim && a[m] == b[m]) m++;
                done_match:
                    if (m >= 4) {
                        mlen = m;
                        mdist = dist;
                    }
                }
            }
        }
        if (mlen >= 4) {
            enc[enc_len] = (uint8_t)mlen;
            enc[enc_len + 1] = (uint8_t)(mdist >> 8);
            enc[enc_len + 2] = (uint8_t)(mdist & 255);
            enc_len += 3;
            for (size_t s = 1; s < mlen && pos + s + 3 <= n; s++) {
                head[hash3(src + pos + s)] = (uint32_t)(pos + s + 1);
            }
            pos += mlen;
        } else {
            enc[enc_len] = 0;
            enc[enc_len + 1] = src[pos++];
            enc_len += 2;
        }
    }
    return enc_len;
}

static size_t lz77_decode(const uint8_t * restrict enc, size_t enc_len, uint8_t * restrict dec) {
    size_t dec_len = 0;
    size_t ep = 0;
    while (ep < enc_len) {
        uint8_t tag = enc[ep];
        if (tag == 0) {
            dec[dec_len++] = enc[ep + 1];
            ep += 2;
        } else {
            size_t dist = ((size_t)enc[ep + 1] << 8) | (size_t)enc[ep + 2];
            uint8_t *dst = dec + dec_len;
            const uint8_t *src = dst - dist;
            if (dist >= tag) {
                memcpy(dst, src, tag);
            } else {
                for (size_t c = 0; c < tag; c++) dst[c] = src[c];
            }
            dec_len += tag;
            ep += 3;
        }
    }
    return dec_len;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 2000000 + (size_t)extra * 10000;

    uint8_t *src = (uint8_t *)malloc(n);
    uint8_t *enc = (uint8_t *)malloc(n * 2 + 16);
    uint8_t *dec = (uint8_t *)malloc(n + 64);
    if (!src || !enc || !dec) return 1;

    uint64_t state = 0x517cc1b727220a95ULL + extra * 4099ULL;
    size_t i = 0;
    while (i < n) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        uint64_t r = (state >> 24) & 255ULL;
        if (r < 140 && i >= 32) {
            size_t back = 16 + (size_t)((state >> 16) % 240ULL);
            size_t start = i > back ? i - back : 0;
            size_t plen = 6 + (size_t)((state >> 8) % 12ULL);
            for (size_t k = 0; k < plen && i < n; k++) {
                src[i++] = src[start + k];
            }
        } else {
            src[i++] = (uint8_t)(97 + (r % 26));
        }
    }

    size_t enc_len = lz77_encode(src, n, enc);
    (void)lz77_decode(enc, enc_len, dec);

    uint64_t matched = 0;
    uint64_t chk = 0;
    for (size_t vi = 0; vi < n; vi++) {
        if (dec[vi] == src[vi]) matched++;
        chk = chk * 131ULL + dec[vi];
    }

    printf("lz77_codec=%zu:%zu:%llu:%llu\n",
           n, enc_len, (unsigned long long)matched, (unsigned long long)chk);
    free(dec);
    free(enc);
    free(src);
    return 0;
}
