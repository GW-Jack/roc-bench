#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    uint64_t *data;
    size_t len;
    size_t cap;
} Postings;

typedef struct {
    char *key;
    Postings val;
    uint8_t used;
} Entry;

typedef struct {
    Entry *entries;
    size_t cap;
    size_t len;
} StrMap;

static uint64_t fnv1a(const char *s) {
    uint64_t h = 14695981039346656037ULL;
    while (*s) {
        h ^= (uint8_t)(*s++);
        h *= 1099511628211ULL;
    }
    return h;
}

static void map_init(StrMap *m, size_t cap) {
    m->entries = (Entry *)calloc(cap, sizeof(Entry));
    if (!m->entries) exit(1);
    m->cap = cap;
    m->len = 0;
}

static Postings *map_get_or_insert(StrMap *m, const char *key) {
    size_t mask = m->cap - 1;
    size_t idx = (size_t)fnv1a(key) & mask;
    while (m->entries[idx].used) {
        if (strcmp(m->entries[idx].key, key) == 0) {
            return &m->entries[idx].val;
        }
        idx = (idx + 1) & mask;
    }
    m->entries[idx].used = 1;
    size_t klen = strlen(key);
    m->entries[idx].key = (char *)malloc(klen + 1);
    if (!m->entries[idx].key) exit(1);
    memcpy(m->entries[idx].key, key, klen + 1);
    m->entries[idx].val = (Postings){NULL, 0, 0};
    m->len++;
    return &m->entries[idx].val;
}

static const Postings *map_get(const StrMap *m, const char *key) {
    size_t mask = m->cap - 1;
    size_t idx = (size_t)fnv1a(key) & mask;
    while (m->entries[idx].used) {
        if (strcmp(m->entries[idx].key, key) == 0) return &m->entries[idx].val;
        idx = (idx + 1) & mask;
    }
    return NULL;
}

static void postings_push(Postings *p, uint64_t doc) {
    if (p->len > 0 && p->data[p->len - 1] == doc) return;
    if (p->len == p->cap) {
        size_t ncap = p->cap ? p->cap * 2 : 8;
        p->data = (uint64_t *)realloc(p->data, ncap * sizeof(uint64_t));
        if (!p->data) exit(1);
        p->cap = ncap;
    }
    p->data[p->len++] = doc;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t docs = 12500 + extra * 400;
    const size_t vocab_sz = 600;
    const size_t tokens_per_doc = 36;

    char *vocab[600];
    for (size_t i = 0; i < vocab_sz; i++) {
        vocab[i] = (char *)malloc(64);
        if (!vocab[i]) return 1;
        if (i % 2 == 0) snprintf(vocab[i], 64, "tok-%zu", i);
        else snprintf(vocab[i], 64, "distributed-benchmark-corpus-identifier-%zu", i);
    }

    StrMap idx;
    map_init(&idx, 2048);

    uint64_t state = 0x76543210fedcba99ULL + extra * 7919ULL;
    for (uint64_t doc = 0; doc < docs; doc++) {
        for (size_t t = 0; t < tokens_per_doc; t++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            size_t wid = (size_t)((state >> 24) % vocab_sz);
            Postings *p = map_get_or_insert(&idx, vocab[wid]);
            postings_push(p, doc);
        }
    }

    uint64_t total_hits = 0;
    uint64_t chk = 0;
    for (size_t q = 0; q < 300; q++) {
        const Postings *p1 = map_get(&idx, vocab[(q * 7 + 3) % vocab_sz]);
        const Postings *p2 = map_get(&idx, vocab[(q * 13 + 11) % vocab_sz]);
        uint64_t sum = 0;
        if (p1 && p2) {
            size_t i = 0, j = 0;
            while (i < p1->len && j < p2->len) {
                uint64_t a = p1->data[i], b = p2->data[j];
                if (a == b) { total_hits++; sum += a; i++; j++; }
                else if (a < b) i++;
                else j++;
            }
        }
        chk = chk * 131ULL + sum;
    }

    printf("word_index=%llu:%zu:%llu:%llu\n",
           (unsigned long long)docs, idx.len,
           (unsigned long long)total_hits, (unsigned long long)chk);

    for (size_t i = 0; i < idx.cap; i++) {
        if (idx.entries[i].used) {
            free(idx.entries[i].key);
            free(idx.entries[i].val.data);
        }
    }
    free(idx.entries);
    for (size_t i = 0; i < vocab_sz; i++) free(vocab[i]);
    return 0;
}
