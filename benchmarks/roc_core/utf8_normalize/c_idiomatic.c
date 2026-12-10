#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    uint8_t *data;
    size_t len;
    size_t cap;
} ByteBuf;

static void buf_push(ByteBuf *b, uint8_t v) {
    if (b->len == b->cap) {
        size_t nc = b->cap ? b->cap * 2 : 96;
        b->data = (uint8_t *)realloc(b->data, nc);
        b->cap = nc;
    }
    b->data[b->len++] = v;
}

static void buf_append(ByteBuf *b, const uint8_t *src, size_t n) {
    for (size_t i = 0; i < n; i++) buf_push(b, src[i]);
}

static bool validate_utf8(const uint8_t *s, size_t n) {
    size_t i = 0;
    while (i < n) {
        uint8_t c = s[i];
        if (c < 0x80) {
            i += 1;
        } else if ((c & 0xE0) == 0xC0) {
            if (i + 1 >= n || (s[i + 1] & 0xC0) != 0x80) return false;
            uint32_t cp = ((uint32_t)(c & 0x1F) << 6) | (s[i + 1] & 0x3F);
            if (cp < 0x80) return false;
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

static void from_utf8_lossy(const uint8_t *s, size_t n, ByteBuf *out) {
    out->len = 0;
    size_t i = 0;
    while (i < n) {
        uint8_t c = s[i];
        if (c < 0x80) {
            buf_push(out, c);
            i += 1;
        } else if ((c & 0xE0) == 0xC0 && i + 1 < n && (s[i + 1] & 0xC0) == 0x80 &&
                   ((((uint32_t)(c & 0x1F) << 6) | (s[i + 1] & 0x3F)) >= 0x80)) {
            buf_append(out, s + i, 2);
            i += 2;
        } else if ((c & 0xF0) == 0xE0 && i + 2 < n && (s[i + 1] & 0xC0) == 0x80 && (s[i + 2] & 0xC0) == 0x80) {
            uint32_t cp = ((uint32_t)(c & 0x0F) << 12) | ((uint32_t)(s[i + 1] & 0x3F) << 6) | (s[i + 2] & 0x3F);
            if (cp >= 0x800 && !(cp >= 0xD800 && cp <= 0xDFFF)) {
                buf_append(out, s + i, 3);
                i += 3;
            } else {
                const uint8_t repl[3] = {0xEF, 0xBF, 0xBD};
                buf_append(out, repl, 3);
                i += 1;
            }
        } else if ((c & 0xF8) == 0xF0 && i + 3 < n && (s[i + 1] & 0xC0) == 0x80 &&
                   (s[i + 2] & 0xC0) == 0x80 && (s[i + 3] & 0xC0) == 0x80) {
            uint32_t cp = ((uint32_t)(c & 0x07) << 18) | ((uint32_t)(s[i + 1] & 0x3F) << 12) |
                          ((uint32_t)(s[i + 2] & 0x3F) << 6) | (s[i + 3] & 0x3F);
            if (cp >= 0x10000 && cp <= 0x10FFFF) {
                buf_append(out, s + i, 4);
                i += 4;
            } else {
                const uint8_t repl[3] = {0xEF, 0xBF, 0xBD};
                buf_append(out, repl, 3);
                i += 1;
            }
        } else {
            const uint8_t repl[3] = {0xEF, 0xBF, 0xBD};
            buf_append(out, repl, 3);
            i += 1;
        }
    }
}

static bool is_unicode_ws(uint32_t cp) {
    return (cp >= 0x09 && cp <= 0x0D) || cp == 0x20 || cp == 0x85 || cp == 0xA0 ||
           cp == 0x1680 || (cp >= 0x2000 && cp <= 0x200A) || cp == 0x2028 || cp == 0x2029 ||
           cp == 0x202F || cp == 0x205F || cp == 0x3000;
}

static size_t decode_cp_fwd(const uint8_t *s, size_t n, uint32_t *cp) {
    uint8_t c = s[0];
    if (c < 0x80) { *cp = c; return 1; }
    if ((c & 0xE0) == 0xC0 && n >= 2) { *cp = ((uint32_t)(c & 0x1F) << 6) | (s[1] & 0x3F); return 2; }
    if ((c & 0xF0) == 0xE0 && n >= 3) { *cp = ((uint32_t)(c & 0x0F) << 12) | ((uint32_t)(s[1] & 0x3F) << 6) | (s[2] & 0x3F); return 3; }
    if ((c & 0xF8) == 0xF0 && n >= 4) { *cp = ((uint32_t)(c & 0x07) << 18) | ((uint32_t)(s[1] & 0x3F) << 12) | ((uint32_t)(s[2] & 0x3F) << 6) | (s[3] & 0x3F); return 4; }
    *cp = 0xFFFD;
    return 1;
}

static void build_record(uint64_t idx, bool inject_bad, ByteBuf *b) {
    b->len = 0;
    const uint8_t lead[6] = {0xE3, 0x80, 0x80, 0x20, 0xC2, 0xA0};
    buf_append(b, lead, 6);
    if (idx % 2 == 0) {
        const uint8_t f1[6] = {0x63, 0x61, 0x66, 0xC3, 0xA9, 0x2D};
        buf_append(b, f1, 6);
    } else {
        const uint8_t f1[7] = {0xD0, 0xBC, 0xD0, 0xB8, 0xD1, 0x80, 0x2D};
        buf_append(b, f1, 7);
    }
    buf_push(b, 0x7C);
    if (idx % 3 == 0) {
        const uint8_t f2[6] = {0xE6, 0x97, 0xA5, 0xE6, 0x9C, 0xAC};
        buf_append(b, f2, 6);
    } else if (idx % 3 == 1) {
        const uint8_t f2[6] = {0xE6, 0x9D, 0xB1, 0xE4, 0xBA, 0xAC};
        buf_append(b, f2, 6);
    } else {
        const uint8_t f2[6] = {0xE8, 0xAA, 0x9E, 0xE2, 0x80, 0x94};
        buf_append(b, f2, 6);
    }
    buf_push(b, 0x7C);
    if (idx % 4 == 0) {
        const uint8_t f3[4] = {0xF0, 0x9F, 0x9A, 0x80};
        buf_append(b, f3, 4);
    } else {
        const uint8_t f3[4] = {0xF0, 0x9F, 0x8C, 0x8A};
        buf_append(b, f3, 4);
    }
    if (inject_bad) buf_push(b, 0xFF);
    buf_push(b, (uint8_t)(48 + ((idx / 100) % 10)));
    buf_push(b, (uint8_t)(48 + ((idx / 10) % 10)));
    buf_push(b, (uint8_t)(48 + (idx % 10)));
    const uint8_t trail[6] = {0xC2, 0xA0, 0xE3, 0x80, 0x80, 0x09};
    buf_append(b, trail, 6);
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t records = 54000ULL + extra * 1500ULL;

    uint64_t ok_count = 0, lossy_count = 0, total_bytes = 0;
    uint64_t hash = 1469598103934665603ULL;

    for (uint64_t i = 0; i < records; i++) {
        ByteBuf raw = {NULL, 0, 0};
        build_record(i, (i % 17) == 5, &raw);

        ByteBuf decoded = {NULL, 0, 0};
        if (validate_utf8(raw.data, raw.len)) {
            ok_count++;
            buf_append(&decoded, raw.data, raw.len);
        } else {
            lossy_count++;
            from_utf8_lossy(raw.data, raw.len, &decoded);
        }

        size_t start = 0;
        while (start < decoded.len) {
            uint32_t cp = 0;
            size_t adv = decode_cp_fwd(decoded.data + start, decoded.len - start, &cp);
            if (!is_unicode_ws(cp)) break;
            start += adv;
        }
        size_t end = decoded.len;
        while (end > start) {
            size_t p = end - 1;
            while (p > start && (decoded.data[p] & 0xC0) == 0x80) p--;
            uint32_t cp = 0;
            decode_cp_fwd(decoded.data + p, end - p, &cp);
            if (!is_unicode_ws(cp)) break;
            end = p;
        }

        ByteBuf joined = {NULL, 0, 0};
        for (size_t k = start; k < end; k++) {
            if (decoded.data[k] == '|') {
                buf_push(&joined, ':');
                buf_push(&joined, ':');
            } else {
                buf_push(&joined, decoded.data[k]);
            }
        }
        total_bytes += joined.len;
        if ((i % 64) == 0) {
            for (size_t k = 0; k < joined.len; k++) {
                hash = (hash ^ (uint64_t)joined.data[k]) * 1099511628211ULL;
            }
        }
        free(raw.data);
        free(decoded.data);
        free(joined.data);
    }

    printf("utf8_normalize=%llu:%llu:%llu:%llu:%llu\n",
           (unsigned long long)records,
           (unsigned long long)ok_count,
           (unsigned long long)lossy_count,
           (unsigned long long)total_bytes,
           (unsigned long long)hash);
    return 0;
}
