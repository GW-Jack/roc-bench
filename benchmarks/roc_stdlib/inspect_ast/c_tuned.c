#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static inline char *put_lit(char *p, const char *s, size_t n) {
    memcpy(p, s, n);
    return p + n;
}

static inline char *put_u64(char *p, uint64_t v) {
    char tmp[24];
    int n = 0;
    do { tmp[n++] = (char)('0' + (v % 10)); v /= 10; } while (v);
    while (n--) *p++ = tmp[n];
    return p;
}

static inline char *put_i64(char *p, int64_t v) {
    uint64_t u;
    if (v < 0) { *p++ = '-'; u = (uint64_t)(-(v + 1)) + 1ULL; }
    else u = (uint64_t)v;
    return put_u64(p, u);
}

static char *render_direct(char *p, unsigned depth, uint64_t seed) {
    uint64_t s1 = seed * 6364136223846793005ULL + 1442695040888963407ULL;
    if (depth == 0) {
        if (((s1 >> 16) & 1ULL) == 0) {
            int64_t lit = (int64_t)((s1 >> 24) % 2001ULL) - 1000;
            p = put_lit(p, "Lit(", 4);
            p = put_i64(p, lit);
            *p++ = ')';
        } else {
            p = put_lit(p, "Var(\"v_", 7);
            p = put_u64(p, (s1 >> 24) & 63ULL);
            p = put_lit(p, "\")", 2);
        }
        return p;
    }
    uint64_t kind = (s1 >> 16) % 3ULL;
    if (kind == 0) {
        p = put_lit(p, "Add(", 4);
        p = render_direct(p, depth - 1, s1);
        p = put_lit(p, ", ", 2);
        p = render_direct(p, depth - 1, s1 ^ 0x9e3779b97f4a7c15ULL);
        *p++ = ')';
    } else if (kind == 1) {
        p = put_lit(p, "Call({ args: [", 14);
        p = render_direct(p, depth - 1, s1);
        p = put_lit(p, ", ", 2);
        p = render_direct(p, depth - 1, s1 + 17ULL);
        p = put_lit(p, "], name: \"fn_", 13);
        p = put_u64(p, (s1 >> 32) & 15ULL);
        p = put_lit(p, "\" })", 4);
    } else {
        p = put_lit(p, "Call({ args: [", 14);
        p = render_direct(p, depth - 1, s1);
        p = put_lit(p, "], name: \"op_", 13);
        p = put_u64(p, (s1 >> 32) & 7ULL);
        p = put_lit(p, "\" })", 4);
    }
    return p;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t trees = 5400ULL + extra * 180ULL;

    char *buf = (char *)malloc(65536);
    uint64_t total_bytes = 0;
    uint64_t hash = 1469598103934665603ULL;

    for (uint64_t i = 0; i < trees; i++) {
        char *end = render_direct(buf, 4, 0xabcdef1234567891ULL + i * 1000003ULL + extra * 37ULL);
        size_t len = (size_t)(end - buf);
        total_bytes += len;
        if ((i & 15) == 0) {
            for (size_t k = 0; k < len; k++) {
                hash = (hash ^ (uint64_t)(uint8_t)buf[k]) * 1099511628211ULL;
            }
        }
    }

    printf("inspect_ast=%llu:%llu:%llu\n",
           (unsigned long long)trees,
           (unsigned long long)total_bytes,
           (unsigned long long)hash);
    free(buf);
    return 0;
}
