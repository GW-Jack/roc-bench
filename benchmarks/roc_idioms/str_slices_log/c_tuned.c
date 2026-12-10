#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static inline char *write_u64(char *p, uint64_t v) {
    char rev[16];
    int n = 0;
    do { rev[n++] = (char)('0' + (v % 10)); v /= 10; } while (v > 0);
    while (n > 0) *p++ = rev[--n];
    return p;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t lines = 40000 + extra * 1000;

    static const char *methods[3] = {"GET ", "POST ", "PUT "};
    static const size_t mlens[3] = {4, 5, 4};
    static const char *paths[4] = {
        "/Api//V1/Users/Profile/Settings ",
        "/API//V2/Orders/Checkout/Confirm ",
        "/Api/V1/Search//Items/Catalog ",
        "/Health/Check "
    };
    static const size_t plens[4] = {32, 33, 30, 14};
    static const char *codes[4] = {"200 ", "201 ", "404 ", "500 "};

    char *buf = (char *)malloc((size_t)lines * 64 + 64);
    if (!buf) return 1;
    char *w = buf;

    uint64_t state = 0x2233445566778899ULL + extra * 7919ULL;
    for (uint64_t i = 0; i < lines; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        size_t m = (size_t)((state >> 24) % 3ULL);
        size_t p = (size_t)((state >> 16) % 4ULL);
        size_t st = (size_t)((state >> 8) % 4ULL);
        uint64_t sz = ((state >> 32) % 4096ULL) + 64;

        *w++ = ' ';
        memcpy(w, methods[m], mlens[m]); w += mlens[m];
        memcpy(w, paths[p], plens[p]); w += plens[p];
        memcpy(w, codes[st], 4); w += 4;
        w = write_u64(w, sz);
        *w++ = ' '; *w++ = '\n';
    }

    uint64_t parsed = 0, ok_2xx = 0, api_hits = 0, total_bytes = 0, chk = 0;
    const char *p = buf;
    const char *end = w;
    char norm[64];

    while (p < end) {
        while (p < end && *p == ' ') p++;
        const char *mstart = p;
        while (*p != ' ') p++;
        uint64_t m_wt = mstart[0] == 'G' ? 1 : (mstart[1] == 'O' ? 2 : 3);
        p++;

        size_t nlen = 0;
        while (*p != ' ') {
            if (p[0] == '/' && p[1] == '/') {
                norm[nlen++] = '/';
                p += 2;
            } else {
                char c = *p++;
                if (c >= 'A' && c <= 'Z') c = (char)(c + 32);
                norm[nlen++] = c;
            }
        }
        p++;

        uint64_t code = 0;
        while (*p != ' ') code = code * 10 + (uint64_t)(*p++ - '0');
        p++;
        uint64_t sz = 0;
        while (*p >= '0' && *p <= '9') sz = sz * 10 + (uint64_t)(*p++ - '0');
        while (p < end && *p != '\n') p++;
        if (p < end) p++;

        if (nlen >= 5 && memcmp(norm, "/api/", 5) == 0) api_hits++;
        if (code >= 200 && code < 300) ok_2xx++;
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
    free(buf);
    return 0;
}
