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

static uint64_t g_alloc_count = 0;

static inline void *tracked_malloc(size_t n) {
    g_alloc_count += 1;
    void *p = malloc(n ? n : 1);
    if (!p) abort();
    return p;
}

static inline uint64_t next_random(uint64_t state) {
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

/* Type-specialized stable merge + insertion sorts (zero indirect calls, zero memcpy). */
#define DEFINE_TYPED_SORT(NAME, T, LE_EXPR)                                      \
    static inline void NAME##_ins(T *a, size_t n) {                              \
        for (size_t i = 1; i < n; i++) {                                         \
            T v = a[i];                                                          \
            size_t j = i;                                                        \
            while (j > 0 && !(LE_EXPR(a[j - 1], v))) {                           \
                a[j] = a[j - 1];                                                 \
                j--;                                                             \
            }                                                                    \
            a[j] = v;                                                            \
        }                                                                        \
    }                                                                            \
    static void NAME##_rec(T *a, T *s, size_t n) {                               \
        if (n < 32) {                                                            \
            NAME##_ins(a, n);                                                    \
            return;                                                              \
        }                                                                        \
        size_t mid = n >> 1;                                                     \
        NAME##_rec(a, s, mid);                                                   \
        NAME##_rec(a + mid, s, n - mid);                                         \
        if (LE_EXPR(a[mid - 1], a[mid])) return;                                 \
        size_t i = 0, j = mid, k = 0;                                            \
        while (i < mid && j < n) {                                               \
            if (LE_EXPR(a[i], a[j])) s[k++] = a[i++];                            \
            else s[k++] = a[j++];                                                \
        }                                                                        \
        while (i < mid) s[k++] = a[i++];                                         \
        while (j < n) s[k++] = a[j++];                                           \
        memcpy(a, s, n * sizeof(T));                                             \
    }                                                                            \
    static void NAME(T *a, size_t n) {                                           \
        if (n <= 1) return;                                                      \
        if (n < 32) {                                                            \
            NAME##_ins(a, n);                                                    \
            return;                                                              \
        }                                                                        \
        T *s = (T *)tracked_malloc(n * sizeof(T));                               \
        NAME##_rec(a, s, n);                                                     \
        free(s);                                                                 \
    }

#define LE_U64(a, b) ((a) <= (b))
#define LE_PAIR_KEY(a, b) ((a).key <= (b).key)
#define LE_PAIR_REV(a, b) ((a).key >= (b).key)
#define LE_PAIR_FULL(a, b) ((a).key < (b).key || ((a).key == (b).key && (a).original <= (b).original))
#define LE_ALWAYS_AFTER(a, b) ((void)(a), (void)(b), false)
#define LE_ALWAYS_BEFORE(a, b) ((void)(a), (void)(b), true)
#define LE_INCONSISTENT_PAIR(a, b) ((((a).key + (b).key) % 3 == 0) || (((a).key * 7 + (b).key) % 5 == 0))

DEFINE_TYPED_SORT(sort_u64, uint64_t, LE_U64)
DEFINE_TYPED_SORT(sort_pairs, Pair, LE_PAIR_KEY)
DEFINE_TYPED_SORT(sort_pairs_rev, Pair, LE_PAIR_REV)
DEFINE_TYPED_SORT(sort_pairs_full, Pair, LE_PAIR_FULL)
DEFINE_TYPED_SORT(sort_pairs_after, Pair, LE_ALWAYS_AFTER)
DEFINE_TYPED_SORT(sort_pairs_before, Pair, LE_ALWAYS_BEFORE)
DEFINE_TYPED_SORT(sort_pairs_inconsistent, Pair, LE_INCONSISTENT_PAIR)

static inline uint64_t parse_u64_12(const char *p) {
    uint64_t v = 0;
    for (int i = 0; i < 12; i++) {
        v = v * 10ULL + (uint64_t)(unsigned char)(p[i] - '0');
    }
    return v;
}

static inline void write_u64_12(char *dst, uint64_t v) {
    for (int i = 11; i >= 0; i--) {
        dst[i] = (char)('0' + (v % 10ULL));
        v /= 10ULL;
    }
}

typedef struct {
    char *ptr;
    size_t len;
} OwnedStr;

static OwnedStr str_from_pair(Pair p) {
    /* Exact 62-byte format: "sort property item %012llu at input position %012llu" */
    char *s = (char *)tracked_malloc(64);
    memcpy(s, "sort property item ", 19);
    write_u64_12(s + 19, p.key);
    memcpy(s + 31, " at input position ", 19);
    write_u64_12(s + 50, p.original);
    s[62] = '\0';
    return (OwnedStr){s, 62};
}

static inline Pair pair_from_str(OwnedStr s) {
    return (Pair){parse_u64_12(s.ptr + 19), parse_u64_12(s.ptr + 50)};
}

#define LE_STR_KEY(a, b) (parse_u64_12((a).ptr + 19) <= parse_u64_12((b).ptr + 19))
#define LE_STR_INCONSISTENT(a, b) ((((a).len + (b).len) & 1U) != 0)

