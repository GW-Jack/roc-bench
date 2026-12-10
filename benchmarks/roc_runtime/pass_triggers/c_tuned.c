#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    uint64_t step;
    int64_t a0, a1, a2, a3, a4, a5, a6, a7;
    uint64_t b0, b1, rng;
} LedgerState;

static inline void advance_inplace(LedgerState *st, uint64_t depth) {
    for (uint64_t k = 0; k <= depth; k++) {
        uint64_t s1 = st->rng * 6364136223846793005ULL + 1442695040888963407ULL;
        int64_t d0 = (int64_t)((s1 >> 16) % 31ULL) - 15;
        int64_t d1 = (int64_t)((s1 >> 24) % 29ULL) - 14;
        int64_t d2 = (int64_t)((s1 >> 32) % 23ULL) - 11;
        int64_t d3 = (int64_t)((s1 >> 40) % 19ULL) - 9;
        int64_t oa0 = st->a0, oa1 = st->a1, oa2 = st->a2, oa7 = st->a7;
        st->step += 1;
        st->a0 = (int64_t)((uint64_t)oa0 + (uint64_t)d0 + (uint64_t)(oa7 / 8));
        st->a1 = (int64_t)((uint64_t)oa1 + (uint64_t)d1 - (uint64_t)(oa0 / 16));
        st->a2 = (int64_t)((uint64_t)oa2 + (uint64_t)d2 + (uint64_t)(oa1 / 16));
        st->a3 = (int64_t)((uint64_t)st->a3 + (uint64_t)d3 - (uint64_t)(oa2 / 16));
        st->a4 = (int64_t)((uint64_t)st->a4 + (uint64_t)(d0 - d1));
        st->a5 = (int64_t)((uint64_t)st->a5 + (uint64_t)(d1 - d2));
        st->a6 = (int64_t)((uint64_t)st->a6 + (uint64_t)(d2 - d3));
        st->a7 = (int64_t)((uint64_t)oa7 + (uint64_t)(d3 + d0));
        st->b0 += (s1 >> 48);
        st->b1 ^= (s1 >> 20);
        st->rng = s1;
    }
}

static inline char *fmt_u64(char *p, uint64_t v) {
    char tmp[24];
    int n = 0;
    do { tmp[n++] = (char)('0' + (v % 10)); v /= 10; } while (v);
    while (n--) *p++ = tmp[n];
    return p;
}

static inline char *fmt_i64(char *p, int64_t v) {
    uint64_t u;
    if (v < 0) { *p++ = '-'; u = (uint64_t)(-(v + 1)) + 1ULL; }
    else u = (uint64_t)v;
    return fmt_u64(p, u);
}

static char *fmt_trace(char *p, uint64_t id, int64_t val, uint64_t depth) {
    if (depth == 0) {
        p = fmt_u64(p, id);
        *p++ = ':';
        return fmt_i64(p, val);
    }
    p = fmt_trace(p, id + 1, (int64_t)((uint64_t)val + 7ULL), depth - 1);
    *p++ = '/';
    return fmt_u64(p, id % 97ULL);
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t box_iters = 780000ULL + extra * 30000ULL;
    const uint64_t str_iters = 48000ULL + extra * 1500ULL;

    LedgerState st = {0, 10, -20, 30, -40, 50, -60, 70, -80, 1, 0x55aa, 0x123456789abcdef1ULL + extra * 4093ULL};
    advance_inplace(&st, 1);
    advance_inplace(&st, 0);
    for (uint64_t i = 0; i < box_iters; i++) {
        advance_inplace(&st, i % 3);
    }

    char *buf = (char *)malloc(65536);
    char *p = buf;
    uint64_t str_bytes = 0;
    uint64_t str_hash = 1469598103934665603ULL;
    for (uint64_t j = 0; j < str_iters; j++) {
        p = fmt_trace(p, j, (int64_t)((uint64_t)st.a0 + j), j % 3);
        *p++ = ';';
        size_t len = (size_t)(p - buf);
        if (len >= 32768) {
            str_bytes += len;
            for (size_t k = 0; k < len; k++) {
                str_hash = (str_hash ^ (uint64_t)(uint8_t)buf[k]) * 1099511628211ULL;
            }
            p = buf;
        }
    }
    size_t rem = (size_t)(p - buf);
    str_bytes += rem;
    for (size_t k = 0; k < rem; k++) {
        str_hash = (str_hash ^ (uint64_t)(uint8_t)buf[k]) * 1099511628211ULL;
    }

    uint64_t st_chk = ((uint64_t)st.a0 + (uint64_t)st.a3 * 31ULL + (uint64_t)st.a7 * 131ULL) ^ st.b0 ^ st.b1;
    printf("pass_triggers=%llu:%llu:%llu:%llu:%llu\n",
           (unsigned long long)box_iters,
           (unsigned long long)st.step,
           (unsigned long long)st_chk,
           (unsigned long long)str_bytes,
           (unsigned long long)str_hash);

    free(buf);
    return 0;
}
