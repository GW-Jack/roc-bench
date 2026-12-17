#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    uint64_t weight;
    int32_t left;
    int32_t right;
    uint16_t sym;
} FlatNode;

static void build_codes(const FlatNode *pool, int32_t idx, uint64_t bits, uint64_t depth,
                        uint64_t *codes, uint64_t *lens) {
    if (pool[idx].left < 0) {
        codes[pool[idx].sym] = bits;
        lens[pool[idx].sym] = depth == 0 ? 1 : depth;
        return;
    }
    build_codes(pool, pool[idx].left, bits << 1, depth + 1, codes, lens);
    build_codes(pool, pool[idx].right, (bits << 1) | 1ULL, depth + 1, codes, lens);
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 1500000 + (size_t)extra * 20000;

    uint8_t *src = (uint8_t *)malloc(n);
    if (!src) return 1;
    uint64_t freqs[256] = {0};
    uint64_t state = 0x9e3779b97f4a7c15ULL + extra * 131071ULL;
    for (size_t i = 0; i < n; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        uint64_t r = (state >> 24) & 255ULL;
        uint64_t sym = (r * r) >> 8;
        src[i] = (uint8_t)sym;
        freqs[sym]++;
    }

    FlatNode pool[512];
    int32_t pool_len = 0;
    int32_t active[256];
    size_t node_count = 0;
    for (size_t s = 0; s < 256; s++) {
        if (freqs[s] > 0) {
            int32_t id = pool_len++;
            pool[id].weight = freqs[s];
            pool[id].left = -1;
            pool[id].right = -1;
            pool[id].sym = (uint16_t)s;
            active[node_count++] = id;
        }
    }

    while (node_count > 1) {
        size_t m1 = 0;
        uint64_t w1 = pool[active[0]].weight;
        for (size_t k = 1; k < node_count; k++) {
            uint64_t wk = pool[active[k]].weight;
            if (wk < w1) {
                w1 = wk;
                m1 = k;
            }
        }
        size_t m2 = (m1 == 0) ? 1 : 0;
        uint64_t w2 = pool[active[m2]].weight;
        for (size_t k = 0; k < node_count; k++) {
            if (k != m1) {
                uint64_t wk = pool[active[k]].weight;
                if (wk < w2) {
                    w2 = wk;
                    m2 = k;
                }
            }
        }
        int32_t id = pool_len++;
        pool[id].weight = w1 + w2;
        pool[id].left = active[m1];
        pool[id].right = active[m2];
        pool[id].sym = 0;

        size_t out = 0;
        for (size_t j = 0; j < node_count; j++) {
            if (j != m1 && j != m2) active[out++] = active[j];
        }
        active[out++] = id;
        node_count = out;
    }

    int32_t root = active[0];
    uint64_t codes[256] = {0};
    uint64_t lens[256] = {0};
    build_codes(pool, root, 0, 0, codes, lens);

    // 8-bit fast decode table for symbols with code length <= 8
    int16_t lut_sym[256];
    uint8_t lut_len[256];
    for (size_t i = 0; i < 256; i++) {
        lut_sym[i] = -1;
        lut_len[i] = 0;
    }
    for (size_t s = 0; s < 256; s++) {
        if (freqs[s] > 0 && lens[s] <= 8) {
            uint64_t shift = 8 - lens[s];
            uint64_t base = codes[s] << shift;
            uint64_t count = 1ULL << shift;
            for (uint64_t k = 0; k < count; k++) {
                lut_sym[base + k] = (int16_t)s;
                lut_len[base + k] = (uint8_t)lens[s];
            }
        }
    }

    uint8_t *encoded = (uint8_t *)malloc(n + 16);
    if (!encoded) return 1;
    size_t enc_len = 0;
    uint64_t bit_buf = 0;
    uint64_t bit_cnt = 0;
    for (size_t i = 0; i < n; i++) {
        uint8_t sym = src[i];
        uint64_t clen = lens[sym];
        bit_buf = (bit_buf << clen) | codes[sym];
        bit_cnt += clen;
        while (bit_cnt >= 8) {
            bit_cnt -= 8;
            encoded[enc_len++] = (uint8_t)((bit_buf >> bit_cnt) & 0xffULL);
        }
    }
    if (bit_cnt > 0) {
        encoded[enc_len++] = (uint8_t)((bit_buf << (8 - bit_cnt)) & 0xffULL);
    }
    for (size_t pad = 0; pad < 8; pad++) encoded[enc_len + pad] = 0;

    // Fast 64-bit refill + 8-bit LUT decoder
    size_t byte_idx = 0;
    uint64_t dbuf = 0;
    uint32_t dcnt = 0;
    uint64_t matched = 0;
    uint64_t chk = 0;
    for (size_t i = 0; i < n; i++) {
        while (dcnt <= 56 && byte_idx < enc_len + 8) {
            dbuf = (dbuf << 8) | encoded[byte_idx++];
            dcnt += 8;
        }
        uint8_t peek = (uint8_t)((dbuf >> (dcnt - 8)) & 0xffULL);
        int16_t fast = lut_sym[peek];
        uint64_t sym;
        if (fast >= 0) {
            sym = (uint64_t)fast;
            dcnt -= lut_len[peek];
        } else {
            int32_t cur = root;
            while (pool[cur].left >= 0) {
                dcnt--;
                uint64_t bit = (dbuf >> dcnt) & 1ULL;
                cur = bit == 0 ? pool[cur].left : pool[cur].right;
            }
            sym = pool[cur].sym;
        }
        if (sym == src[i]) matched++;
        chk = chk * 131ULL + sym;
    }

    printf("huffman_codec=%zu:%zu:%llu:%llu\n",
           n, enc_len, (unsigned long long)matched, (unsigned long long)chk);
    free(encoded);
    free(src);
    return 0;
}
