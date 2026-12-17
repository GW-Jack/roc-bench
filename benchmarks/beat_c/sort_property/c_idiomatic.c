#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    uint64_t key;
    uint64_t original;
} Pair;

typedef struct {
    uint64_t key;
    uint64_t original;
    uint64_t pad_a;
    uint64_t pad_b;
    uint64_t pad_c;
    uint64_t pad_d;
    uint64_t pad_e;
    uint64_t pad_f;
    uint64_t pad_g;
    uint64_t pad_h;
    uint64_t pad_i;
    uint64_t pad_j;
    uint64_t pad_k;
} Wide;

typedef int (*CmpFn)(const void *a, const void *b);

static uint64_t g_alloc_count = 0;

static void *tracked_malloc(size_t n) {
    g_alloc_count += 1;
    void *p = malloc(n ? n : 1);
    if (!p) abort();
    return p;
}

static uint64_t next_random(uint64_t state) {
    return state * 6364136223846793005ULL + 1442695040888963407ULL;
}

static uint64_t *random_keys(size_t len, uint64_t seed, uint64_t modulus) {
    uint64_t *keys = (uint64_t *)tracked_malloc(len * sizeof(uint64_t));
    uint64_t state = seed;
    for (size_t i = 0; i < len; i++) {
        state = next_random(state);
        keys[i] = (state >> 33) % modulus;
    }
    return keys;
}

/* Generic stable merge sort with insertion sort below 32 elements. */
static void insertion_sort_generic(uint8_t *base, size_t n, size_t elem_size, CmpFn cmp) {
    uint8_t tmp[128];
    uint8_t *buf = elem_size <= sizeof(tmp) ? tmp : (uint8_t *)tracked_malloc(elem_size);
    for (size_t i = 1; i < n; i++) {
        memcpy(buf, base + i * elem_size, elem_size);
        size_t j = i;
        while (j > 0 && cmp(base + (j - 1) * elem_size, buf) > 0) {
            memcpy(base + j * elem_size, base + (j - 1) * elem_size, elem_size);
            j--;
        }
        memcpy(base + j * elem_size, buf, elem_size);
    }
    if (buf != tmp) free(buf);
}

static void merge_sort_rec(uint8_t *a, uint8_t *scratch, size_t n, size_t elem_size, CmpFn cmp) {
    if (n < 32) {
        insertion_sort_generic(a, n, elem_size, cmp);
        return;
    }
    size_t mid = n / 2;
    merge_sort_rec(a, scratch, mid, elem_size, cmp);
    merge_sort_rec(a + mid * elem_size, scratch, n - mid, elem_size, cmp);
    if (cmp(a + (mid - 1) * elem_size, a + mid * elem_size) <= 0) return;

    size_t i = 0, j = mid, k = 0;
    while (i < mid && j < n) {
        if (cmp(a + i * elem_size, a + j * elem_size) <= 0) {
            memcpy(scratch + k * elem_size, a + i * elem_size, elem_size);
            i++;
        } else {
            memcpy(scratch + k * elem_size, a + j * elem_size, elem_size);
            j++;
        }
        k++;
    }
    if (i < mid) memcpy(scratch + k * elem_size, a + i * elem_size, (mid - i) * elem_size);
    if (j < n) memcpy(scratch + k * elem_size, a + j * elem_size, (n - j) * elem_size);
    memcpy(a, scratch, n * elem_size);
}

static void stable_sort_generic(void *base, size_t n, size_t elem_size, CmpFn cmp) {
    if (n <= 1) return;
    if (n < 32) {
        insertion_sort_generic((uint8_t *)base, n, elem_size, cmp);
        return;
    }
    uint8_t *scratch = (uint8_t *)tracked_malloc(n * elem_size);
    merge_sort_rec((uint8_t *)base, scratch, n, elem_size, cmp);
    free(scratch);
}

/* Indirect stable sort for wide records (allocates indices + scratch). */
static const Wide *g_wide_base = NULL;
static int cmp_wide_idx(const void *a, const void *b) {
    size_t ia = *(const size_t *)a;
    size_t ib = *(const size_t *)b;
    uint64_t ka = g_wide_base[ia].key;
    uint64_t kb = g_wide_base[ib].key;
    return (ka > kb) - (ka < kb);
}

