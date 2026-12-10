#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

static inline uint64_t hash_u64(uint64_t x) {
    x ^= x >> 30;
    x *= 0xbf58476d1ce4e5b9ULL;
    x ^= x >> 27;
    x *= 0x94d049bb133111ebULL;
    x ^= x >> 31;
    return x;
}

enum { SLOT_EMPTY = 0, SLOT_FULL = 1, SLOT_TOMB = 2 };

typedef struct {
    uint64_t *keys;
    uint64_t *vals;
    uint8_t *state;
    size_t cap;
    size_t len;
    size_t used;
} HashMap;

static void hm_init(HashMap *m, size_t cap) {
    m->cap = cap;
    m->len = 0;
    m->used = 0;
    m->keys = (uint64_t *)calloc(cap, sizeof(uint64_t));
    m->vals = (uint64_t *)calloc(cap, sizeof(uint64_t));
    m->state = (uint8_t *)calloc(cap, sizeof(uint8_t));
}

static void hm_free(HashMap *m) {
    free(m->keys);
    free(m->vals);
    free(m->state);
}

static void hm_rehash(HashMap *m, size_t new_cap) {
    HashMap nm;
    hm_init(&nm, new_cap);
    size_t mask = new_cap - 1;
    for (size_t i = 0; i < m->cap; i++) {
        if (m->state[i] == SLOT_FULL) {
            size_t idx = (size_t)hash_u64(m->keys[i]) & mask;
            while (nm.state[idx] == SLOT_FULL) idx = (idx + 1) & mask;
            nm.keys[idx] = m->keys[i];
            nm.vals[idx] = m->vals[i];
            nm.state[idx] = SLOT_FULL;
            nm.len++;
            nm.used++;
        }
    }
    hm_free(m);
    *m = nm;
}

static bool hm_get(const HashMap *m, uint64_t k, uint64_t *out) {
    size_t mask = m->cap - 1;
    size_t idx = (size_t)hash_u64(k) & mask;
    for (;;) {
        uint8_t st = m->state[idx];
        if (st == SLOT_EMPTY) return false;
        if (st == SLOT_FULL && m->keys[idx] == k) {
            if (out) *out = m->vals[idx];
            return true;
        }
        idx = (idx + 1) & mask;
    }
}

static void hm_insert(HashMap *m, uint64_t k, uint64_t v) {
    if ((m->used + 1) * 10 >= m->cap * 7) {
        hm_rehash(m, m->len * 2 >= m->cap ? m->cap * 2 : m->cap);
    }
    size_t mask = m->cap - 1;
    size_t idx = (size_t)hash_u64(k) & mask;
    size_t first_tomb = (size_t)-1;
    for (;;) {
        uint8_t st = m->state[idx];
        if (st == SLOT_EMPTY) {
            size_t dst = (first_tomb != (size_t)-1) ? first_tomb : idx;
            if (m->state[dst] == SLOT_EMPTY) m->used++;
            m->keys[dst] = k;
            m->vals[dst] = v;
            m->state[dst] = SLOT_FULL;
            m->len++;
            return;
        }
        if (st == SLOT_FULL && m->keys[idx] == k) {
            m->vals[idx] = v;
            return;
        }
        if (st == SLOT_TOMB && first_tomb == (size_t)-1) first_tomb = idx;
        idx = (idx + 1) & mask;
    }
}

static void hm_remove(HashMap *m, uint64_t k) {
    size_t mask = m->cap - 1;
    size_t idx = (size_t)hash_u64(k) & mask;
    for (;;) {
        uint8_t st = m->state[idx];
        if (st == SLOT_EMPTY) return;
        if (st == SLOT_FULL && m->keys[idx] == k) {
            m->state[idx] = SLOT_TOMB;
            m->len--;
            return;
        }
        idx = (idx + 1) & mask;
    }
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t ops = 160000ULL + extra * 5000ULL;
    const size_t cap = 2048;

    HashMap cache, hot;
    hm_init(&cache, 8192);
    hm_init(&hot, 4096);

    uint64_t *ring = (uint64_t *)calloc(cap, sizeof(uint64_t));
    uint8_t *ring_used = (uint8_t *)calloc(cap, sizeof(uint8_t));
    size_t head = 0;

    uint64_t rng = 0x517cc1b727220a95ULL + extra * 4099ULL;
    uint64_t hits = 0, misses = 0, evictions = 0, hot_hits = 0, acc = 0;

    for (uint64_t i = 0; i < ops; i++) {
        rng = lcg_next(rng);
        uint64_t band = (rng >> 16) % 10ULL;
        uint64_t key = (band < 6)
                           ? (1ULL + ((rng >> 24) % 1024ULL))
                           : (1025ULL + ((rng >> 24) % 16384ULL));
        uint64_t val = 0;
        if (hm_get(&cache, key, &val)) {
            hits++;
            acc += val;
            if (hm_get(&hot, key, NULL)) {
                hot_hits++;
            } else {
                hm_insert(&hot, key, 1);
            }
            if ((hits % 4) == 0) {
                hm_insert(&cache, key, val + i + 1);
            }
        } else {
            misses++;
            if (ring_used[head]) {
                uint64_t old_key = ring[head];
                hm_remove(&cache, old_key);
                hm_remove(&hot, old_key);
                evictions++;
            }
            uint64_t new_val = (key * 2654435761ULL) ^ i;
            hm_insert(&cache, key, new_val);
            ring[head] = key;
            ring_used[head] = 1;
            head = (head + 1) % cap;
        }
        if ((i % 31) == 0) {
            uint64_t inv_key = 1ULL + ((rng >> 40) % 4096ULL);
            hm_remove(&cache, inv_key);
            hm_remove(&hot, inv_key);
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

    free(ring);
    free(ring_used);
    hm_free(&cache);
    hm_free(&hot);
    return 0;
}
