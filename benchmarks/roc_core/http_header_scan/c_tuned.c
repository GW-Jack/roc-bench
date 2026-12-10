#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static inline char ascii_lower(char c) {
    return (c >= 'A' && c <= 'Z') ? (char)(c | 32) : c;
}

static inline bool caseless_eq_n(const char *a, const char *b, size_t n) {
    for (size_t i = 0; i < n; i++) {
        if (ascii_lower(a[i]) != b[i]) return false;
    }
    return true;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t iters = 108000ULL + extra * 3600ULL;

    static const char *headers[8] = {
        "Content-Type: application/json; charset=utf-8",
        "CACHE-CONTROL: no-cache, max-age=0, must-revalidate",
        "x-forwarded-for: 10.0.0.1, 192.168.1.42, 172.16.0.9",
        "Authorization: Bearer tok_9876543210abcdef",
        "content-type: text/html; charset=utf-8",
        "Cache-Control: public, max-age=3600",
        "X-Request-Id: req/us-east/prod/00042",
        "Accept-Encoding: gzip, deflate, br",
    };
    size_t hlens[8];
    for (int k = 0; k < 8; k++) hlens[k] = strlen(headers[k]);

    uint64_t ct_matches = 0, json_hits = 0, cc_stripped = 0, last_seg_bytes = 0, utf16_bytes = 0;
    uint64_t hash = 1469598103934665603ULL;
    uint8_t u8[96];

    for (uint64_t i = 0; i < iters; i++) {
        const char *h = headers[i & 7];
        size_t hlen = hlens[i & 7];
        const char *colon = (const char *)memchr(h, ':', hlen);
        if (colon && (size_t)(colon - h) == 12 && caseless_eq_n(h, "content-type", 12)) {
            ct_matches++;
            if (strstr(colon + 1, "json") != NULL) json_hits++;
        }
        if (hlen >= 14 && caseless_eq_n(h, "cache-control:", 14)) {
            cc_stripped++;
            if (strstr(h + 14, "max-age") != NULL) json_hits++;
        }
        for (size_t p = hlen; p > 0; p--) {
            if (h[p - 1] == '/') { last_seg_bytes += (uint64_t)(hlen - p); break; }
        }
        if ((i % 3) == 0) {
            size_t o = 4;
            u8[0] = 'm'; u8[1] = 's'; u8[2] = 'g'; u8[3] = '-';
            for (uint64_t k = 0; k < 16; k++) {
                uint64_t sel = (i + k) % 5ULL;
                if (sel == 0) { u8[o++] = 0xC3; u8[o++] = 0xA9; }
                else if (sel == 1) { u8[o++] = 0xE6; u8[o++] = 0x97; u8[o++] = 0xA5; }
                else { u8[o++] = (uint8_t)(97 + ((i + k * 3) % 26)); }
            }
            utf16_bytes += o;
            if ((i % 96) == 0) {
                for (size_t j = 0; j < o; j++) {
                    hash = (hash ^ (uint64_t)u8[j]) * 1099511628211ULL;
                }
            }
        }
    }

    printf("http_header_scan=%llu:%llu:%llu:%llu:%llu:%llu:%llu\n",
           (unsigned long long)iters,
           (unsigned long long)ct_matches,
           (unsigned long long)json_hits,
           (unsigned long long)cc_stripped,
           (unsigned long long)last_seg_bytes,
           (unsigned long long)utf16_bytes,
           (unsigned long long)hash);
    return 0;
}
