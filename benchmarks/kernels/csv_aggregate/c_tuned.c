#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline uint8_t *write_u64(uint8_t *p, uint64_t v) {
    uint8_t rev[24];
    int n = 0;
    do {
        rev[n++] = (uint8_t)('0' + (v % 10));
        v /= 10;
    } while (v > 0);
    while (n > 0) *p++ = rev[--n];
    return p;
}

static inline uint64_t parse_until(const uint8_t **pp, uint8_t delim) {
    const uint8_t *p = *pp;
    uint64_t v = 0;
    while (*p != delim) {
        v = v * 10 + (uint64_t)(*p++ - '0');
    }
    *pp = p + 1;
    return v;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t rows = 600000 + extra * 10000;

    uint8_t *csv = (uint8_t *)malloc((size_t)rows * 32);
    if (!csv) return 1;
    uint8_t *w = csv;

    uint64_t state = 0x55aa55aa12345679ULL + extra * 3571ULL;
    for (uint64_t i = 0; i < rows; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        uint64_t reg = (state >> 24) % 8ULL;
        uint64_t cat = (state >> 16) % 8ULL;
        uint64_t qty = ((state >> 8) % 50ULL) + 1;
        uint64_t price = ((state >> 32) % 4000ULL) + 50;

        w = write_u64(w, i); *w++ = ',';
        *w++ = (uint8_t)('0' + reg); *w++ = ',';
        *w++ = (uint8_t)('0' + cat); *w++ = ',';
        w = write_u64(w, qty); *w++ = ',';
        w = write_u64(w, price); *w++ = '\n';
    }

    uint64_t rev[64] = {0};
    uint64_t parsed = 0;
    const uint8_t *p = csv;
    const uint8_t *end = w;
    while (p < end) {
        uint64_t f0 = parse_until(&p, ',');
        uint64_t f1 = parse_until(&p, ',');
        uint64_t f2 = parse_until(&p, ',');
        uint64_t f3 = parse_until(&p, ',');
        uint64_t f4 = parse_until(&p, '\n');
        rev[(f1 * 8 + f2) & 63ULL] += f3 * f4 + (f0 & 7ULL);
        parsed++;
    }

    uint64_t total_rev = 0;
    uint64_t chk = 0;
    for (size_t b = 0; b < 64; b++) {
        total_rev += rev[b];
        chk = chk * 131ULL + rev[b];
    }

    printf("csv_aggregate=%llu:%llu:%llu\n",
           (unsigned long long)parsed,
           (unsigned long long)total_rev,
           (unsigned long long)chk);
    free(csv);
    return 0;
}
