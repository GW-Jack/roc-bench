#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    char sku[32];
    uint64_t qty;
    int64_t cents;
    bool taxable;
} LineItem;

typedef struct {
    uint64_t id;
    char customer[32];
    char note[64];
    bool paid;
    LineItem items[8];
    size_t n_items;
} Invoice;

typedef struct {
    const char *p;
    const char *end;
} Reader;

static void skip_ws(Reader *r) {
    while (r->p < r->end && (*r->p == ' ' || *r->p == '\t' || *r->p == '\n' || *r->p == '\r')) r->p++;
}

static bool expect_ch(Reader *r, char c) {
    skip_ws(r);
    if (r->p >= r->end || *r->p != c) return false;
    r->p++;
    return true;
}

static bool parse_str(Reader *r, char *dst, size_t cap) {
    if (!expect_ch(r, '"')) return false;
    size_t o = 0;
    while (r->p < r->end) {
        char c = *r->p++;
        if (c == '"') {
            if (o < cap) dst[o] = '\0';
            return true;
        }
        if (c == '\\') {
            if (r->p >= r->end) return false;
            c = *r->p++;
        }
        if (o + 1 < cap) dst[o++] = c;
    }
    return false;
}

static bool parse_i64(Reader *r, int64_t *out) {
    skip_ws(r);
    bool neg = false;
    if (r->p < r->end && *r->p == '-') { neg = true; r->p++; }
    if (r->p >= r->end || *r->p < '0' || *r->p > '9') return false;
    int64_t v = 0;
    while (r->p < r->end && *r->p >= '0' && *r->p <= '9') {
        v = v * 10 + (*r->p++ - '0');
    }
    *out = neg ? -v : v;
    return true;
}

static bool parse_bool(Reader *r, bool *out) {
    skip_ws(r);
    if (r->end - r->p >= 4 && memcmp(r->p, "true", 4) == 0) { r->p += 4; *out = true; return true; }
    if (r->end - r->p >= 5 && memcmp(r->p, "false", 5) == 0) { r->p += 5; *out = false; return true; }
    return false;
}

static bool parse_item(Reader *r, LineItem *it) {
    if (!expect_ch(r, '{')) return false;
    char key[32];
    for (;;) {
        skip_ws(r);
        if (r->p < r->end && *r->p == '}') { r->p++; return true; }
        if (!parse_str(r, key, sizeof(key))) return false;
        if (!expect_ch(r, ':')) return false;
        if (strcmp(key, "sku") == 0) { if (!parse_str(r, it->sku, sizeof(it->sku))) return false; }
        else if (strcmp(key, "qty") == 0) { int64_t v; if (!parse_i64(r, &v)) return false; it->qty = (uint64_t)v; }
        else if (strcmp(key, "cents") == 0) { if (!parse_i64(r, &it->cents)) return false; }
        else if (strcmp(key, "taxable") == 0) { if (!parse_bool(r, &it->taxable)) return false; }
        else return false;
        skip_ws(r);
        if (r->p < r->end && *r->p == ',') { r->p++; continue; }
        if (r->p < r->end && *r->p == '}') { r->p++; return true; }
        return false;
    }
}

static bool parse_invoice(const char *buf, size_t len, Invoice *inv) {
    Reader r = {buf, buf + len};
    inv->n_items = 0;
    if (!expect_ch(&r, '{')) return false;
    char key[32];
    for (;;) {
        skip_ws(&r);
        if (r.p < r.end && *r.p == '}') { r.p++; return true; }
        if (!parse_str(&r, key, sizeof(key))) return false;
        if (!expect_ch(&r, ':')) return false;
        if (strcmp(key, "id") == 0) { int64_t v; if (!parse_i64(&r, &v)) return false; inv->id = (uint64_t)v; }
        else if (strcmp(key, "customer") == 0) { if (!parse_str(&r, inv->customer, sizeof(inv->customer))) return false; }
        else if (strcmp(key, "note") == 0) { if (!parse_str(&r, inv->note, sizeof(inv->note))) return false; }
        else if (strcmp(key, "paid") == 0) { if (!parse_bool(&r, &inv->paid)) return false; }
        else if (strcmp(key, "items") == 0) {
            if (!expect_ch(&r, '[')) return false;
            skip_ws(&r);
            if (r.p < r.end && *r.p == ']') { r.p++; }
            else {
                for (;;) {
                    if (inv->n_items >= 8 || !parse_item(&r, &inv->items[inv->n_items++])) return false;
                    skip_ws(&r);
                    if (r.p < r.end && *r.p == ',') { r.p++; continue; }
                    if (r.p < r.end && *r.p == ']') { r.p++; break; }
                    return false;
                }
            }
        } else return false;
        skip_ws(&r);
        if (r.p < r.end && *r.p == ',') { r.p++; continue; }
        if (r.p < r.end && *r.p == '}') { r.p++; return true; }
        return false;
    }
}

static inline char *put_str(char *p, const char *s, size_t n) {
    memcpy(p, s, n);
    return p + n;
}

static inline char *put_u64(char *p, uint64_t v) {
    char tmp[24];
    size_t n = 0;
    do { tmp[n++] = (char)('0' + (v % 10ULL)); v /= 10ULL; } while (v != 0);
    while (n > 0) *p++ = tmp[--n];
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
        size_t n_items = (size_t)(3 + (i % 4));
        char *p = buf;
        p = put_str(p, "{\"customer\":\"cust_", 18);
        p = put_u64(p, i % 251);
        p = put_str(p, "\",\"id\":", 7);
        p = put_u64(p, i);
        p = put_str(p, ",\"items\":[", 10);
        for (size_t k = 0; k < n_items; k++) {
            if (k > 0) *p++ = ',';
            uint64_t qty = 1 + ((i + k * 3) % 12);
            int64_t cents = 150 + (int64_t)((i * 17 + k * 31) % 9500);
            bool tax = ((k + i) % 2) == 0;
            p = put_str(p, "{\"cents\":", 9);
            p = put_u64(p, (uint64_t)cents);
            p = put_str(p, ",\"qty\":", 7);
            p = put_u64(p, qty);
            p = put_str(p, ",\"sku\":\"SKU-", 12);
            p = put_u64(p, (i + k) % 997);
            p = put_str(p, "\",\"taxable\":", 12);
            if (tax) p = put_str(p, "true}", 5);
            else p = put_str(p, "false}", 6);
        }
        if ((i % 3) == 0) {
            p = put_str(p, "],\"note\":\"rush \\\"priority\\\"\\\\lane\",\"paid\":", 42);
        } else {
            p = put_str(p, "],\"note\":\"standard_delivery\",\"paid\":", 36);
        }
        if ((i % 2) == 0) p = put_str(p, "true}", 5);
        else p = put_str(p, "false}", 6);

        Invoice inv;
        if (parse_invoice(buf, (size_t)(p - buf), &inv)) {
            ok_docs++;
            for (size_t k = 0; k < inv.n_items; k++) {
                qty_total += inv.items[k].qty;
                int64_t line = inv.items[k].cents * (int64_t)inv.items[k].qty;
                cents_total += line + (inv.items[k].taxable ? line / 10 : 0);
            }
        }
    }

    printf("json_roundtrip=%llu:%llu:%llu:%lld\n",
           (unsigned long long)n_docs,
           (unsigned long long)ok_docs,
           (unsigned long long)qty_total,
           (long long)cents_total);
    return 0;
}
