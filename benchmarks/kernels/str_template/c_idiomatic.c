#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    char *data;
    size_t len;
    size_t cap;
} StrBuf;

static void sb_reserve(StrBuf *sb, size_t add) {
    if (sb->len + add <= sb->cap) return;
    size_t ncap = sb->cap ? sb->cap * 2 : 1024;
    while (ncap < sb->len + add) ncap *= 2;
    sb->data = (char *)realloc(sb->data, ncap);
    if (!sb->data) exit(1);
    sb->cap = ncap;
}

static inline void sb_append(StrBuf *sb, const char *s, size_t n) {
    sb_reserve(sb, n);
    memcpy(sb->data + sb->len, s, n);
    sb->len += n;
}

static inline void sb_append_u64(StrBuf *sb, uint64_t v) {
    char tmp[24];
    size_t n = 0;
    do { tmp[n++] = (char)('0' + (v % 10ULL)); v /= 10ULL; } while (v != 0);
    sb_reserve(sb, n);
    for (size_t i = 0; i < n; i++) sb->data[sb->len++] = tmp[n - 1 - i];
}

static const char *region_name(uint64_t r) {
    static const char *names[5] = {"us-east", "us-west", "eu-central", "ap-south", "sa-east"};
    return names[r];
}

static const char *status_name(uint64_t s) {
    static const char *names[3] = {"ok", "warn", "retry"};
    return names[s];
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t rows = 60000 + extra * 1000;

    StrBuf sb = { (char *)malloc((size_t)rows * 80), 0, (size_t)rows * 80 };
    if (!sb.data) return 1;

    sb_append(&sb, "<table>\n", 8);

    uint64_t state = 0x4242424212345679ULL + extra * 4099ULL;
    for (uint64_t i = 0; i < rows; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        uint64_t reg = (state >> 24) % 5ULL;
        uint64_t stat = (state >> 16) % 3ULL;
        uint64_t qty = ((state >> 8) % 97ULL) + 1;
        uint64_t price = ((state >> 32) % 5000ULL) + 100;

        const char *rn = region_name(reg);
        const char *sn = status_name(stat);
        sb_append(&sb, "<tr><td>", 8);
        sb_append_u64(&sb, i);
        sb_append(&sb, "</td><td>", 9);
        sb_append(&sb, rn, strlen(rn));
        sb_append(&sb, "</td><td>", 9);
        sb_append(&sb, sn, strlen(sn));
        sb_append(&sb, "</td><td>", 9);
        sb_append_u64(&sb, qty);
        sb_append(&sb, "</td><td>", 9);
        sb_append_u64(&sb, price);
        sb_append(&sb, "</td></tr>\n", 11);
    }
    sb_append(&sb, "</table>\n", 9);

    uint64_t chk = 0;
    for (size_t k = 0; k < sb.len; k++) {
        chk = chk * 131ULL + (uint8_t)sb.data[k];
    }

    printf("str_template=%llu:%zu:%llu\n",
           (unsigned long long)rows, sb.len, (unsigned long long)chk);
    free(sb.data);
    return 0;
}
