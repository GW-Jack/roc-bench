#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    uint64_t *keys;
    uint64_t *vals;
    uint8_t *used;
    size_t cap;
    size_t len;
} Table;

static inline uint64_t hash64(uint64_t x) {
    x ^= x >> 33;
    x *= 0xff51afd7ed558ccdULL;
    x ^= x >> 33;
    x *= 0xc4ceb9fe1a85ec53ULL;
    x ^= x >> 33;
    return x;
}

static void tbl_init(Table *t, size_t cap) {
    t->cap = cap;
    t->len = 0;
    t->keys = (uint64_t *)calloc(cap, sizeof(uint64_t));
    t->vals = (uint64_t *)calloc(cap, sizeof(uint64_t));
    t->used = (uint8_t *)calloc(cap, sizeof(uint8_t));
    if (!t->keys || !t->vals || !t->used) exit(1);
}

static void tbl_free(Table *t) {
    free(t->keys);
    free(t->vals);
    free(t->used);
}

static void tbl_grow(Table *t) {
    size_t new_cap = t->cap * 2;
    Table nt;
    tbl_init(&nt, new_cap);
    size_t mask = new_cap - 1;
    for (size_t i = 0; i < t->cap; i++) {
        if (t->used[i]) {
            size_t idx = (size_t)hash64(t->keys[i]) & mask;
            while (nt.used[idx]) idx = (idx + 1) & mask;
            nt.used[idx] = 1;
            nt.keys[idx] = t->keys[i];
            nt.vals[idx] = t->vals[i];
            nt.len++;
        }
    }
    tbl_free(t);
    *t = nt;
}

static void tbl_inc(Table *t, uint64_t key) {
    if (t->len * 10 >= t->cap * 7) tbl_grow(t);
    size_t mask = t->cap - 1;
    size_t idx = (size_t)hash64(key) & mask;
    while (t->used[idx]) {
        if (t->keys[idx] == key) {
            t->vals[idx]++;
            return;
        }
        idx = (idx + 1) & mask;
    }
    t->used[idx] = 1;
    t->keys[idx] = key;
    t->vals[idx] = 1;
    t->len++;
}

static uint64_t tbl_get(const Table *t, uint64_t key) {
    size_t mask = t->cap - 1;
    size_t idx = (size_t)hash64(key) & mask;
    while (t->used[idx]) {
        if (t->keys[idx] == key) return t->vals[idx];
        idx = (idx + 1) & mask;
    }
    return 0;
}

static void count_kmer(const uint8_t *seq, size_t n, unsigned k, uint64_t query,
                       uint64_t *out_target, uint64_t *out_uniq) {
    uint64_t mask = (1ULL << (2 * k)) - 1ULL;
    size_t cap = k <= 4 ? 512 : (k <= 6 ? 8192 : 524288);
    Table tbl;
    tbl_init(&tbl, cap);
    uint64_t key = 0;
    for (size_t i = 0; i < n; i++) {
        key = ((key << 2) | seq[i]) & mask;
        if (i + 1 >= k) {
            tbl_inc(&tbl, key);
        }
    }
    *out_target = tbl_get(&tbl, query);
    *out_uniq = tbl.len;
    tbl_free(&tbl);
}

static uint64_t pack_bases(const uint8_t *b, size_t len) {
    uint64_t acc = 0;
    for (size_t i = 0; i < len; i++) acc = (acc << 2) | b[i];
    return acc;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 250000 + (size_t)extra * 5000;

    uint8_t *seq = (uint8_t *)malloc(n);
    if (!seq) return 1;
    uint64_t state = 0x1337beefcafe0001ULL + extra * 9973ULL;
    for (size_t i = 0; i < n; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        uint64_t r = (state >> 24) % 100ULL;
        seq[i] = r < 30 ? 0 : (r < 50 ? 1 : (r < 70 ? 2 : 3));
    }

    uint64_t c1, u1, c2, u2, c3, u3, c4, u4, c6, u6, c10, u10;
    const uint8_t q1[] = {0};
    const uint8_t q2[] = {1, 2};
    const uint8_t q3[] = {2, 2, 3};
    const uint8_t q4[] = {2, 2, 3, 0};
    const uint8_t q6[] = {2, 2, 3, 0, 3, 3};
    const uint8_t q10[] = {2, 2, 3, 0, 3, 3, 3, 3, 0, 0};

    count_kmer(seq, n, 1, pack_bases(q1, 1), &c1, &u1);
    count_kmer(seq, n, 2, pack_bases(q2, 2), &c2, &u2);
    count_kmer(seq, n, 3, pack_bases(q3, 3), &c3, &u3);
    count_kmer(seq, n, 4, pack_bases(q4, 4), &c4, &u4);
    count_kmer(seq, n, 6, pack_bases(q6, 6), &c6, &u6);
    count_kmer(seq, n, 10, pack_bases(q10, 10), &c10, &u10);

    printf("k_nucleotide=%zu:%llu:%llu:%llu:%llu:%llu:%llu:%llu\n",
           n,
           (unsigned long long)c1, (unsigned long long)c2,
           (unsigned long long)c3, (unsigned long long)c4,
           (unsigned long long)c6, (unsigned long long)c10,
           (unsigned long long)u10);
    free(seq);
    return 0;
}
