#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

static inline size_t hash_idx(uint64_t k, size_t mask) {
    return (size_t)((k * 11400714819323198485ULL) >> 48) & mask;
}

// Backward-shift deletion open-addressing table (zero tombstones, cache-friendly)
typedef struct {
    uint64_t key;
    uint64_t val;
} Entry;

typedef struct {
    Entry *entries;
    size_t mask;
    size_t len;
} FlatMap;

static void fm_init(FlatMap *m, size_t cap) {
    m->entries = (Entry *)calloc(cap, sizeof(Entry));
    m->mask = cap - 1;
    m->len = 0;
}

static inline bool fm_get(const FlatMap *m, uint64_t k, uint64_t *out) {
    size_t i = hash_idx(k, m->mask);
    for (;;) {
        uint64_t ek = m->entries[i].key;
        if (ek == 0) return false;
        if (ek == k) {
            if (out) *out = m->entries[i].val;
            return true;
        }
        i = (i + 1) & m->mask;
    }
}

static inline void fm_insert(FlatMap *m, uint64_t k, uint64_t v) {
    size_t i = hash_idx(k, m->mask);
    for (;;) {
        uint64_t ek = m->entries[i].key;
        if (ek == 0) {
            m->entries[i].key = k;
            m->entries[i].val = v;
            m->len++;
            return;
        }
        if (ek == k) {
            m->entries[i].val = v;
            return;
        }
        i = (i + 1) & m->mask;
    }
}

static inline void fm_remove(FlatMap *m, uint64_t k) {
    size_t mask = m->mask;
    size_t i = hash_idx(k, mask);
    for (;;) {
        uint64_t ek = m->entries[i].key;
        if (ek == 0) return;
        if (ek == k) break;
        i = (i + 1) & mask;
    }
    m->len--;
    size_t hole = i;
    size_t cur = (hole + 1) & mask;
    while (m->entries[cur].key != 0) {
        size_t home = hash_idx(m->entries[cur].key, mask);
        if (((cur - home) & mask) >= ((cur - hole) & mask)) {
            m->entries[hole] = m->entries[cur];
            hole = cur;
        }
        cur = (cur + 1) & mask;
    }
    m->entries[hole].key = 0;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t ops = 160000ULL + extra * 5000ULL;
    const size_t cap = 2048;

    FlatMap cache, hot;
    fm_init(&cache, 8192);
    fm_init(&hot, 8192);

    uint64_t ring[2048] = {0};
    uint8_t ring_used[2048] = {0};
    size_t head = 0;

    uint64_t rng = 0x517cc1b727220a95ULL + extra * 4099ULL;
    uint64_t hits = 0, misses = 0, evictions = 0, hot_hits = 0, acc = 0;

    for (uint64_t i = 0; i < ops; i++) {
        rng = lcg_next(rng);
        uint64_t band = (rng >> 16) % 10ULL;
        uint64_t key = (band < 6)
                           ? (1ULL + ((rng >> 24) & 1023ULL))
                           : (1025ULL + ((rng >> 24) & 16383ULL));
        uint64_t val = 0;
        if (fm_get(&cache, key, &val)) {
            hits++;
            acc += val;
            if (fm_get(&hot, key, NULL)) {
                hot_hits++;
            } else {
                fm_insert(&hot, key, 1);
            }
            if ((hits & 3) == 0) {
                fm_insert(&cache, key, val + i + 1);
            }
        } else {
            misses++;
            if (ring_used[head]) {
                uint64_t old_key = ring[head];
                fm_remove(&cache, old_key);
                fm_remove(&hot, old_key);
                evictions++;
            }
            uint64_t new_val = (key * 2654435761ULL) ^ i;
            fm_insert(&cache, key, new_val);
            ring[head] = key;
            ring_used[head] = 1;
            head = (head + 1) & 2047;
        }
        if ((i % 31) == 0) {
            uint64_t inv_key = 1ULL + ((rng >> 40) & 4095ULL);
            fm_remove(&cache, inv_key);
            fm_remove(&hot, inv_key);
        }
    }

    printf("lru_cache_dict=%llu:%llu:%llu:%llu:%llu:%zu:%zu:%llu\n",
           (unsigned long long)ops,
           (unsigned long long)hits,
           (unsigned long long)misses,
           (unsigned long long)evictions,
           (unsigned long long)hot_hits,
           cache.len,
           hot.len,
           (unsigned long long)acc);

    free(cache.entries);
    free(hot.entries);
    return 0;
}
