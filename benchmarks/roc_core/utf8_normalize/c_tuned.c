#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static bool validate_utf8_fast(const uint8_t *s, size_t n) {
    size_t i = 0;
    while (i < n) {
        uint8_t c = s[i];
        if (c < 0x80) {
            i++;
        } else if ((c & 0xE0) == 0xC0) {
            if (i + 1 >= n || (s[i + 1] & 0xC0) != 0x80 || c < 0xC2) return false;
            i += 2;
        } else if ((c & 0xF0) == 0xE0) {
            if (i + 2 >= n || (s[i + 1] & 0xC0) != 0x80 || (s[i + 2] & 0xC0) != 0x80) return false;
            uint32_t cp = ((uint32_t)(c & 0x0F) << 12) | ((uint32_t)(s[i + 1] & 0x3F) << 6) | (s[i + 2] & 0x3F);
            if (cp < 0x800 || (cp >= 0xD800 && cp <= 0xDFFF)) return false;
            i += 3;
        } else if ((c & 0xF8) == 0xF0) {
            if (i + 3 >= n || (s[i + 1] & 0xC0) != 0x80 || (s[i + 2] & 0xC0) != 0x80 || (s[i + 3] & 0xC0) != 0x80) return false;
            uint32_t cp = ((uint32_t)(c & 0x07) << 18) | ((uint32_t)(s[i + 1] & 0x3F) << 12) |
                          ((uint32_t)(s[i + 2] & 0x3F) << 6) | (s[i + 3] & 0x3F);
            if (cp < 0x10000 || cp > 0x10FFFF) return false;
            i += 4;
        } else {
            return false;
        }
    }
    return true;
}

static size_t lossy_decode(const uint8_t *s, size_t n, uint8_t *dst) {
    size_t i = 0, o = 0;
    while (i < n) {
        uint8_t c = s[i];
        if (c < 0x80) {
            dst[o++] = c;
            i++;
        } else if ((c & 0xE0) == 0xC0 && i + 1 < n && (s[i + 1] & 0xC0) == 0x80 && c >= 0xC2) {
            dst[o++] = s[i]; dst[o++] = s[i + 1]; i += 2;
        } else if ((c & 0xF0) == 0xE0 && i + 2 < n && (s[i + 1] & 0xC0) == 0x80 && (s[i + 2] & 0xC0) == 0x80) {
            uint32_t cp = ((uint32_t)(c & 0x0F) << 12) | ((uint32_t)(s[i + 1] & 0x3F) << 6) | (s[i + 2] & 0x3F);
            if (cp >= 0x800 && !(cp >= 0xD800 && cp <= 0xDFFF)) {
                memcpy(dst + o, s + i, 3); o += 3; i += 3;
            } else {
                dst[o++] = 0xEF; dst[o++] = 0xBF; dst[o++] = 0xBD; i++;
            }
        } else if ((c & 0xF8) == 0xF0 && i + 3 < n && (s[i + 1] & 0xC0) == 0x80 &&
                   (s[i + 2] & 0xC0) == 0x80 && (s[i + 3] & 0xC0) == 0x80) {
            uint32_t cp = ((uint32_t)(c & 0x07) << 18) | ((uint32_t)(s[i + 1] & 0x3F) << 12) |
                          ((uint32_t)(s[i + 2] & 0x3F) << 6) | (s[i + 3] & 0x3F);
            if (cp >= 0x10000 && cp <= 0x10FFFF) {
                memcpy(dst + o, s + i, 4); o += 4; i += 4;
            } else {
                dst[o++] = 0xEF; dst[o++] = 0xBF; dst[o++] = 0xBD; i++;
            }
        } else {
            dst[o++] = 0xEF; dst[o++] = 0xBF; dst[o++] = 0xBD; i++;
        }
    }
    return o;
}

static inline bool is_ws_cp(uint32_t cp) {
    return (cp >= 0x09 && cp <= 0x0D) || cp == 0x20 || cp == 0x85 || cp == 0xA0 ||
           cp == 0x1680 || (cp >= 0x2000 && cp <= 0x200A) || cp == 0x2028 || cp == 0x2029 ||
           cp == 0x202F || cp == 0x205F || cp == 0x3000;
}

