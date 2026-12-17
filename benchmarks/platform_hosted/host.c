// Minimal deterministic host for hosted-effect ABI boundary benchmarking.
#if !defined(__APPLE__)
#define _GNU_SOURCE
#endif

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if defined(__APPLE__)
#include <malloc/malloc.h>
#elif defined(__linux__)
#include <malloc.h>
#endif

typedef struct {
    uint8_t *bytes;
    size_t capacity_or_alloc_ptr;
    size_t length;
} RocStr;

_Static_assert(sizeof(RocStr) == 24, "64-bit RocStr layout assumed");

typedef struct {
    uint64_t a;
    uint64_t b;
    uint64_t c;
    uint64_t d;
} BenchRec;

extern RocStr roc_run(RocStr input);

static int g_track_alloc = 0;
static uint64_t g_alloc_count = 0;
static uint64_t g_alloc_bytes = 0;

static inline size_t host_usable_size(void *ptr) {
#if defined(__APPLE__)
    return malloc_size(ptr);
#elif defined(__linux__)
    return malloc_usable_size(ptr);
#else
    (void)ptr;
    abort();
#endif
}

__attribute__((visibility("hidden")))
void roc_dealloc(void *ptr, size_t alignment);

static void roc_str_decref(RocStr s) {
    const uint8_t *raw = (const uint8_t *)&s;
    if ((raw[sizeof(RocStr) - 1] & 0x80u) != 0) return; // small string (SSO)
    if (!s.bytes) return;
    uint8_t *base = (s.capacity_or_alloc_ptr & 1u)
        ? (uint8_t *)(s.capacity_or_alloc_ptr & ~(size_t)1u)
        : s.bytes;
    if (!base) return;
    intptr_t *rc = ((intptr_t *)base) - 1;
    intptr_t cur = __atomic_load_n(rc, __ATOMIC_RELAXED);
    if (cur == 0) return; // REFCOUNT_STATIC_DATA
    if (cur < 0) abort(); // poisoned / frame / double-free
    if (__atomic_fetch_sub(rc, 1, __ATOMIC_ACQ_REL) == 1) {
        roc_dealloc(rc, sizeof(size_t));
    }
}

uint64_t roc_host_mix_u64(uint64_t x, uint64_t y) {
    uint64_t z = (x ^ (y * 0x9e3779b97f4a7c15ULL)) + 0xbf58476d1ce4e5b9ULL;
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
    return z ^ (z >> 27);
}

BenchRec roc_host_step_rec(BenchRec r) {
    BenchRec out;
    out.a = r.a + (r.b ^ 0x517cc1b727220a95ULL);
    out.b = (r.b * 6364136223846793005ULL) + r.c + 1ULL;
    out.c = r.c ^ (r.d >> 13) ^ (out.a << 7);
    out.d = r.d + (out.b >> 17) + 3ULL;
    return out;
}

uint64_t roc_host_hash_str(RocStr s, uint64_t seed) {
    const uint8_t *raw = (const uint8_t *)&s;
    const uint8_t *ptr;
    size_t len;
    if ((raw[sizeof(RocStr) - 1] & 0x80u) != 0) {
        ptr = raw;
        len = (size_t)(raw[sizeof(RocStr) - 1] & 0x7fu);
    } else {
        ptr = s.bytes;
        len = s.length;
    }
    uint64_t h = seed ^ 0xcbf29ce484222325ULL;
    for (size_t i = 0; i < len; i++) {
        h ^= (uint64_t)ptr[i];
        h *= 0x100000001b3ULL;
    }
    roc_str_decref(s);
    return h;
}

__attribute__((visibility("hidden")))
void *roc_alloc(size_t length, size_t alignment) {
    if (__builtin_expect(g_track_alloc, 0)) {
        __atomic_fetch_add(&g_alloc_count, 1, __ATOMIC_RELAXED);
        __atomic_fetch_add(&g_alloc_bytes, (uint64_t)length, __ATOMIC_RELAXED);
    }
    if (length == 0) length = 1;
    if (alignment <= 16) {
        void *p = malloc(length);
        if (!p) abort();
        return p;
    }
    void *p = NULL;
    if (posix_memalign(&p, alignment, length) != 0 || !p) abort();
    return p;
}

__attribute__((visibility("hidden")))
void roc_dealloc(void *ptr, size_t alignment) {
    (void)alignment;
    free(ptr);
}

__attribute__((visibility("hidden")))
void *roc_realloc(void *ptr, size_t new_length, size_t alignment) {
    if (__builtin_expect(g_track_alloc, 0)) {
        __atomic_fetch_add(&g_alloc_count, 1, __ATOMIC_RELAXED);
        __atomic_fetch_add(&g_alloc_bytes, (uint64_t)new_length, __ATOMIC_RELAXED);
    }
    if (new_length == 0) new_length = 1;
    if (alignment <= 16) {
        void *p = realloc(ptr, new_length);
        if (!p) abort();
        return p;
    }
    void *p = NULL;
    if (posix_memalign(&p, alignment, new_length) != 0 || !p) abort();
    if (ptr) {
        size_t old_sz = host_usable_size(ptr);
        size_t copy_sz = old_sz < new_length ? old_sz : new_length;
        memcpy(p, ptr, copy_sz);
        free(ptr);
    }
    return p;
}

__attribute__((visibility("hidden")))
void roc_dbg(const uint8_t *bytes, size_t len) {
    fwrite(bytes, 1, len, stderr);
    fputc('\n', stderr);
}

__attribute__((visibility("hidden")))
void roc_expect_failed(const uint8_t *bytes, size_t len) {
    fwrite(bytes, 1, len, stderr);
    fputc('\n', stderr);
    abort();
}

__attribute__((visibility("hidden")))
void roc_crashed(const uint8_t *bytes, size_t len) {
    fputs("ROC CRASHED: ", stderr);
    fwrite(bytes, 1, len, stderr);
    fputc('\n', stderr);
    abort();
}

int main(int argc, char **argv) {
    (void)argv;
    g_track_alloc = (getenv("ROC_BENCH_ALLOC_STATS") != NULL);
    RocStr input;
    memset(&input, 0, sizeof(input));
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    uint8_t *in_raw = (uint8_t *)&input;
    for (size_t i = 0; i < extra; i++) in_raw[i] = 'a';
    in_raw[sizeof(RocStr) - 1] = (uint8_t)(0x80u | extra);

    RocStr out = roc_run(input);
    const uint8_t *out_raw = (const uint8_t *)&out;
    uint8_t flag = out_raw[sizeof(RocStr) - 1];
    if ((flag & 0x80u) != 0) {
        size_t len = (size_t)(flag & 0x7fu);
        fwrite(out_raw, 1, len, stdout);
    } else if (out.bytes && out.length > 0) {
        fwrite(out.bytes, 1, out.length, stdout);
    }
    fputc('\n', stdout);
    if (getenv("ROC_BENCH_ALLOC_STATS") != NULL) {
        fprintf(stderr, "ROC_ALLOC_STATS|%llu|%llu\n",
                (unsigned long long)g_alloc_count,
                (unsigned long long)g_alloc_bytes);
    }
    return 0;
}
