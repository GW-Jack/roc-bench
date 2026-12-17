#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    uint64_t step;
    int64_t a0, a1, a2, a3, a4, a5, a6, a7;
    uint64_t b0, b1, rng;
} LedgerState;

static LedgerState advance_state(LedgerState st, uint64_t depth) {
    for (;;) {
        uint64_t s1 = st.rng * 6364136223846793005ULL + 1442695040888963407ULL;
        int64_t d0 = (int64_t)((s1 >> 16) % 31ULL) - 15;
        int64_t d1 = (int64_t)((s1 >> 24) % 29ULL) - 14;
        int64_t d2 = (int64_t)((s1 >> 32) % 23ULL) - 11;
        int64_t d3 = (int64_t)((s1 >> 40) % 19ULL) - 9;
        LedgerState next = {
            st.step + 1,
            (int64_t)((uint64_t)st.a0 + (uint64_t)d0 + (uint64_t)(st.a7 / 8)),
            (int64_t)((uint64_t)st.a1 + (uint64_t)d1 - (uint64_t)(st.a0 / 16)),
            (int64_t)((uint64_t)st.a2 + (uint64_t)d2 + (uint64_t)(st.a1 / 16)),
            (int64_t)((uint64_t)st.a3 + (uint64_t)d3 - (uint64_t)(st.a2 / 16)),
            (int64_t)((uint64_t)st.a4 + (uint64_t)(d0 - d1)),
            (int64_t)((uint64_t)st.a5 + (uint64_t)(d1 - d2)),
            (int64_t)((uint64_t)st.a6 + (uint64_t)(d2 - d3)),
            (int64_t)((uint64_t)st.a7 + (uint64_t)(d3 + d0)),
            st.b0 + (s1 >> 48),
            st.b1 ^ (s1 >> 20),
            s1,
        };
        if (depth == 0) return next;
        st = next;
        depth--;
    }
}

typedef struct {
    char *data;
    size_t len;
    size_t cap;
} StrBuf;

static void sb_append(StrBuf *sb, const char *s, size_t n) {
    if (sb->len + n + 1 > sb->cap) {
        size_t nc = sb->cap ? sb->cap * 2 : 65536;
        while (nc < sb->len + n + 1) nc *= 2;
        sb->data = (char *)realloc(sb->data, nc);
        sb->cap = nc;
    }
    memcpy(sb->data + sb->len, s, n);
    sb->len += n;
}

static void sb_append_u64(StrBuf *sb, uint64_t v) {
    char tmp[24];
    size_t n = 0;
    do { tmp[n++] = (char)('0' + (v % 10ULL)); v /= 10ULL; } while (v != 0);
    for (size_t i = 0; i < n / 2; i++) {
        char c = tmp[i];
        tmp[i] = tmp[n - 1 - i];
        tmp[n - 1 - i] = c;
    }
    sb_append(sb, tmp, n);
}

static void sb_append_i64(StrBuf *sb, int64_t v) {
    if (v < 0) {
        sb_append(sb, "-", 1);
        sb_append_u64(sb, (uint64_t)(-(v + 1)) + 1ULL);
    } else {
        sb_append_u64(sb, (uint64_t)v);
    }
}

static void format_trace(StrBuf *sb, uint64_t id, int64_t val, uint64_t depth) {
    if (depth == 0) {
        sb_append_u64(sb, id);
        sb_append(sb, ":", 1);
        sb_append_i64(sb, val);
    } else {
        format_trace(sb, id + 1, (int64_t)((uint64_t)val + 7ULL), depth - 1);
        sb_append(sb, "/", 1);
        sb_append_u64(sb, id % 97ULL);
    }
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t box_iters = 780000ULL + extra * 30000ULL;
    const uint64_t str_iters = 48000ULL + extra * 1500ULL;

    LedgerState *b = (LedgerState *)malloc(sizeof(LedgerState));
    *b = (LedgerState){0, 10, -20, 30, -40, 50, -60, 70, -80, 1, 0x55aa, 0x123456789abcdef1ULL + extra * 4093ULL};

    *b = advance_state(*b, 1);
    *b = advance_state(*b, 0);
    for (uint64_t i = 0; i < box_iters; i++) {
        *b = advance_state(*b, i % 3);
    }

    StrBuf buf = {(char *)malloc(65536), 0, 65536};
    uint64_t str_bytes = 0;
    uint64_t str_hash = 1469598103934665603ULL;
    for (uint64_t j = 0; j < str_iters; j++) {
        format_trace(&buf, j, (int64_t)((uint64_t)b->a0 + j), j % 3);
        sb_append(&buf, ";", 1);
        if (buf.len >= 32768) {
            str_bytes += buf.len;
            for (size_t k = 0; k < buf.len; k++) {
                str_hash = (str_hash ^ (uint64_t)(uint8_t)buf.data[k]) * 1099511628211ULL;
            }
            buf.len = 0;
        }
    }
    str_bytes += buf.len;
    for (size_t k = 0; k < buf.len; k++) {
        str_hash = (str_hash ^ (uint64_t)(uint8_t)buf.data[k]) * 1099511628211ULL;
    }

    uint64_t st_chk = ((uint64_t)b->a0 + (uint64_t)b->a3 * 31ULL + (uint64_t)b->a7 * 131ULL) ^ b->b0 ^ b->b1;
    printf("pass_triggers=%llu:%llu:%llu:%llu:%llu\n",
           (unsigned long long)box_iters,
           (unsigned long long)b->step,
           (unsigned long long)st_chk,
           (unsigned long long)str_bytes,
           (unsigned long long)str_hash);

    free(buf.data);
    free(b);
    return 0;
}