static inline size_t dec_cp(const uint8_t *s, uint32_t *cp) {
    uint8_t c = s[0];
    if (c < 0x80) { *cp = c; return 1; }
    if ((c & 0xE0) == 0xC0) { *cp = ((uint32_t)(c & 0x1F) << 6) | (s[1] & 0x3F); return 2; }
    if ((c & 0xF0) == 0xE0) { *cp = ((uint32_t)(c & 0x0F) << 12) | ((uint32_t)(s[1] & 0x3F) << 6) | (s[2] & 0x3F); return 3; }
    *cp = ((uint32_t)(c & 0x07) << 18) | ((uint32_t)(s[1] & 0x3F) << 12) | ((uint32_t)(s[2] & 0x3F) << 6) | (s[3] & 0x3F);
    return 4;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t records = 54000ULL + extra * 1500ULL;

    static const uint8_t lead[6] = {0xE3, 0x80, 0x80, 0x20, 0xC2, 0xA0};
    static const uint8_t f1_0[6] = {0x63, 0x61, 0x66, 0xC3, 0xA9, 0x2D};
    static const uint8_t f1_1[7] = {0xD0, 0xBC, 0xD0, 0xB8, 0xD1, 0x80, 0x2D};
    static const uint8_t f2_0[6] = {0xE6, 0x97, 0xA5, 0xE6, 0x9C, 0xAC};
    static const uint8_t f2_1[6] = {0xE6, 0x9D, 0xB1, 0xE4, 0xBA, 0xAC};
    static const uint8_t f2_2[6] = {0xE8, 0xAA, 0x9E, 0xE2, 0x80, 0x94};
    static const uint8_t f3_0[4] = {0xF0, 0x9F, 0x9A, 0x80};
    static const uint8_t f3_1[4] = {0xF0, 0x9F, 0x8C, 0x8A};
    static const uint8_t trail[6] = {0xC2, 0xA0, 0xE3, 0x80, 0x80, 0x09};

    uint8_t raw[128], dec[256], joined[256];
    uint64_t ok_count = 0, lossy_count = 0, total_bytes = 0;
    uint64_t hash = 1469598103934665603ULL;

    for (uint64_t i = 0; i < records; i++) {
        size_t n = 0;
        memcpy(raw + n, lead, 6); n += 6;
        if ((i & 1) == 0) { memcpy(raw + n, f1_0, 6); n += 6; }
        else { memcpy(raw + n, f1_1, 7); n += 7; }
        raw[n++] = '|';
        uint64_t m3 = i % 3;
        if (m3 == 0) { memcpy(raw + n, f2_0, 6); n += 6; }
        else if (m3 == 1) { memcpy(raw + n, f2_1, 6); n += 6; }
        else { memcpy(raw + n, f2_2, 6); n += 6; }
        raw[n++] = '|';
        if ((i & 3) == 0) { memcpy(raw + n, f3_0, 4); n += 4; }
        else { memcpy(raw + n, f3_1, 4); n += 4; }
        if ((i % 17) == 5) raw[n++] = 0xFF;
        raw[n++] = (uint8_t)(48 + ((i / 100) % 10));
        raw[n++] = (uint8_t)(48 + ((i / 10) % 10));
        raw[n++] = (uint8_t)(48 + (i % 10));
        memcpy(raw + n, trail, 6); n += 6;

        const uint8_t *cur = raw;
        size_t cur_len = n;
        if (validate_utf8_fast(raw, n)) {
            ok_count++;
        } else {
            lossy_count++;
            cur_len = lossy_decode(raw, n, dec);
            cur = dec;
        }

        size_t start = 0;
        while (start < cur_len) {
            uint32_t cp = 0;
            size_t adv = dec_cp(cur + start, &cp);
            if (!is_ws_cp(cp)) break;
            start += adv;
        }
        size_t end = cur_len;
        while (end > start) {
            size_t p = end - 1;
            while (p > start && (cur[p] & 0xC0) == 0x80) p--;
            uint32_t cp = 0;
            dec_cp(cur + p, &cp);
            if (!is_ws_cp(cp)) break;
            end = p;
        }

        size_t jlen = 0;
        for (size_t k = start; k < end; k++) {
            if (cur[k] == '|') {
                joined[jlen++] = ':';
                joined[jlen++] = ':';
            } else {
                joined[jlen++] = cur[k];
            }
        }
        total_bytes += jlen;
        if ((i & 63) == 0) {
            for (size_t k = 0; k < jlen; k++) {
                hash = (hash ^ (uint64_t)joined[k]) * 1099511628211ULL;
            }
        }
    }

    printf("utf8_normalize=%llu:%llu:%llu:%llu:%llu\n",
           (unsigned long long)records,
           (unsigned long long)ok_count,
           (unsigned long long)lossy_count,
           (unsigned long long)total_bytes,
           (unsigned long long)hash);
    return 0;
}
