#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    const char *key;
    uint32_t klen;
    uint64_t hash;
    uint32_t *data;
    uint32_t len;
    uint32_t cap;
} FastEntry;

static inline uint64_t fnv1a_len(const char *s, size_t n) {
    uint64_t h = 14695981039346656037ULL;
    for (size_t i = 0; i < n; i++) {
        h ^= (uint8_t)s[i];
        h *= 1099511628211ULL;
    }
    return h;
}

static inline FastEntry *find_slot(FastEntry *tbl, size_t mask, const char *key, uint32_t klen, uint64_t h) {
    size_t idx = (size_t)h & mask;
    for (;;) {
        FastEntry *e = &tbl[idx];
        if (!e->key) return e;
        if (e->hash == h && e->klen == klen && memcmp(e->key, key, klen) == 0) return e;
        idx = (idx + 1) & mask;
    }
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t docs = 12500 + extra * 400;
    const size_t vocab_sz = 600;
    const size_t tokens_per_doc = 36;

    char vocab_buf[600][64];
    uint32_t vocab_len[600];
    for (size_t i = 0; i < vocab_sz; i++) {
        int n = (i % 2 == 0)
            ? snprintf(vocab_buf[i], 64, "tok-%zu", i)
            : snprintf(vocab_buf[i], 64, "distributed-benchmark-corpus-identifier-%zu", i);
        vocab_len[i] = (uint32_t)n;
    }

    const size_t cap = 2048;
    const size_t mask = cap - 1;
    FastEntry *tbl = (FastEntry *)calloc(cap, sizeof(FastEntry));
    if (!tbl) return 1;
    size_t uniq = 0;

    uint64_t state = 0x76543210fedcba99ULL + extra * 7919ULL;
    for (uint64_t doc = 0; doc < docs; doc++) {
        for (size_t t = 0; t < tokens_per_doc; t++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            size_t wid = (size_t)((state >> 24) % vocab_sz);
            const char *k = vocab_buf[wid];
            uint32_t kl = vocab_len[wid];
            uint64_t h = fnv1a_len(k, kl);
            FastEntry *e = find_slot(tbl, mask, k, kl, h);
            if (!e->key) {
                e->key = k; e->klen = kl; e->hash = h;
                e->cap = 16;
                e->data = (uint32_t *)malloc(16 * sizeof(uint32_t));
                if (!e->data) return 1;
                e->data[0] = (uint32_t)doc;
                e->len = 1;
                uniq++;
            } else if (e->data[e->len - 1] != (uint32_t)doc) {
                if (e->len == e->cap) {
                    e->cap *= 2;
                    e->data = (uint32_t *)realloc(e->data, e->cap * sizeof(uint32_t));
                    if (!e->data) return 1;
                }
                e->data[e->len++] = (uint32_t)doc;
            }
        }
    }

    uint64_t total_hits = 0;
    uint64_t chk = 0;
    for (size_t q = 0; q < 300; q++) {
        size_t w1 = (q * 7 + 3) % vocab_sz;
        size_t w2 = (q * 13 + 11) % vocab_sz;
        FastEntry *e1 = find_slot(tbl, mask, vocab_buf[w1], vocab_len[w1], fnv1a_len(vocab_buf[w1], vocab_len[w1]));
        FastEntry *e2 = find_slot(tbl, mask, vocab_buf[w2], vocab_len[w2], fnv1a_len(vocab_buf[w2], vocab_len[w2]));
        uint64_t sum = 0;
        if (e1->key && e2->key) {
            uint32_t i = 0, j = 0;
            while (i < e1->len && j < e2->len) {
                uint32_t a = e1->data[i], b = e2->data[j];
                if (a == b) { total_hits++; sum += a; i++; j++; }
                else if (a < b) i++;
                else j++;
            }
        }
        chk = chk * 131ULL + sum;
    }

    printf("word_index=%llu:%zu:%llu:%llu\n",
           (unsigned long long)docs, uniq,
           (unsigned long long)total_hits, (unsigned long long)chk);

    for (size_t i = 0; i < cap; i++) free(tbl[i].data);
    free(tbl);
    return 0;
}
