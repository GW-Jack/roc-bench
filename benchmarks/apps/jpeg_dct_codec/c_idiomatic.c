#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static const int32_t COS_TBL[64] = {
    362, 362, 362, 362, 362, 362, 362, 362,
    502, 426, 284, 100, -100, -284, -426, -502,
    473, 196, -196, -473, -473, -196, 196, 473,
    426, -100, -502, -284, 284, 502, 100, -426,
    362, -362, -362, 362, 362, -362, -362, 362,
    284, -502, 100, 426, -426, -100, 502, -284,
    196, -473, 473, -196, -196, 473, -473, 196,
    100, -284, 426, -502, 502, -426, 284, -100,
};

static const int32_t QUANT_TBL[64] = {
    16, 11, 10, 16, 24, 40, 51, 61,
    12, 12, 14, 19, 26, 58, 60, 55,
    14, 13, 16, 24, 40, 57, 69, 56,
    14, 17, 22, 29, 51, 87, 80, 62,
    18, 22, 37, 56, 68, 109, 103, 77,
    24, 35, 55, 64, 81, 104, 113, 92,
    49, 64, 78, 87, 103, 121, 120, 101,
    72, 92, 95, 98, 112, 100, 103, 99,
};

static const uint8_t ZIGZAG[64] = {
    0, 1, 8, 16, 9, 2, 3, 10,
    17, 24, 32, 25, 18, 11, 4, 5,
    12, 19, 26, 33, 40, 48, 41, 34,
    27, 20, 13, 6, 7, 14, 21, 28,
    35, 42, 49, 56, 57, 50, 43, 36,
    29, 22, 15, 23, 30, 37, 44, 51,
    58, 59, 52, 45, 38, 31, 39, 46,
    53, 60, 61, 54, 47, 55, 62, 63,
};

typedef struct { uint8_t *bytes; size_t len, cap; uint64_t acc; uint8_t bits; } BitWriter;
typedef struct { const uint8_t *bytes; size_t len, pos; uint64_t acc; uint8_t bits; } BitReader;

static void bw_write(BitWriter *w, uint64_t val, uint8_t nbits) {
    uint64_t mask = nbits >= 64 ? ~0ULL : ((1ULL << nbits) - 1ULL);
    w->acc = (w->acc << nbits) | (val & mask);
    w->bits = (uint8_t)(w->bits + nbits);
    while (w->bits >= 8) {
        w->bits -= 8;
        if (w->len == w->cap) {
            w->cap = w->cap ? w->cap * 2 : 1024;
            w->bytes = (uint8_t *)realloc(w->bytes, w->cap);
        }
        w->bytes[w->len++] = (uint8_t)((w->acc >> w->bits) & 0xFF);
    }
    w->acc &= (w->bits == 0 ? 0ULL : ((1ULL << w->bits) - 1ULL));
}

static void bw_finish(BitWriter *w) {
    if (w->bits > 0) {
        if (w->len == w->cap) { w->cap = w->cap ? w->cap * 2 : 64; w->bytes = (uint8_t *)realloc(w->bytes, w->cap); }
        w->bytes[w->len++] = (uint8_t)((w->acc << (8 - w->bits)) & 0xFF);
    }
}

static uint64_t br_read(BitReader *r, uint8_t nbits) {
    while (r->bits < nbits) {
        uint64_t b = (r->pos < r->len) ? r->bytes[r->pos] : 0;
        r->pos++;
        r->acc = (r->acc << 8) | b;
        r->bits += 8;
    }
    r->bits -= nbits;
    uint64_t mask = nbits >= 64 ? ~0ULL : ((1ULL << nbits) - 1ULL);
    uint64_t val = (r->acc >> r->bits) & mask;
    r->acc &= (r->bits == 0 ? 0ULL : ((1ULL << r->bits) - 1ULL));
    return val;
}

static uint8_t bit_cat(int32_t v) {
    int32_t a = v < 0 ? -v : v;
    uint8_t c = 0;
    while (a > 0) { a >>= 1; c++; }
    return c;
}

static void fdct_quant_zz(const int32_t blk[64], int32_t zz[64]) {
    int32_t tmp[64], freq[64];
    for (int r = 0; r < 8; r++) {
        for (int u = 0; u < 8; u++) {
            int32_t s = 0;
            for (int x = 0; x < 8; x++) s += blk[r * 8 + x] * COS_TBL[u * 8 + x];
            tmp[r * 8 + u] = s / 1024;
        }
    }
    for (int v = 0; v < 8; v++) {
        for (int u = 0; u < 8; u++) {
            int32_t s = 0;
            for (int y = 0; y < 8; y++) s += tmp[y * 8 + u] * COS_TBL[v * 8 + y];
            freq[v * 8 + u] = (s / 1024) / QUANT_TBL[v * 8 + u];
        }
    }
    for (int k = 0; k < 64; k++) zz[k] = freq[ZIGZAG[k]];
}

