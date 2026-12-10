#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static inline char *write_u64(char *p, uint64_t v) {
    char rev[24];
    int n = 0;
    do {
        rev[n++] = (char)('0' + (v % 10));
        v /= 10;
    } while (v > 0);
    while (n > 0) *p++ = rev[--n];
    return p;
}

static inline char *write_lit(char *p, const char *s, size_t n) {
    memcpy(p, s, n);
    return p + n;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t rows = 60000 + extra * 1000;

    static const char *regions[5] = {"us-east", "us-west", "eu-central", "ap-south", "sa-east"};
    static const size_t reg_lens[5] = {7, 7, 10, 8, 7};
    static const char *statuses[3] = {"ok", "warn", "retry"};
    static const size_t stat_lens[3] = {2, 4, 5};

    char *buf = (char *)malloc((size_t)rows * 96 + 64);
    if (!buf) return 1;
    char *p = write_lit(buf, "<table>\n", 8);

    uint64_t state = 0x4242424212345679ULL + extra * 4099ULL;
    for (uint64_t i = 0; i < rows; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        uint64_t reg = (state >> 24) % 5ULL;
        uint64_t stat = (state >> 16) % 3ULL;
        uint64_t qty = ((state >> 8) % 97ULL) + 1;
        uint64_t price = ((state >> 32) % 5000ULL) + 100;

        p = write_lit(p, "<tr><td>", 8);
        p = write_u64(p, i);
        p = write_lit(p, "</td><td>", 9);
        p = write_lit(p, regions[reg], reg_lens[reg]);
        p = write_lit(p, "</td><td>", 9);
        p = write_lit(p, statuses[stat], stat_lens[stat]);
        p = write_lit(p, "</td><td>", 9);
        p = write_u64(p, qty);
        p = write_lit(p, "</td><td>", 9);
        p = write_u64(p, price);
        p = write_lit(p, "</td></tr>\n", 11);
    }
    p = write_lit(p, "</table>\n", 9);

    size_t len = (size_t)(p - buf);
    uint64_t chk = 0;
    for (size_t k = 0; k < len; k++) {
        chk = chk * 131ULL + (uint8_t)buf[k];
    }

    printf("str_template=%llu:%zu:%llu\n",
           (unsigned long long)rows, len, (unsigned long long)chk);
    free(buf);
    return 0;
}
