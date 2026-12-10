#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

static inline char *fmt_u64(char *p, uint64_t v) {
    char tmp[24];
    int n = 0;
    do { tmp[n++] = (char)('0' + (v % 10)); v /= 10; } while (v);
    while (n--) *p++ = tmp[n];
    return p;
}

static inline char *fmt_4(char *p, uint64_t v) {
    p[0] = (char)('0' + (v / 1000) % 10);
    p[1] = (char)('0' + (v / 100) % 10);
    p[2] = (char)('0' + (v / 10) % 10);
    p[3] = (char)('0' + (v % 10));
    return p + 4;
}

static inline double parse_f64_fast(const char *s, const char **out) {
    int neg = 0;
    if (*s == '-') { neg = 1; s++; }
    uint64_t ip = 0;
    while (*s >= '0' && *s <= '9') { ip = ip * 10 + (uint64_t)(*s - '0'); s++; }
    uint64_t fp = 0;
    double scale = 1.0;
    if (*s == '.') {
        s++;
        while (*s >= '0' && *s <= '9') {
            fp = fp * 10 + (uint64_t)(*s - '0');
            scale *= 0.1;
            s++;
        }
    }
    *out = s;
    double v = (double)ip + (double)fp * scale;
    return neg ? -v : v;
}

static inline int64_t parse_dec4_fast(const char *s, const char **out) {
    int neg = 0;
    if (*s == '-') { neg = 1; s++; }
    int64_t ip = 0, fp = 0;
    while (*s >= '0' && *s <= '9') { ip = ip * 10 + (*s - '0'); s++; }
    int fd = 0;
    if (*s == '.') {
        s++;
        while (*s >= '0' && *s <= '9') {
            if (fd < 4) { fp = fp * 10 + (*s - '0'); fd++; }
            s++;
        }
    }
    while (fd < 4) { fp *= 10; fd++; }
    *out = s;
    int64_t v = ip * 10000LL + fp;
    return neg ? -v : v;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t rows = 80000ULL + extra * 2500ULL;

    uint64_t rng = 0x85ebca6b9e3779b9ULL + extra * 65537ULL;
    double f64_acc = 0.0;
    int64_t dec_acc_scaled = 0;
    uint64_t fmt_count = 0, parsed_ok = 0;

    char line[96], buf_f[64], buf_d[64];

    for (uint64_t i = 0; i < rows; i++) {
        rng = lcg_next(rng);
        char *p = line;
        if ((rng % 5) == 0) *p++ = '-';
        p = fmt_u64(p, (rng >> 8) % 5000ULL);
        *p++ = '.';
        p = fmt_4(p, (rng >> 20) % 10000ULL);
        *p++ = ',';
        p = fmt_u64(p, 1ULL + ((rng >> 32) % 250ULL));
        *p++ = '.';
        p = fmt_4(p, (rng >> 40) % 10000ULL);
        *p++ = ',';
        *p++ = '0';
        *p++ = '.';
        p = fmt_4(p, 1000ULL + ((rng >> 52) % 9000ULL));
        *p = '\0';

        const char *q = line;
        int64_t price_scaled = parse_dec4_fast(q, &q);
        if (*q == ',') {
            q++;
            double qty = parse_f64_fast(q, &q);
            if (*q == ',') {
                q++;
                double weight = parse_f64_fast(q, &q);
                dec_acc_scaled += price_scaled;
                f64_acc += qty * weight;
                parsed_ok++;
                if ((i & 7) == 0) {
                    int nf = snprintf(buf_f, sizeof(buf_f), "%.12g", f64_acc / (double)(i + 1));
                    int nd = snprintf(buf_d, sizeof(buf_d), "%.4f", (double)price_scaled / 10000.0);
                    if (nf > 0 && nd > 0) fmt_count++;
                }
            }
        }
    }

    char dec_str[64];
    int64_t abs_d = dec_acc_scaled < 0 ? -dec_acc_scaled : dec_acc_scaled;
    int dn = snprintf(dec_str, sizeof(dec_str), "%s%lld.%04lld",
                      dec_acc_scaled < 0 ? "-" : "",
                      (long long)(abs_d / 10000LL),
                      (long long)(abs_d % 10000LL));
    while (dn > 0 && dec_str[dn - 1] == '0') dec_str[--dn] = '\0';
    if (dn > 0 && dec_str[dn - 1] == '.') dec_str[--dn] = '\0';
    printf("float_csv_serde:%llu:%llu:%llu:%s=%.12g\n",
           (unsigned long long)rows,
           (unsigned long long)parsed_ok,
           (unsigned long long)fmt_count,
           dec_str,
           f64_acc / (double)rows);
    return 0;
}