static void dequant_idct(const int32_t zz[64], int32_t out[64]) {
    int32_t freq[64], tmp[64];
    for (int k = 0; k < 64; k++) {
        uint8_t idx = ZIGZAG[k];
        freq[idx] = zz[k] * QUANT_TBL[idx];
    }
    for (int y = 0; y < 8; y++) {
        for (int u = 0; u < 8; u++) {
            int32_t s = 0;
            for (int v = 0; v < 8; v++) s += freq[v * 8 + u] * COS_TBL[v * 8 + y];
            tmp[y * 8 + u] = s / 1024;
        }
    }
    for (int r = 0; r < 8; r++) {
        for (int x = 0; x < 8; x++) {
            int32_t s = 0;
            for (int u = 0; u < 8; u++) s += tmp[r * 8 + u] * COS_TBL[u * 8 + x];
            int32_t px = s / 1024;
            out[r * 8 + x] = px > 127 ? 127 : (px < -128 ? -128 : px);
        }
    }
}

static void encode_block(BitWriter *w, const int32_t zz[64], int32_t *prev_dc) {
    int32_t diff = zz[0] - *prev_dc;
    *prev_dc = zz[0];
    uint8_t dcat = bit_cat(diff);
    bw_write(w, dcat, 4);
    if (dcat > 0) {
        int32_t mag = diff < 0 ? (((1 << dcat) - 1) + diff) : diff;
        bw_write(w, (uint64_t)(uint32_t)mag, dcat);
    }
    uint64_t zrun = 0;
    for (int k = 1; k < 64; k++) {
        int32_t v = zz[k];
        if (v == 0) { zrun++; }
        else {
            while (zrun >= 16) { bw_write(w, 15, 4); bw_write(w, 0, 4); zrun -= 16; }
            uint8_t cat = bit_cat(v);
            bw_write(w, zrun, 4);
            bw_write(w, cat, 4);
            int32_t mag = v < 0 ? (((1 << cat) - 1) + v) : v;
            bw_write(w, (uint64_t)(uint32_t)mag, cat);
            zrun = 0;
        }
    }
    if (zrun > 0) bw_write(w, 0, 8);
}

static void decode_block(BitReader *r, int32_t zz[64], int32_t *prev_dc) {
    for (int k = 0; k < 64; k++) zz[k] = 0;
    uint8_t dcat = (uint8_t)br_read(r, 4);
    int32_t diff = 0;
    if (dcat > 0) {
        uint64_t bits = br_read(r, dcat);
        uint64_t half = 1ULL << (dcat - 1);
        diff = bits < half ? ((int32_t)bits - ((1 << dcat) - 1)) : (int32_t)bits;
    }
    *prev_dc += diff;
    zz[0] = *prev_dc;
    int k = 1;
    while (k < 64) {
        uint64_t run = br_read(r, 4);
        uint64_t cat_u = br_read(r, 4);
        if (run == 0 && cat_u == 0) break;
        if (run == 15 && cat_u == 0) { k += 16; continue; }
        k += (int)run;
        uint8_t cat = (uint8_t)cat_u;
        uint64_t bits = br_read(r, cat);
        uint64_t half = 1ULL << (cat - 1);
        int32_t val = bits < half ? ((int32_t)bits - ((1 << cat) - 1)) : (int32_t)bits;
        if (k < 64) zz[k] = val;
        k++;
    }
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t bw = 48, bh = 240 + extra * 5;
    const size_t total_blocks = (size_t)(bw * bh);

    int32_t (*orig)[64] = (int32_t (*)[64])malloc(total_blocks * 64 * sizeof(int32_t));
    BitWriter writer = {(uint8_t *)malloc(total_blocks * 32), 0, total_blocks * 32, 0, 0};
    int32_t prev_dc = 0;

    size_t bi = 0;
    for (uint64_t by = 0; by < bh; by++) {
        for (uint64_t bx = 0; bx < bw; bx++) {
            for (uint64_t y = 0; y < 8; y++) {
                for (uint64_t x = 0; x < 8; x++) {
                    uint64_t gx = bx * 8 + x, gy = by * 8 + y;
                    orig[bi][y * 8 + x] = (int32_t)((gx * 3 + gy * 5 + (gx ^ gy) * 2 + extra * 7) % 256ULL) - 128;
                }
            }
            int32_t zz[64];
            fdct_quant_zz(orig[bi], zz);
            encode_block(&writer, zz, &prev_dc);
            bi++;
        }
    }
    bw_finish(&writer);

    BitReader reader = {writer.bytes, writer.len, 0, 0, 0};
    int32_t dec_dc = 0;
    uint64_t sad = 0;
    for (size_t b = 0; b < total_blocks; b++) {
        int32_t zz[64], recon[64];
        decode_block(&reader, zz, &dec_dc);
        dequant_idct(zz, recon);
        for (int k = 0; k < 64; k++) {
            int32_t d = orig[b][k] - recon[k];
            sad += (uint64_t)(d < 0 ? -d : d);
        }
    }

    uint64_t shash = 1469598103934665603ULL;
    for (size_t i = 0; i < writer.len; i++) {
        shash = (shash ^ (uint64_t)writer.bytes[i]) * 1099511628211ULL;
    }

    printf("jpeg_dct_codec=%zu:%zu:%llu:%llu\n",
           total_blocks, writer.len, (unsigned long long)sad, (unsigned long long)shash);
    free(orig);
    free(writer.bytes);
    return 0;
}