static void stable_sort_wide_indirect(Wide *items, size_t n) {
    if (n <= 1) return;
    size_t *idx = (size_t *)tracked_malloc(n * sizeof(size_t));
    for (size_t i = 0; i < n; i++) idx[i] = i;
    g_wide_base = items;
    stable_sort_generic(idx, n, sizeof(size_t), cmp_wide_idx);
    /* Permute in place using cycle decomposition (no extra Wide array). */
    for (size_t i = 0; i < n; i++) {
        if (idx[i] == i) continue;
        Wide tmp = items[i];
        size_t cur = i;
        while (idx[cur] != i) {
            size_t next = idx[cur];
            items[cur] = items[next];
            idx[cur] = cur;
            cur = next;
        }
        items[cur] = tmp;
        idx[cur] = cur;
    }
    free(idx);
}

static int cmp_u64(const void *a, const void *b) {
    uint64_t x = *(const uint64_t *)a;
    uint64_t y = *(const uint64_t *)b;
    return (x > y) - (x < y);
}

static int cmp_pair_key(const void *a, const void *b) {
    const Pair *pa = (const Pair *)a;
    const Pair *pb = (const Pair *)b;
    return (pa->key > pb->key) - (pa->key < pb->key);
}

static int cmp_pair_key_rev(const void *a, const void *b) {
    const Pair *pa = (const Pair *)a;
    const Pair *pb = (const Pair *)b;
    return (pb->key > pa->key) - (pb->key < pa->key);
}

static int cmp_pair_full(const void *a, const void *b) {
    const Pair *pa = (const Pair *)a;
    const Pair *pb = (const Pair *)b;
    if (pa->key != pb->key) return (pa->key > pb->key) - (pa->key < pb->key);
    return (pa->original > pb->original) - (pa->original < pb->original);
}

static int cmp_always_after(const void *a, const void *b) {
    (void)a;
    (void)b;
    return 1;
}

static int cmp_always_before(const void *a, const void *b) {
    (void)a;
    (void)b;
    return -1;
}

static int cmp_inconsistent_pair(const void *a, const void *b) {
    uint64_t l = ((const Pair *)a)->key;
    uint64_t r = ((const Pair *)b)->key;
    if ((l + r) % 3 == 0) return -1;
    if ((l * 7 + r) % 5 == 0) return 0;
    return 1;
}

typedef struct {
    char *ptr;
    size_t len;
} OwnedStr;

static inline void write_u64_12(char *dst, uint64_t v) {
    for (int i = 11; i >= 0; i--) {
        dst[i] = (char)('0' + (v % 10ULL));
        v /= 10ULL;
    }
}

static inline uint64_t parse_u64_12(const char *p) {
    uint64_t v = 0;
    for (int i = 0; i < 12; i++) {
        v = v * 10ULL + (uint64_t)(unsigned char)(p[i] - '0');
    }
    return v;
}

static OwnedStr str_from_pair(Pair p) {
    char *s = (char *)tracked_malloc(64);
    memcpy(s, "sort property item ", 19);
    write_u64_12(s + 19, p.key);
    memcpy(s + 31, " at input position ", 19);
    write_u64_12(s + 50, p.original);
    s[62] = '\0';
    return (OwnedStr){s, 62};
}

static Pair pair_from_str(OwnedStr s) {
    if (s.len != 62 || memcmp(s.ptr, "sort property item ", 19) != 0 ||
        memcmp(s.ptr + 31, " at input position ", 19) != 0) {
        return (Pair){1000000000ULL, 1000000000ULL};
    }
    return (Pair){parse_u64_12(s.ptr + 19), parse_u64_12(s.ptr + 50)};
}

static int cmp_str_pair(const void *a, const void *b) {
    Pair pa = pair_from_str(*(const OwnedStr *)a);
    Pair pb = pair_from_str(*(const OwnedStr *)b);
    return (pa.key > pb.key) - (pa.key < pb.key);
}

static int cmp_inconsistent_str(const void *a, const void *b) {
    size_t la = ((const OwnedStr *)a)->len;
    size_t lb = ((const OwnedStr *)b)->len;
    return ((la + lb) % 2 == 0) ? 1 : -1;
}

static bool check_stable_sorted(const Pair *sorted, size_t len) {
    bool *seen = (bool *)calloc(len ? len : 1, sizeof(bool));
    if (!seen) abort();
    for (size_t i = 0; i < len; i++) {
        uint64_t key = sorted[i].key;
        uint64_t orig = sorted[i].original;
        if (orig >= len || seen[orig]) {
            free(seen);
            return false;
        }
        seen[orig] = true;
        if (i > 0) {
            if (sorted[i - 1].key > key) {
                free(seen);
                return false;
            }
            if (sorted[i - 1].key == key && sorted[i - 1].original > orig) {
                free(seen);
                return false;
            }
        }
    }
    free(seen);
    return true;
}

