#include <ctype.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static bool caseless_eq(const char *a, size_t alen, const char *b, size_t blen) {
    if (alen != blen) return false;
    for (size_t i = 0; i < alen; i++) {
        if (tolower((unsigned char)a[i]) != tolower((unsigned char)b[i])) return false;
    }
    return true;
}

static bool starts_with_caseless(const char *s, size_t slen, const char *pre, size_t plen) {
    if (slen < plen) return false;
    return caseless_eq(s, plen, pre, plen);
}

static size_t decode_utf16le(const uint8_t *in, size_t nbytes, uint8_t *out) {
    size_t o = 0;
    for (size_t i = 0; i + 1 < nbytes; i += 2) {
        uint16_t u = (uint16_t)in[i] | ((uint16_t)in[i + 1] << 8);
        if (u < 0x80) {
            out[o++] = (uint8_t)u;
        } else if (u < 0x800) {
            out[o++] = (uint8_t)(0xC0 | (u >> 6));
            out[o++] = (uint8_t)(0x80 | (u & 0x3F));
        } else {
            out[o++] = (uint8_t)(0xE0 | (u >> 12));
            out[o++] = (uint8_t)(0x80 | ((u >> 6) & 0x3F));
            out[o++] = (uint8_t)(0x80 | (u & 0x3F));
        }
    }
    return o;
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

    uint64_t ct_matches = 0, json_hits = 0, cc_stripped = 0, last_seg_bytes = 0, utf16_bytes = 0;
    uint64_t hash = 1469598103934665603ULL;
    uint8_t u16[48], u8[96];

    for (uint64_t i = 0; i < iters; i++) {
        const char *h = headers[i % 8];
        size_t hlen = strlen(h);
        const char *colon = strchr(h, ':');
        if (colon) {
            if (caseless_eq(h, (size_t)(colon - h), "content-type", 12)) {
                ct_matches++;
                if (strstr(colon + 1, "json") != NULL) json_hits++;
            }
        }
        if (starts_with_caseless(h, hlen, "cache-control:", 14)) {
            cc_stripped++;
            if (strstr(h + 14, "max-age") != NULL) json_hits++;
        }
        const char *slash = strrchr(h, '/');
        if (slash) last_seg_bytes += (uint64_t)strlen(slash + 1);

        if ((i % 3) == 0) {
            size_t p = 0;
            u16[p++] = 0x6D; u16[p++] = 0;
            u16[p++] = 0x73; u16[p++] = 0;
            u16[p++] = 0x67; u16[p++] = 0;
            u16[p++] = 0x2D; u16[p++] = 0;
            for (uint64_t k = 0; k < 16; k++) {
                uint64_t sel = (i + k) % 5ULL;
                if (sel == 0) { u16[p++] = 0xE9; u16[p++] = 0x00; }
                else if (sel == 1) { u16[p++] = 0xE5; u16[p++] = 0x65; }
                else { u16[p++] = (uint8_t)(97 + ((i + k * 3) % 26)); u16[p++] = 0x00; }
            }
            size_t olen = decode_utf16le(u16, p, u8);
            utf16_bytes += olen;
            if ((i % 96) == 0) {
                for (size_t j = 0; j < olen; j++) {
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