DEFINE_TYPED_SORT(sort_strs_key, OwnedStr, LE_STR_KEY)
DEFINE_TYPED_SORT(sort_strs_inconsistent, OwnedStr, LE_STR_INCONSISTENT)

/* Indirect index sort for wide records. */
static const Wide *g_wide_base = NULL;
#define LE_WIDE_IDX(a, b) (g_wide_base[(a)].key <= g_wide_base[(b)].key)
DEFINE_TYPED_SORT(sort_wide_idx, size_t, LE_WIDE_IDX)

static void stable_sort_wide_indirect(Wide *items, size_t n) {
    if (n <= 1) return;
    size_t *idx = (size_t *)tracked_malloc(n * sizeof(size_t));
    for (size_t i = 0; i < n; i++) idx[i] = i;
    g_wide_base = items;
    sort_wide_idx(idx, n);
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

static bool check_stable_sorted(const Pair *sorted, size_t len) {
    uint8_t *seen = (uint8_t *)calloc(len ? len : 1, 1);
    if (!seen) abort();
    for (size_t i = 0; i < len; i++) {
        uint64_t key = sorted[i].key;
        uint64_t orig = sorted[i].original;
        if (orig >= len || seen[orig]) {
            free(seen);
            return false;
        }
        seen[orig] = 1;
        if (i > 0) {
            if (sorted[i - 1].key > key ||
                (sorted[i - 1].key == key && sorted[i - 1].original > orig)) {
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
    sort_pairs_full(a, len);
    sort_pairs_full(b, len);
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

static inline Wide wide_from_pair(Pair p) {
    return (Wide){
        .key = p.key, .original = p.original,
        .pad_a = p.key + 1, .pad_b = p.key + 2, .pad_c = p.key + 3, .pad_d = p.key + 4,
        .pad_e = p.key + 5, .pad_f = p.key + 6, .pad_g = p.key + 7, .pad_h = p.key + 8,
        .pad_i = p.key + 9, .pad_j = p.key + 10, .pad_k = p.original,
    };
}

static inline Pair pair_from_wide(const Wide *w) {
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

    memcpy(work, pairs, len * sizeof(Pair));
    sort_pairs(work, len);
    if (!check_stable_sorted(work, len)) ok = false;

    if (ok) {
        memcpy(work, pairs, len * sizeof(Pair));
        sort_pairs(work, len);
        if (!check_stable_sorted(work, len)) ok = false;
    }

    if (ok) {
        memcpy(work, pairs, len * sizeof(Pair));
        sort_pairs_rev(work, len);
        Pair *neg = (Pair *)tracked_malloc(len * sizeof(Pair));
        for (size_t i = 0; i < len; i++) {
            neg[i] = (Pair){1000000007ULL - pairs[i].key, pairs[i].original};
        }
        sort_pairs(neg, len);
        for (size_t i = 0; i < len; i++) {
            neg[i].key = 1000000007ULL - neg[i].key;
        }
        if (len > 0 && memcmp(work, neg, len * sizeof(Pair)) != 0) ok = false;
        free(neg);
    }

    if (ok) {
        Wide *wides = (Wide *)tracked_malloc(len * sizeof(Wide));
        for (size_t i = 0; i < len; i++) wides[i] = wide_from_pair(pairs[i]);
        stable_sort_wide_indirect(wides, len);
        for (size_t i = 0; i < len; i++) work[i] = pair_from_wide(&wides[i]);
        if (!check_stable_sorted(work, len)) ok = false;
        free(wides);
    }

    if (ok) {
        OwnedStr *strs = (OwnedStr *)tracked_malloc(len * sizeof(OwnedStr));
        for (size_t i = 0; i < len; i++) strs[i] = str_from_pair(pairs[i]);
        sort_strs_key(strs, len);
        for (size_t i = 0; i < len; i++) work[i] = pair_from_str(strs[i]);
        if (!check_stable_sorted(work, len)) ok = false;
        for (size_t i = 0; i < len; i++) free(strs[i].ptr);
        free(strs);
    }

    if (ok) {
        memcpy(work, pairs, len * sizeof(Pair));
        sort_pairs_after(work, len);
        if (!is_permutation(work, pairs, len)) ok = false;
    }

    if (ok) {
        memcpy(work, pairs, len * sizeof(Pair));
        sort_pairs_before(work, len);
        if (!is_permutation(work, pairs, len)) ok = false;
    }

    if (ok) {
        memcpy(work, pairs, len * sizeof(Pair));
        sort_pairs_inconsistent(work, len);
        if (!is_permutation(work, pairs, len)) ok = false;
    }

    if (ok) {
        OwnedStr *strs = (OwnedStr *)tracked_malloc(len * sizeof(OwnedStr));
        for (size_t i = 0; i < len; i++) strs[i] = str_from_pair(pairs[i]);
        sort_strs_inconsistent(strs, len);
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
    sort_u64(small, 31);
    uint64_t after_small = g_alloc_count;
    sort_u64(medium, 1000);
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