static bool is_permutation(const Pair *result, const Pair *input, size_t len) {
    Pair *a = (Pair *)tracked_malloc(len * sizeof(Pair));
    Pair *b = (Pair *)tracked_malloc(len * sizeof(Pair));
    memcpy(a, result, len * sizeof(Pair));
    memcpy(b, input, len * sizeof(Pair));
    stable_sort_generic(a, len, sizeof(Pair), cmp_pair_full);
    stable_sort_generic(b, len, sizeof(Pair), cmp_pair_full);
    bool eq = (len == 0) || (memcmp(a, b, len * sizeof(Pair)) == 0);
    free(a);
    free(b);
    return eq;
}

static uint64_t *keys_for_shape(int shape, size_t len, uint64_t seed) {
    if (shape == 0) return random_keys(len, seed, 1000000007ULL);
    if (shape == 1) return random_keys(len, seed, 3ULL);
    uint64_t *keys = (uint64_t *)tracked_malloc(len * sizeof(uint64_t));
    for (size_t i = 0; i < len; i++) {
        switch (shape) {
            case 2: keys[i] = (uint64_t)i; break;
            case 3: keys[i] = (uint64_t)(len - i); break;
            case 4: keys[i] = (uint64_t)(i % 37); break;
            case 5: keys[i] = 42ULL; break;
            case 6: keys[i] = (uint64_t)((i % 100) + ((i / 100) * 7) % 11); break;
            default: keys[i] = (uint64_t)(i * 2 < len ? i : len - i); break;
        }
    }
    return keys;
}

static Wide wide_from_pair(Pair p) {
    return (Wide){
        .key = p.key, .original = p.original,
        .pad_a = p.key + 1, .pad_b = p.key + 2, .pad_c = p.key + 3, .pad_d = p.key + 4,
        .pad_e = p.key + 5, .pad_f = p.key + 6, .pad_g = p.key + 7, .pad_h = p.key + 8,
        .pad_i = p.key + 9, .pad_j = p.key + 10, .pad_k = p.original,
    };
}

static Pair pair_from_wide(const Wide *w) {
    if (w->pad_a == w->key + 1 && w->pad_k == w->original) {
        return (Pair){w->key, w->original};
    }
    return (Pair){w->key, 1000000000ULL};
}

