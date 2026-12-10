#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void b64_encode(const uint8_t * restrict src, size_t n, uint8_t * restrict enc,
                       const uint8_t * restrict tbl) {
    uint8_t *out = enc;
    for (size_t p = 0; p < n; p += 3) {
        uint32_t v = ((uint32_t)src[p] << 16) | ((uint32_t)src[p + 1] << 8) | src[p + 2];
        out[0] = tbl[(v >> 18) & 63];
        out[1] = tbl[(v >> 12) & 63];
        out[2] = tbl[(v >> 6) & 63];
        out[3] = tbl[v & 63];
        out += 4;
    }
}

static void b64_decode(const uint8_t * restrict enc, size_t enc_len, uint8_t * restrict dec,
                       const uint8_t * restrict dtbl) {
    uint8_t *out = dec;
    for (size_t q = 0; q < enc_len; q += 4) {
        uint32_t v = ((uint32_t)dtbl[enc[q]] << 18) |
                     ((uint32_t)dtbl[enc[q + 1]] << 12) |
                     ((uint32_t)dtbl[enc[q + 2]] << 6) |
                     dtbl[enc[q + 3]];
        out[0] = (uint8_t)(v >> 16);
        out[1] = (uint8_t)(v >> 8);
        out[2] = (uint8_t)v;
        out += 3;
    }
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 1500000 + (size_t)extra * 30000;
    const size_t enc_len = (n / 3) * 4;

    static const uint8_t enc_tbl[64] =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    uint8_t dec_tbl[256] = {0};
    for (size_t i = 0; i < 64; i++) dec_tbl[enc_tbl[i]] = (uint8_t)i;

    uint8_t *src = (uint8_t *)malloc(n);
    uint8_t *enc = (uint8_t *)malloc(enc_len);
    uint8_t *dec = (uint8_t *)malloc(n);
    if (!src || !enc || !dec) return 1;

    uint64_t state = 0xdeadbeefcafebabeULL + extra * 7919ULL;
    for (size_t i = 0; i < n; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        src[i] = (uint8_t)(state >> 24);
    }

    b64_encode(src, n, enc, enc_tbl);
    b64_decode(enc, enc_len, dec, dec_tbl);

    uint64_t matched = 0;
    uint64_t chk = 0;
    for (size_t i = 0; i < n; i++) {
        matched += (dec[i] == src[i]);
        chk = chk * 131ULL + dec[i];
    }

    printf("base64_codec=%zu:%zu:%llu:%llu\n",
           n, enc_len, (unsigned long long)matched, (unsigned long long)chk);
    free(dec); free(enc); free(src);
    return 0;
}
