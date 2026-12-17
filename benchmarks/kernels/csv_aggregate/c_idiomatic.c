#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static size_t append_u64(uint8_t *buf, size_t len, uint64_t v) {
    if (v == 0) {
        buf[len++] = '0';
        return len;
    }
    uint8_t rev[24];
    size_t n = 0;
    while (v > 0) {
        rev[n++] = (uint8_t)('0' + (v % 10));
        v /= 10;
    }
    while (n > 0) buf[len++] = rev[--n];
    return len;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t rows = 600000 + extra * 10000;

    uint8_t *csv = (uint8_t *)malloc((size_t)rows * 32);
    if (!csv) return 1;
    size_t len = 0;

    uint64_t state = 0x55aa55aa12345679ULL + extra * 3571ULL;
    for (uint64_t i = 0; i < rows; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        uint64_t reg = (state >> 24) % 8ULL;
        uint64_t cat = (state >> 16) % 8ULL;
        uint64_t qty = ((state >> 8) % 50ULL) + 1;
        uint64_t price = ((state >> 32) % 4000ULL) + 50;

        len = append_u64(csv, len, i);
        csv[len++] = ',';
        len = append_u64(csv, len, reg);
        csv[len++] = ',';
        len = append_u64(csv, len, cat);
        csv[len++] = ',';
        len = append_u64(csv, len, qty);
        csv[len++] = ',';
        len = append_u64(csv, len, price);
        csv[len++] = '\n';
    }

    uint64_t rev[64] = {0};
    uint64_t parsed = 0;
    size_t pos = 0;
    while (pos < len) {
        uint64_t f0 = 0, f1 = 0, f2 = 0, f3 = 0, f4 = 0;
        while (pos < len && csv[pos] != ',') f0 = f0 * 10 + (csv[pos++] - '0');
        pos++;
        while (pos < len && csv[pos] != ',') f1 = f1 * 10 + (csv[pos++] - '0');
        pos++;
        while (pos < len && csv[pos] != ',') f2 = f2 * 10 + (csv[pos++] - '0');
        pos++;
        while (pos < len && csv[pos] != ',') f3 = f3 * 10 + (csv[pos++] - '0');
        pos++;
        while (pos < len && csv[pos] != '\n') f4 = f4 * 10 + (csv[pos++] - '0');
        pos++;
        size_t bucket = (size_t)((f1 * 8 + f2) & 63ULL);
        rev[bucket] += f3 * f4 + (f0 & 7ULL);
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