static bool check_shape(int shape, size_t len, uint64_t seed) {
    uint64_t *keys = keys_for_shape(shape, len, seed);
    Pair *pairs = (Pair *)tracked_malloc(len * sizeof(Pair));
    for (size_t i = 0; i < len; i++) {
        pairs[i] = (Pair){keys[i], (uint64_t)i};
    }
    free(keys);

    bool ok = true;
    Pair *work = (Pair *)tracked_malloc(len * sizeof(Pair));

    /* 1. Narrow items */
    memcpy(work, pairs, len * sizeof(Pair));
    stable_sort_generic(work, len, sizeof(Pair), cmp_pair_key);
    if (!check_stable_sorted(work, len)) ok = false;

    /* 2. sort_by projection */
    if (ok) {
        memcpy(work, pairs, len * sizeof(Pair));
        stable_sort_generic(work, len, sizeof(Pair), cmp_pair_key);
        if (!check_stable_sorted(work, len)) ok = false;
    }

    /* 3. Reversed sort vs negated keys */
    if (ok) {
        memcpy(work, pairs, len * sizeof(Pair));
        stable_sort_generic(work, len, sizeof(Pair), cmp_pair_key_rev);
        Pair *neg = (Pair *)tracked_malloc(len * sizeof(Pair));
        for (size_t i = 0; i < len; i++) {
            neg[i] = (Pair){1000000007ULL - pairs[i].key, pairs[i].original};
        }
        stable_sort_generic(neg, len, sizeof(Pair), cmp_pair_key);
        for (size_t i = 0; i < len; i++) {
            neg[i].key = 1000000007ULL - neg[i].key;
        }
        if (len > 0 && memcmp(work, neg, len * sizeof(Pair)) != 0) ok = false;
        free(neg);
    }

    /* 4. Wide items via index sort */
    if (ok) {
        Wide *wides = (Wide *)tracked_malloc(len * sizeof(Wide));
        for (size_t i = 0; i < len; i++) wides[i] = wide_from_pair(pairs[i]);
        stable_sort_wide_indirect(wides, len);
        for (size_t i = 0; i < len; i++) work[i] = pair_from_wide(&wides[i]);
        if (!check_stable_sorted(work, len)) ok = false;
        free(wides);
    }

    /* 5. Heap-allocated strings */
    if (ok) {
        OwnedStr *strs = (OwnedStr *)tracked_malloc(len * sizeof(OwnedStr));
        for (size_t i = 0; i < len; i++) strs[i] = str_from_pair(pairs[i]);
        stable_sort_generic(strs, len, sizeof(OwnedStr), cmp_str_pair);
        for (size_t i = 0; i < len; i++) work[i] = pair_from_str(strs[i]);
        if (!check_stable_sorted(work, len)) ok = false;
        for (size_t i = 0; i < len; i++) free(strs[i].ptr);
        free(strs);
    }

    /* 6. Always-After comparator */
    if (ok) {
        memcpy(work, pairs, len * sizeof(Pair));
        stable_sort_generic(work, len, sizeof(Pair), cmp_always_after);
        if (!is_permutation(work, pairs, len)) ok = false;
    }

    /* 7. Always-Before comparator */
    if (ok) {
        memcpy(work, pairs, len * sizeof(Pair));
        stable_sort_generic(work, len, sizeof(Pair), cmp_always_before);
        if (!is_permutation(work, pairs, len)) ok = false;
    }

    /* 8. Inconsistent pair comparator */
    if (ok) {
        memcpy(work, pairs, len * sizeof(Pair));
        stable_sort_generic(work, len, sizeof(Pair), cmp_inconsistent_pair);
        if (!is_permutation(work, pairs, len)) ok = false;
    }

    /* 9. Inconsistent string comparator */
    if (ok) {
        OwnedStr *strs = (OwnedStr *)tracked_malloc(len * sizeof(OwnedStr));
        for (size_t i = 0; i < len; i++) strs[i] = str_from_pair(pairs[i]);
        stable_sort_generic(strs, len, sizeof(OwnedStr), cmp_inconsistent_str);
        for (size_t i = 0; i < len; i++) work[i] = pair_from_str(strs[i]);
        if (!is_permutation(work, pairs, len)) ok = false;
        for (size_t i = 0; i < len; i++) free(strs[i].ptr);
        free(strs);
    }

    free(work);
    free(pairs);
    return ok;
}

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    uint64_t seed = (uint64_t)extra + 17ULL;

    static const size_t lengths[] = {
        0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 95, 96, 97,
        127, 131, 132, 133, 255, 256, 300, 511, 512, 1000, 2047, 2048, 2049, 2500, 4096, 6000
    };
    const size_t n_lengths = sizeof(lengths) / sizeof(lengths[0]);
    const int n_shapes = 8;

    size_t failures = 0;
    for (size_t li = 0; li < n_lengths; li++) {
        for (int shape = 0; shape < n_shapes; shape++) {
            if (!check_shape(shape, lengths[li], seed + (uint64_t)lengths[li])) {
                failures += 1;
            }
        }
    }

    uint64_t *small = random_keys(31, seed, 1000);
    uint64_t *medium = random_keys(1000, seed, 1000);
    uint64_t *wkeys = random_keys(1000, seed, 1000);
    Wide *wide = (Wide *)tracked_malloc(1000 * sizeof(Wide));
    for (size_t i = 0; i < 1000; i++) wide[i] = wide_from_pair((Pair){wkeys[i], (uint64_t)i});
    free(wkeys);

    uint64_t before = g_alloc_count;
    stable_sort_generic(small, 31, sizeof(uint64_t), cmp_u64);
    uint64_t after_small = g_alloc_count;
    stable_sort_generic(medium, 1000, sizeof(uint64_t), cmp_u64);
    uint64_t after_medium = g_alloc_count;
    stable_sort_wide_indirect(wide, 1000);
    uint64_t after_wide = g_alloc_count;

    printf("sort property checks: %zu, failures: %zu, lengths: 31 1000 1000, in-place allocations: %llu %llu %llu\n",
           n_lengths * (size_t)n_shapes, failures,
           (unsigned long long)(after_small - before),
           (unsigned long long)(after_medium - after_small),
           (unsigned long long)(after_wide - after_medium));

    free(small);
    free(medium);
    free(wide);
    return failures == 0 ? 0 : 1;
}
