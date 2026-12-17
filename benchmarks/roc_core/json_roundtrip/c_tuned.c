#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static inline char *put_u64(char *p, uint64_t v) {
    char tmp[24];
    int n = 0;
    do { tmp[n++] = (char)('0' + (v % 10)); v /= 10; } while (v);
    while (n--) *p++ = tmp[n];
    return p;
}

static inline char *put_lit(char *p, const char *s, size_t n) {
    memcpy(p, s, n);
    return p + n;
}

static inline const char *skip_str(const char *p) {
    p++; // '"'
    while (*p != '"') {
        if (*p == '\\') p += 2;
        else p++;
    }
    return p + 1;
}

static inline const char *read_u64(const char *p, uint64_t *out) {
    uint64_t v = 0;
    while (*p >= '0' && *p <= '9') { v = v * 10 + (uint64_t)(*p++ - '0'); }
    *out = v;
    return p;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n_docs = 12000ULL + extra * 500ULL;

    char buf[1024];
    uint64_t ok_docs = 0, qty_total = 0;
    int64_t cents_total = 0;

    for (uint64_t i = 0; i < n_docs; i++) {
        size_t n_items = (size_t)(3 + (i & 3));
        char *p = buf;
        p = put_lit(p, "{\"customer\":\"cust_", 18);
        p = put_u64(p, i % 251);
        p = put_lit(p, "\",\"id\":", 7);
        p = put_u64(p, i);
        p = put_lit(p, ",\"items\":[", 10);
        for (size_t k = 0; k < n_items; k++) {
            if (k) *p++ = ',';
            uint64_t qty = 1 + ((i + k * 3) % 12);
            uint64_t cents = 150 + ((i * 17 + k * 31) % 9500);
            p = put_lit(p, "{\"cents\":", 9);
            p = put_u64(p, cents);
            p = put_lit(p, ",\"qty\":", 7);
            p = put_u64(p, qty);
            p = put_lit(p, ",\"sku\":\"SKU-", 12);
            p = put_u64(p, (i + k) % 997);
            if (((k + i) & 1) == 0) p = put_lit(p, "\",\"taxable\":true}", 17);
            else p = put_lit(p, "\",\"taxable\":false}", 18);
        }
        if ((i % 3) == 0) p = put_lit(p, "],\"note\":\"rush \\\"priority\\\"\\\\lane\",\"paid\":", 42);
        else p = put_lit(p, "],\"note\":\"standard_delivery\",\"paid\":", 36);
        if ((i & 1) == 0) p = put_lit(p, "true}", 5);
        else p = put_lit(p, "false}", 6);
        *p = '\0';

        // Fast streaming parse of encoded JSON
        const char *q = buf + 1; // after '{'
        bool ok = true;
        while (*q && *q != '}') {
            const char *ks = q + 1;
            q = skip_str(q);
            if (*q++ != ':') { ok = false; break; }
            if (ks[0] == 'i' && ks[1] == 't') {
                q++; // '['
                while (*q != ']') {
                    q++; // '{'
                    uint64_t cents = 0, qty = 0;
                    bool tax = false;
                    while (*q != '}') {
                        const char *ik = q + 1;
                        q = skip_str(q) + 1; // skip ':'
                        if (ik[0] == 'c') q = read_u64(q, &cents);
                        else if (ik[0] == 'q') q = read_u64(q, &qty);
                        else if (ik[0] == 's') q = skip_str(q);
                        else if (ik[0] == 't') {
                            if (*q == 't') { tax = true; q += 4; }
                            else { tax = false; q += 5; }
                        }
                        if (*q == ',') q++;
                    }
                    q++; // '}'
                    qty_total += qty;
                    int64_t line = (int64_t)cents * (int64_t)qty;
                    cents_total += line + (tax ? line / 10 : 0);
                    if (*q == ',') q++;
                }
                q++; // ']'
            } else if (*q == '"') {
                q = skip_str(q);
            } else if (*q == 't') {
                q += 4;
            } else if (*q == 'f') {
                q += 5;
            } else {
                uint64_t dummy;
                q = read_u64(q, &dummy);
            }
            if (*q == ',') q++;
        }
        if (ok) ok_docs++;
    }

    printf("json_roundtrip=%llu:%llu:%llu:%lld\n",
           (unsigned long long)n_docs,
           (unsigned long long)ok_docs,
           (unsigned long long)qty_total,
           (long long)cents_total);
    return 0;
}
