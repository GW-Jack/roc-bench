#include <ctype.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    char *data;
    size_t len;
    size_t cap;
} StrBuf;

static void sb_append(StrBuf *sb, const char *s, size_t n) {
    if (sb->len + n + 1 > sb->cap) {
        size_t ncap = sb->cap ? sb->cap * 2 : 1024;
        while (ncap < sb->len + n + 1) ncap *= 2;
        sb->data = (char *)realloc(sb->data, ncap);
        if (!sb->data) exit(1);
        sb->cap = ncap;
    }
    memcpy(sb->data + sb->len, s, n);
    sb->len += n;
    sb->data[sb->len] = '\0';
}

static void sb_append_u64(StrBuf *sb, uint64_t v) {
    char tmp[24];
    size_t n = 0;
    do { tmp[n++] = (char)('0' + (v % 10ULL)); v /= 10ULL; } while (v != 0);
    for (size_t i = 0; i < n / 2; i++) {
        char c = tmp[i];
        tmp[i] = tmp[n - 1 - i];
        tmp[n - 1 - i] = c;
    }
    sb_append(sb, tmp, n);
}

static uint64_t parse_u64_span(const char *s, size_t len) {
    uint64_t acc = 0;
    for (size_t i = 0; i < len; i++) {
        if (s[i] >= '0' && s[i] <= '9') acc = acc * 10 + (uint64_t)(s[i] - '0');
    }
    return acc;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t lines = 40000 + extra * 1000;

    static const char *methods[3] = {"GET ", "POST ", "PUT "};
    static const char *paths[4] = {
        "/Api//V1/Users/Profile/Settings ",
        "/API//V2/Orders/Checkout/Confirm ",
        "/Api/V1/Search//Items/Catalog ",
        "/Health/Check "
    };
    static const char *codes[4] = {"200 ", "201 ", "404 ", "500 "};

    StrBuf log = {(char *)malloc((size_t)lines * 64), 0, (size_t)lines * 64};
    if (!log.data) return 1;

    uint64_t state = 0x2233445566778899ULL + extra * 7919ULL;
    for (uint64_t i = 0; i < lines; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        size_t m = (size_t)((state >> 24) % 3ULL);
        size_t p = (size_t)((state >> 16) % 4ULL);
        size_t st = (size_t)((state >> 8) % 4ULL);
        uint64_t sz = ((state >> 32) % 4096ULL) + 64;

        sb_append(&log, " ", 1);
        sb_append(&log, methods[m], strlen(methods[m]));
        sb_append(&log, paths[p], strlen(paths[p]));
        sb_append(&log, codes[st], 4);
        sb_append_u64(&log, sz);
        sb_append(&log, " \n", 2);
    }

    uint64_t parsed = 0, ok_2xx = 0, api_hits = 0, total_bytes = 0, chk = 0;
    const char *cur = log.data;
    const char *end = log.data + log.len;
    char norm[128];

    while (cur < end) {
        const char *nl = (const char *)memchr(cur, '\n', (size_t)(end - cur));
        const char *lend = nl ? nl : end;
        const char *ls = cur;
        const char *le = lend;
        while (ls < le && *ls == ' ') ls++;
        while (le > ls && le[-1] == ' ') le--;
        cur = nl ? nl + 1 : end;
        if (ls >= le) continue;

        const char *sp1 = (const char *)memchr(ls, ' ', (size_t)(le - ls));
        if (!sp1) continue;
        const char *sp2 = (const char *)memchr(sp1 + 1, ' ', (size_t)(le - (sp1 + 1)));
        if (!sp2) continue;
        const char *sp3 = (const char *)memchr(sp2 + 1, ' ', (size_t)(le - (sp2 + 1)));
        if (!sp3) continue;

        uint64_t code = parse_u64_span(sp2 + 1, (size_t)(sp3 - (sp2 + 1)));
        uint64_t sz = parse_u64_span(sp3 + 1, (size_t)(le - (sp3 + 1)));

        // Lowercase + replace "//" with "/"
        size_t nlen = 0;
        const char *rp = sp1 + 1;
        while (rp < sp2) {
            if (rp + 1 < sp2 && rp[0] == '/' && rp[1] == '/') {
                norm[nlen++] = '/';
                rp += 2;
            } else {
                norm[nlen++] = (char)tolower((unsigned char)*rp++);
            }
        }
        if (nlen >= 5 && memcmp(norm, "/api/", 5) == 0) api_hits++;
        if (code >= 200 && code < 300) ok_2xx++;
        uint64_t m_wt = (sp1 - ls >= 3 && memcmp(ls, "GET", 3) == 0) ? 1
                      : (sp1 - ls >= 4 && memcmp(ls, "POST", 4) == 0) ? 2 : 3;
        total_bytes += sz;
        chk = chk * 131ULL + ((uint64_t)nlen * m_wt + code);
        parsed++;
    }

    printf("str_slices_log=%llu:%llu:%llu:%llu:%llu\n",
           (unsigned long long)parsed,
           (unsigned long long)ok_2xx,
           (unsigned long long)api_hits,
           (unsigned long long)total_bytes,
           (unsigned long long)chk);
    free(log.data);
    return 0;
}
