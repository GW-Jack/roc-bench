#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct HuffNode {
    uint64_t weight;
    uint64_t sym;
    struct HuffNode *left;
    struct HuffNode *right;
} HuffNode;

static void build_codes(const HuffNode *node, uint64_t bits, uint64_t depth,
                        uint64_t *codes, uint64_t *lens) {
    if (!node->left && !node->right) {
        codes[node->sym] = bits;
        lens[node->sym] = depth == 0 ? 1 : depth;
        return;
    }
    build_codes(node->left, bits << 1, depth + 1, codes, lens);
    build_codes(node->right, (bits << 1) | 1ULL, depth + 1, codes, lens);
}

static void free_huff(HuffNode *node) {
    if (!node) return;
    free_huff(node->left);
    free_huff(node->right);
    free(node);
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

    HuffNode *nodes[256];
    size_t node_count = 0;
    for (size_t s = 0; s < 256; s++) {
        if (freqs[s] > 0) {
            HuffNode *leaf = (HuffNode *)malloc(sizeof(HuffNode));
            if (!leaf) return 1;
            leaf->weight = freqs[s];
            leaf->sym = s;
            leaf->left = NULL;
            leaf->right = NULL;
            nodes[node_count++] = leaf;
        }
    }

    while (node_count > 1) {
        size_t m1 = 0;
        uint64_t w1 = nodes[0]->weight;
        for (size_t k = 1; k < node_count; k++) {
            if (nodes[k]->weight < w1) {
                w1 = nodes[k]->weight;
                m1 = k;
            }
        }
        size_t m2 = (m1 == 0) ? 1 : 0;
        uint64_t w2 = nodes[m2]->weight;
        for (size_t k = 0; k < node_count; k++) {
            if (k != m1 && nodes[k]->weight < w2) {
                w2 = nodes[k]->weight;
                m2 = k;
            }
        }
        HuffNode *merged = (HuffNode *)malloc(sizeof(HuffNode));
        if (!merged) return 1;
        merged->weight = w1 + w2;
        merged->sym = 0;
        merged->left = nodes[m1];
        merged->right = nodes[m2];

        size_t out = 0;
        for (size_t j = 0; j < node_count; j++) {
            if (j != m1 && j != m2) {
                nodes[out++] = nodes[j];
            }
        }
        nodes[out++] = merged;
        node_count = out;
    }

    HuffNode *root = nodes[0];
    uint64_t codes[256] = {0};
    uint64_t lens[256] = {0};
    build_codes(root, 0, 0, codes, lens);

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

    size_t byte_idx = 0;
    unsigned bit_pos = 0;
    uint64_t matched = 0;
    uint64_t chk = 0;
    for (size_t i = 0; i < n; i++) {
        const HuffNode *cur = root;
        while (cur->left || cur->right) {
            uint8_t bit = (encoded[byte_idx] >> (7 - bit_pos)) & 1;
            if (bit_pos == 7) {
                byte_idx++;
                bit_pos = 0;
            } else {
                bit_pos++;
            }
            cur = bit == 0 ? cur->left : cur->right;
        }
        if (cur->sym == src[i]) matched++;
        chk = chk * 131ULL + cur->sym;
    }

    printf("huffman_codec=%zu:%zu:%llu:%llu\n",
           n, enc_len, (unsigned long long)matched, (unsigned long long)chk);
    free_huff(root);
    free(encoded);
    free(src);
    return 0;
}
