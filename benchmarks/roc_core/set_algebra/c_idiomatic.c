#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

typedef struct {
    uint64_t *keys;
    uint8_t *used;
    size_t cap;
    size_t len;
} U64Set;

static void set_init(U64Set *s, size_t cap) {
    s->cap = cap;
    s->len = 0;
    s->keys = (uint64_t *)calloc(cap, sizeof(uint64_t));
    s->used = (uint8_t *)calloc(cap, sizeof(uint8_t));
}

static void set_free(U64Set *s) {
    free(s->keys);
    free(s->used);
}

static inline size_t hash_k(uint64_t k, size_t mask) {
    return (size_t)((k * 11400714819323198485ULL) >> 53) & mask;
}

static bool set_contains(const U64Set *s, uint64_t k) {
    size_t mask = s->cap - 1;
    size_t i = hash_k(k, mask);
    while (s->used[i]) {
        if (s->keys[i] == k) return true;
        i = (i + 1) & mask;
    }
    return false;
}

static void set_insert(U64Set *s, uint64_t k) {
    size_t mask = s->cap - 1;
    size_t i = hash_k(k, mask);
    while (s->used[i]) {
        if (s->keys[i] == k) return;
        i = (i + 1) & mask;
    }
    s->used[i] = 1;
    s->keys[i] = k;
    s->len++;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n_groups = 64;
    const uint64_t n_queries = 900ULL + extra * 30ULL;

    U64Set groups[64];
    uint64_t rng = 0x9e3779b97f4a7c15ULL + extra * 1009ULL;
    uint64_t keys_sum = 0, vals_len_sum = 0;
    for (size_t g = 0; g < n_groups; g++) {
        set_init(&groups[g], 512);
        size_t cnt = 96 + (g % 32);
        for (size_t i = 0; i < cnt; i++) {
            rng = lcg_next(rng);
            set_insert(&groups[g], (rng >> 20) % 512ULL);
        }
        keys_sum += g;
        vals_len_sum += groups[g].len;
    }

    uint64_t union_sum = 0, inter_sum = 0, diff_sum = 0, elem_sum = 0;
    for (uint64_t q = 0; q < n_queries; q++) {
        rng = lcg_next(rng);
        size_t ga = (size_t)((rng >> 16) % n_groups);
        size_t gb = (size_t)((rng >> 24) % n_groups);
        size_t gc = (size_t)((rng >> 32) % n_groups);

        U64Set u, inter, diff, even_inter;
        set_init(&u, 512);
        set_init(&inter, 512);
        set_init(&diff, 512);
        set_init(&even_inter, 512);

        for (size_t i = 0; i < groups[ga].cap; i++)
            if (groups[ga].used[i]) set_insert(&u, groups[ga].keys[i]);
        for (size_t i = 0; i < groups[gb].cap; i++)
            if (groups[gb].used[i]) set_insert(&u, groups[gb].keys[i]);
        for (size_t i = 0; i < u.cap; i++)
            if (u.used[i] && set_contains(&groups[gc], u.keys[i])) set_insert(&inter, u.keys[i]);
        for (size_t i = 0; i < groups[ga].cap; i++)
            if (groups[ga].used[i] && !set_contains(&groups[gc], groups[ga].keys[i])) set_insert(&diff, groups[ga].keys[i]);
        for (size_t i = 0; i < inter.cap; i++) {
            if (inter.used[i] && (inter.keys[i] % 2ULL) == 0) {
                set_insert(&even_inter, inter.keys[i]);
                elem_sum += inter.keys[i];
            }
        }
        union_sum += u.len;
        inter_sum += even_inter.len;
        diff_sum += diff.len;

        set_free(&u);
        set_free(&inter);
        set_free(&diff);
        set_free(&even_inter);
    }

    printf("set_algebra=%llu:%llu:%llu:%zu:%llu:%llu:%llu:%llu\n",
           (unsigned long long)n_queries,
           (unsigned long long)keys_sum,
           (unsigned long long)vals_len_sum,
           n_groups,
           (unsigned long long)union_sum,
           (unsigned long long)inter_sum,
           (unsigned long long)diff_sum,
           (unsigned long long)elem_sum);
    for (size_t g = 0; g < n_groups; g++) set_free(&groups[g]);
    return 0;
}
